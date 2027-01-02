import 'dart:convert';

/// 平台代号遵循洛雪自定义源规范：wy/kg/tx/kw/mg/qs
const platformCodes = ['wy', 'kg', 'tx', 'kw', 'mg', 'qs'];
const platformLabels = ['网易云', '酷狗', 'QQ音乐', '酷我', '咪咕', '汽水'];

/// 统一封面地址：补全协议、替换酷狗占位符与尺寸参数、网易云缩略图参数。
/// 不强制升级 http → https：酷狗 imge 等 CDN 在部分网络下只提供明文地址，
/// 由 artCandidates() 生成协议互切候选，Manifest 也已允许明文流量。
String? normalizeArtUrl(String? raw) {
  if (raw == null) return null;
  var s = raw.trim();
  if (s.isEmpty) return null;
  if (s.startsWith('//')) s = 'https:$s';
  if (!s.startsWith('http://') && !s.startsWith('https://')) return null;
  s = s.replaceAll('{size}', '400')
      .replaceAll('/100/', '/400/')
      .replaceAll('?param=130y130', '?param=300y300');
  if (s.contains('music.126.net') && !s.contains('?')) s = '$s?param=300y300';
  return s;
}

String platformLabel(String code) {
  final i = platformCodes.indexOf(code);
  return i < 0 ? code : platformLabels[i];
}

class Track {
  final String id;
  final String name;
  final String singer;
  final String album;
  final String source;
  final int durationMs;
  final String? cover;
  final String? hash;
  final String? albumId;
  final Map<String, dynamic> types;
  final Map<String, dynamic> extra;

  const Track({
    required this.id,
    required this.name,
    required this.singer,
    required this.source,
    this.album = '',
    this.durationMs = 0,
    this.cover,
    this.hash,
    this.albumId,
    this.types = const {},
    this.extra = const {},
  });

  String get key => '$source:$id';

  String get durationText {
    final s = (durationMs / 1000).floor();
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  /// 洛雪音源脚本需要的 musicInfo 结构
  Map<String, dynamic> toMusicInfo() => {
        'id': id,
        'songmid': id,
        'name': name,
        'singer': singer,
        'albumName': album,
        'album': album,
        'interval': durationMs > 0 ? (durationMs / 1000).round().toString() : '',
        'hash': hash ?? id,
        'albumId': albumId ?? '',
        '_types': types,
        ...extra,
      };

  Track copyWith({String? cover, String? hash, String? albumId}) => Track(
        id: id,
        name: name,
        singer: singer,
        source: source,
        album: album,
        durationMs: durationMs,
        cover: cover ?? this.cover,
        hash: hash ?? this.hash,
        albumId: albumId ?? this.albumId,
        types: types,
        extra: extra,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'singer': singer,
        'album': album,
        'source': source,
        'durationMs': durationMs,
        'cover': cover,
        'hash': hash,
        'albumId': albumId,
        'types': types,
        'extra': extra,
      };

  factory Track.fromJson(Map<String, dynamic> j) => Track(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        singer: (j['singer'] ?? '').toString(),
        source: (j['source'] ?? 'wy').toString(),
        album: (j['album'] ?? '').toString(),
        durationMs: (j['durationMs'] is num) ? (j['durationMs'] as num).toInt() : 0,
        cover: j['cover']?.toString(),
        hash: j['hash']?.toString(),
        albumId: j['albumId']?.toString(),
        types: (j['types'] is Map)
            ? Map<String, dynamic>.from(j['types'] as Map)
            : const {},
        extra: (j['extra'] is Map)
            ? Map<String, dynamic>.from(j['extra'] as Map)
            : const {},
      );

  static List<Track> listFromJson(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => Track.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static String listToJson(List<Track> list) =>
      jsonEncode(list.map((e) => e.toJson()).toList());
}

class LyricLine {
  final Duration time;
  final String text;
  const LyricLine(this.time, this.text);
}

List<LyricLine> parseLrc(String? lrc) {
  if (lrc == null || lrc.isEmpty) return [];
  final out = <LyricLine>[];
  final re = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
  for (final line in const LineSplitter().convert(lrc)) {
    final matches = re.allMatches(line).toList();
    if (matches.isEmpty) continue;
    final text = line.replaceAll(RegExp(r'\[[^\]]*\]'), '').trim();
    for (final m in matches) {
      final min = int.tryParse(m.group(1) ?? '0') ?? 0;
      final sec = int.tryParse(m.group(2) ?? '0') ?? 0;
      var ms = int.tryParse(m.group(3) ?? '0') ?? 0;
      if ((m.group(3) ?? '').length == 2) ms *= 10;
      out.add(LyricLine(Duration(minutes: min, seconds: sec, milliseconds: ms), text));
    }
  }
  out.sort((a, b) => a.time.compareTo(b.time));
  return out;
}
