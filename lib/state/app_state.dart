import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/models.dart';

/// 用户指定的洛雪星海音源（在线导入地址）
const kDefaultSourceUrl =
    'https://gh-proxy.org/raw.githubusercontent.com/pdone/lx-music-source/main/xinghai/latest.js';
/// 国内加速不可达时的直连回退
const kFallbackSourceUrl =
    'https://raw.githubusercontent.com/pdone/lx-music-source/main/xinghai/latest.js';

const kQualities = ['128k', '192k', '320k', 'flac', 'hires', 'atmos', 'master', 'spatial'];

String qualityLabel(String q) => switch (q) {
      '128k' => '标准 128k',
      '192k' => '较高 192k',
      '320k' => '高品质 320k',
      'flac' => '无损 FLAC',
      'hires' => 'Hi-Res',
      'atmos' => '全景声',
      'atmos_plus' => '全景声 Plus',
      'master' => '母带',
      'spatial' => '空间音频',
      _ => q,
    };

class AppState extends ChangeNotifier {
  final SharedPreferences prefs;
  AppState(this.prefs) {
    _glass = prefs.getBool('glass') ?? false;
    _themeMode = prefs.getInt('themeMode') ?? 0;
    _quality = prefs.getString('quality') ?? '320k';
    _sourceUrl = prefs.getString('sourceUrl') ?? kDefaultSourceUrl;
    _volume = prefs.getDouble('volume') ?? 1.0;
    _lyricStyle = prefs.getString('lyricStyle') ?? 'classic';
    _lyricScale = prefs.getDouble('lyricScale') ?? 1.0;
    _glow = prefs.getDouble('glow') ?? 0.6;
    _highRefresh = prefs.getBool('highRefresh') ?? true;
    liked = Track.listFromJson(prefs.getString('liked'));
    recent = Track.listFromJson(prefs.getString('recent'));
    final raw = prefs.getString('playlists');
    if (raw != null && raw.isNotEmpty) {
      try {
        final m = jsonDecode(raw) as Map;
        playlists = m.map((k, v) => MapEntry(k.toString(), Track.listFromJson(jsonEncode(v))));
      } catch (_) {
        playlists = {};
      }
    }
  }

  late bool _glass;
  late int _themeMode; // 0 跟随系统, 1 浅色, 2 深色
  late String _quality;
  late String _sourceUrl;
  late double _volume;
  late String _lyricStyle;   // classic / shangyang / liuguang
  late double _lyricScale;
  late double _glow;
  late bool _highRefresh;
  List<Track> liked = [];
  List<Track> recent = [];
  Map<String, List<Track>> playlists = {};

  bool get glass => _glass;
  int get themeMode => _themeMode;
  String get quality => _quality;
  String get sourceUrl => _sourceUrl;
  double get volume => _volume;
  String get lyricStyle => _lyricStyle;
  double get lyricScale => _lyricScale;
  double get glow => _glow;
  bool get highRefresh => _highRefresh;
  ThemeMode get materialThemeMode => switch (_themeMode) { 1 => ThemeMode.light, 2 => ThemeMode.dark, _ => ThemeMode.system };

  set glass(bool v) { _glass = v; prefs.setBool('glass', v); notifyListeners(); }
  set themeMode(int v) { _themeMode = v; prefs.setInt('themeMode', v); notifyListeners(); }
  set quality(String v) { _quality = v; prefs.setString('quality', v); notifyListeners(); }
  set sourceUrl(String v) { _sourceUrl = v.trim(); prefs.setString('sourceUrl', _sourceUrl); notifyListeners(); }
  set volume(double v) { _volume = v.clamp(0.0, 1.0); prefs.setDouble('volume', _volume); notifyListeners(); }
  set lyricStyle(String v) { _lyricStyle = v; prefs.setString('lyricStyle', v); notifyListeners(); }
  set lyricScale(double v) { _lyricScale = v.clamp(0.8, 1.4); prefs.setDouble('lyricScale', _lyricScale); notifyListeners(); }
  set glow(double v) { _glow = v.clamp(0.0, 1.0); prefs.setDouble('glow', _glow); notifyListeners(); }
  set highRefresh(bool v) { _highRefresh = v; prefs.setBool('highRefresh', v); notifyListeners(); }

  /// 播放时补全的封面同步回曲库，避免列表一直显示占位图
  void updateCover(String key, String art) {
    void patch(List<Track> list) {
      for (var i = 0; i < list.length; i++) {
        if (list[i].key == key) list[i] = list[i].copyWith(cover: art);
      }
    }
    patch(liked);
    patch(recent);
    for (final l in playlists.values) patch(l);
    _saveLists();
    notifyListeners();
  }

  bool isLiked(Track t) => liked.any((e) => e.key == t.key);

  void toggleLike(Track t) {
    if (isLiked(t)) {
      liked.removeWhere((e) => e.key == t.key);
    } else {
      liked.insert(0, t);
    }
    _saveLists();
    notifyListeners();
  }

  void addRecent(Track t) {
    recent.removeWhere((e) => e.key == t.key);
    recent.insert(0, t);
    if (recent.length > 200) recent = recent.sublist(0, 200);
    _saveLists();
    notifyListeners();
  }

  void clearRecent() { recent = []; _saveLists(); notifyListeners(); }

  void createPlaylist(String name) {
    if (name.trim().isEmpty || playlists.containsKey(name)) return;
    playlists[name.trim()] = <Track>[];
    _saveLists();
    notifyListeners();
  }

  void deletePlaylist(String name) {
    playlists.remove(name);
    _saveLists();
    notifyListeners();
  }

  void addToPlaylist(String name, Track t) {
    final list = playlists.putIfAbsent(name, () => <Track>[]);
    if (!list.any((e) => e.key == t.key)) list.add(t);
    _saveLists();
    notifyListeners();
  }

  void removeFromPlaylist(String name, Track t) {
    playlists[name]?.removeWhere((e) => e.key == t.key);
    _saveLists();
    notifyListeners();
  }

  void _saveLists() {
    prefs.setString('liked', Track.listToJson(liked));
    prefs.setString('recent', Track.listToJson(recent));
    prefs.setString('playlists', jsonEncode(playlists.map((k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()))));
  }
}
