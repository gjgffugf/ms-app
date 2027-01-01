import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import '../core/models.dart';
import '../state/app_state.dart';
import 'lx_host.dart';

/// 星海音源（洛雪自定义源脚本）管理器：
/// 在线拉取 latest.js -> 交给 JS 宿主执行 -> 通过 request 事件换取播放直链。
class LxSource extends ChangeNotifier {
  final LxHost host = LxHost();

  Map<String, List<String>> qualitys = {};
  bool ready = false;
  String status = '未加载';
  String? error;
  String? updateLog;
  final List<String> logs = [];

  LxSource() {
    host.onEvent = _onEvent;
    host.onLog = (m) {
      if (logs.length > 60) logs.removeAt(0);
      logs.add(m);
    };
  }

  void _onEvent(String event, Map<String, dynamic> data) {
    if (event == 'inited') {
      final src = data['sources'];
      if (src is Map) {
        qualitys = src.map((k, v) {
          final list = (v is Map && v['qualitys'] is List)
              ? (v['qualitys'] as List).map((e) => e.toString()).toList()
              : <String>[];
          return MapEntry(k.toString(), list);
        });
      }
      ready = true;
      status = '已就绪 · ${qualitys.length} 个平台';
      error = null;
      notifyListeners();
    } else if (event == 'updateAlert') {
      updateLog = data['log']?.toString();
      notifyListeners();
    }
  }

  List<String> availableQualities(String source) =>
      qualitys[source] ?? const ['128k', '320k', 'flac'];

  Future<String> _fetchScript(String url) async {
    final candidates = <String>[
      url,
      if (url != kFallbackSourceUrl) kFallbackSourceUrl,
    ];
    for (final u in candidates) {
      try {
        final res = await http
            .get(Uri.parse(u), headers: const {'User-Agent': 'lx-music'})
            .timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) {
          final text = utf8.decode(res.bodyBytes, allowMalformed: true);
          if (text.length > 800 && text.contains('globalThis.lx')) return text;
        }
      } catch (_) {}
    }
    // 最后兜底：应用内置的同一份星海音源脚本
    return rootBundle.loadString('assets/xinghai_latest.js');
  }

  Future<void> initialize(String url, {bool reload = false}) async {
    ready = false;
    error = null;
    status = reload ? '重载音源…' : '加载音源…';
    notifyListeners();
    try {
      await host.start();
      if (reload) await host.reset();
      final script = await _fetchScript(url);
      status = '初始化音源脚本…';
      notifyListeners();
      await host.loadScript(script);
      for (var i = 0; i < 60 && !ready; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (!ready) throw StateError('音源脚本未发出 inited 事件（6 秒超时）');
    } catch (e) {
      error = e.toString();
      status = '加载失败';
      notifyListeners();
    }
  }

  Future<String> musicUrl(Track t, String quality) async {
    final v = await host.invoke('request', {
      'source': t.source,
      'action': 'musicUrl',
      'info': {'type': quality, 'musicInfo': t.toMusicInfo()},
    });
    if (v is String && v.startsWith('http')) return v;
    throw Exception('音源未返回有效播放链接');
  }

  Future<String?> lyric(Track t) async {
    final v = await host.invoke('request', {
      'source': t.source,
      'action': 'lyric',
      'info': {'musicInfo': t.toMusicInfo()},
    });
    if (v is Map) return v['lyric']?.toString();
    if (v is String) return v;
    return null;
  }

  Future<String?> pic(Track t) async {
    final v = await host.invoke('request', {
      'source': t.source,
      'action': 'pic',
      'info': {'musicInfo': t.toMusicInfo()},
    });
    if (v is String && v.startsWith('http')) return v;
    return null;
  }
}
