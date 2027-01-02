import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/models.dart';

const _ua = 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 Chrome/120 Safari/537.36';

/// 网易云 picId → p1.music.126.net 加密串（公开算法）
String neteasePicUrl(String picId) {
  final key = utf8.encode('3go8&\$8*3*3h0k(2)2');
  final id = utf8.encode(picId);
  final out = Uint8List(id.length);
  for (var i = 0; i < id.length; i++) {
    out[i] = id[i] ^ key[i % key.length];
  }
  final enc = base64Url.encode(crypto.md5.convert(out).bytes);
  return 'https://p1.music.126.net/$enc.jpg?param=300y300';
}

/// 封面候选地址：CDN 防盗链 / HTTPS 不支持 / 参数被拒时依次回退。
List<String> artCandidates(String? raw) {
  final u = normalizeArtUrl(raw);
  if (u == null) return const [];
  final out = <String>[u];
  void add(String v) {
    if (v.isNotEmpty && !out.contains(v)) out.add(v);
  }

  final uri = Uri.tryParse(u);
  if (uri != null) {
    // 去掉缩放参数（部分 CDN 对带 param 的直链返回 403）
    if (uri.queryParameters.isNotEmpty) {
      add(uri.replace(queryParameters: <String, dynamic>{}).toString());
    }
    // 协议互切：酷狗 imge 域名在部分网络下只有 http 可用
    final flipped = uri.scheme == 'https'
        ? uri.replace(scheme: 'http')
        : uri.replace(scheme: 'https');
    add(flipped.toString());
    if (uri.queryParameters.isNotEmpty) {
      add(flipped.replace(queryParameters: <String, dynamic>{}).toString());
    }
    // 常见封面 CDN 备用域名
    const swaps = <String, List<String>>{
      'imge.kugou.com': ['imgessl.kugou.com', 'imge.kugou.com'],
      'p1.music.126.net': ['p2.music.126.net', 'p3.music.126.net', 'p4.music.126.net'],
      'p2.music.126.net': ['p1.music.126.net', 'p3.music.126.net'],
    };
    final alt = swaps[uri.host];
    if (alt != null) {
      for (final h in alt) add(uri.replace(host: h).toString());
    }
  }
  return out;
}

/// 按域名补 Referer / UA，绕过基础防盗链。
Map<String, String> artHeaders(String url) {
  final h = <String, String>{'User-Agent': _ua};
  final host = Uri.tryParse(url)?.host ?? '';
  if (host.endsWith('126.net') || host.endsWith('163.com')) {
    h['Referer'] = 'https://music.163.com/';
  } else if (host.endsWith('kugou.com')) {
    h['Referer'] = 'https://www.kugou.com/';
  }
  return h;
}

/// 主动补全歌曲封面并持久化缓存：
/// 酷狗搜索结果本身没有封面字段、网易云老搜索接口 picUrl 常为空，
/// 所以列表/播放页统一走这里按平台反查，结果回写曲库。
class ArtworkService extends ChangeNotifier {
  static const _storeKey = 'artwork_cache_v2';
  final SharedPreferences prefs;
  final Map<String, String> _cache;
  final Map<String, Future<String?>> _inflight = {};
  final List<String> diagnostics = [];

  ArtworkService(this.prefs)
      : _cache = Map<String, String>.from(
            jsonDecode(prefs.getString(_storeKey) ?? '{}') is Map
                ? (jsonDecode(prefs.getString(_storeKey) ?? '{}') as Map)
                    .map((k, v) => MapEntry(k.toString(), v.toString()))
                : const {});

  String? cached(String key) => _cache[key];

  void _log(String s) {
    if (diagnostics.length > 40) diagnostics.removeAt(0);
    diagnostics.add(s);
    debugPrint('[artwork] $s');
  }

  Future<void> _put(String key, String url) async {
    final v = normalizeArtUrl(url);
    if (v == null) return;
    _cache[key] = v;
    await prefs.setString(_storeKey, jsonEncode(_cache));
    notifyListeners();
  }

  /// 返回可直接用于 Image.network 的封面地址；失败返回 null。
  Future<String?> resolve(Track t) {
    final hit = _cache[t.key];
    if (hit != null) return Future.value(hit);
    final direct = normalizeArtUrl(t.cover);
    if (direct != null) {
      _put(t.key, direct);
      return Future.value(direct);
    }
    return _inflight.putIfAbsent(t.key, () => _fetch(t).whenComplete(() => _inflight.remove(t.key)));
  }

  Future<String?> _fetch(Track t) async {
    // 1) 洛雪音源的 pic 事件（最准）
    // 由 PlayerController 在播放时调用 accept() 灌入
    // 2) 平台反查
    try {
      final url = t.source == 'kg' ? await _kugou(t) : await _netease(t);
      if (url != null) {
        await _put(t.key, url);
        _log('${t.key} -> $url');
        return url;
      }
      _log('${t.key} 未取到封面');
    } catch (e) {
      _log('${t.key} 反查失败：$e');
    }
    return null;
  }

  Future<String?> _netease(Track t) async {
    final res = await http.get(
      Uri.parse('https://music.163.com/api/song/detail?ids=[${t.id}]'),
      headers: const {'User-Agent': _ua, 'Referer': 'https://music.163.com'},
    ).timeout(const Duration(seconds: 10));
    final root = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
    final songs = root['songs'];
    if (songs is List && songs.isNotEmpty && songs.first is Map) {
      final m = Map<String, dynamic>.from(songs.first as Map);
      final al = m['album'] is Map ? Map<String, dynamic>.from(m['album'] as Map) : <String, dynamic>{};
      final pic = normalizeArtUrl(al['picUrl']?.toString());
      if (pic != null) return pic;
      final picId = al['picId']?.toString() ?? al['pic_str']?.toString() ?? '';
      if (picId.isNotEmpty && int.tryParse(picId) != null) return neteasePicUrl(picId);
    }
    return null;
  }

  Future<String?> _kugou(Track t) async {
    final hash = (t.hash ?? (t.id.length > 16 ? t.id : ''));
    if (hash.isEmpty) return null;
    final res = await http.get(
      Uri.parse('https://m.kugou.com/app/i/getSongInfo.php?cmd=playInfo&hash=$hash'),
      headers: const {'User-Agent': _ua},
    ).timeout(const Duration(seconds: 10));
    final root = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
    for (final k in ['imgUrl', 'album_img', 'albumImg', 'picUrl']) {
      final v = normalizeArtUrl(root[k]?.toString());
      if (v != null) return v;
    }
    return null;
  }

  /// 播放时音源/补全链路给出的封面直接收进缓存
  Future<void> accept(Track t, String? url) async {
    final v = normalizeArtUrl(url);
    if (v == null) return;
    await _put(t.key, v);
    _log('${t.key} <- $v');
  }
}
