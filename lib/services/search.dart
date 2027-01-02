import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/models.dart';

/// 搜索只负责拿「音乐 id / hash + 元数据」，播放直链由洛雪音源脚本提供。
class SearchService {
  static const _ua = 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 Chrome/120 Safari/537.36';

  Future<List<Track>> search(String keyword, String platform, int page) async {
    final kw = keyword.trim();
    if (kw.isEmpty) return [];
    final jobs = <Future<List<Track>>>[];
    if (platform == 'all' || platform == 'wy') jobs.add(_netease(kw, page));
    if (platform == 'all' || platform == 'kg') jobs.add(_kugou(kw, page));
    final results = await Future.wait(jobs.map((f) => f.catchError((_) => <Track>[])));
    if (results.length == 1) return results.first;
    // 聚合模式：交替穿插两个平台的结果
    final a = results[0], b = results[1];
    final out = <Track>[];
    final n = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < n; i++) {
      if (i < a.length) out.add(a[i]);
      if (i < b.length) out.add(b[i]);
    }
    return out;
  }

  Future<List<Track>> _netease(String kw, int page) async {
    final res = await http.post(
      Uri.parse('https://music.163.com/api/search/get/web'),
      headers: {
        'User-Agent': _ua,
        'Referer': 'https://music.163.com',
        'Content-Type': 'application/x-www-form-urlencoded',
        'Cookie': 'appver=2.0.2; os=Android',
      },
      body: {'s': kw, 'type': '1', 'offset': (page * 30).toString(), 'limit': '30'},
    ).timeout(const Duration(seconds: 12));
    final root = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
    final songs = root['result']?['songs'];
    if (songs is! List) return [];
    return songs.map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      final artists = (m['artists'] as List?) ?? [];
      final album = m['album'] is Map ? Map<String, dynamic>.from(m['album'] as Map) : {};
      return Track(
        id: (m['id'] ?? '').toString(),
        name: (m['name'] ?? '').toString(),
        singer: artists.map((a) => (a is Map ? a['name'] : '')?.toString() ?? '').where((s) => s.isNotEmpty).join(' / '),
        album: (album['name'] ?? '').toString(),
        source: 'wy',
        durationMs: (m['duration'] is num) ? (m['duration'] as num).toInt() : 0,
        cover: normalizeArtUrl(album['picUrl']?.toString()),
        extra: {'fee': m['fee']},
      );
    }).where((t) => t.id.isNotEmpty).toList();
  }

  Future<List<Track>> _kugou(String kw, int page) async {
    final uri = Uri.https('mobilecdn.kugou.com', '/api/v3/search/song', {
      'keyword': kw,
      'page': (page + 1).toString(),
      'pagesize': '30',
      'showtype': '1',
      'plat': '0',
    });
    final res = await http
        .get(uri, headers: {'User-Agent': _ua})
        .timeout(const Duration(seconds: 12));
    final root = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
    final info = root['data']?['info'];
    if (info is! List) return [];
    return info.map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      final types = <String, dynamic>{};
      void put(String q, String field) {
        final v = m[field];
        if (v != null && v.toString().isNotEmpty && v.toString().length > 16) {
          types[q] = {'hash': v.toString()};
        }
      }
      put('128k', 'hash');
      put('320k', '320hash');
      put('flac', 'sqhash');
      put('hires', 'hires_hash');
      put('master', 'hash_320');
      final hash = (m['hash'] ?? '').toString();
      return Track(
        id: hash.isNotEmpty ? hash : (m['audio_id'] ?? '').toString(),
        name: (m['songname'] ?? m['songNameOrig'] ?? '').toString(),
        singer: (m['singername'] ?? '').toString(),
        album: (m['album_name'] ?? '').toString(),
        source: 'kg',
        durationMs: (m['duration'] is num) ? (m['duration'] as num).toInt() * 1000 : 0,
        hash: hash,
        albumId: m['album_id']?.toString(),
        types: types,
        extra: {'songmid': m['audio_id']?.toString() ?? ''},
      );
    }).where((t) => t.id.isNotEmpty).toList();
  }

  /// 网易云歌词（酷狗歌词走音源 lyric 事件）
  Future<String?> neteaseLyric(String id) async {
    try {
      final res = await http.get(
        Uri.parse('https://music.163.com/api/song/lyric?id=$id&lv=1&kv=1&tv=-1'),
        headers: const {'User-Agent': _ua, 'Referer': 'https://music.163.com'},
      ).timeout(const Duration(seconds: 8));
      final root = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      return root['lrc']?['lyric']?.toString();
    } catch (_) {
      return null;
    }
  }

  /// 酷狗封面补全（音源 pic 事件没有返回时使用）
  Future<String?> kugouCover(String hash) async {
    try {
      final res = await http
          .get(Uri.parse('https://m.kugou.com/app/i/getSongInfo.php?cmd=playInfo&hash=$hash'),
              headers: const {'User-Agent': _ua})
          .timeout(const Duration(seconds: 8));
      final root = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final img = root['imgUrl']?.toString() ?? root['album_img']?.toString();
      return normalizeArtUrl(img);
    } catch (_) {
      return null;
    }
  }
}
