import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../core/constants.dart';
import '../core/models.dart';
import 'delta_patch.dart';

/// 一个可用差分包：从 from 版本合成到 to 版本
class DeltaInfo {
  final int from;
  final int to;
  final String file;
  final int size;
  final String baseSha256;
  final String targetSha256;

  const DeltaInfo({
    required this.from,
    required this.to,
    required this.file,
    required this.size,
    required this.baseSha256,
    required this.targetSha256,
  });

  String get sizeText => '${(size / 1048576).toStringAsFixed(1)} MB';
}

class UpdateInfo {
  final String version;
  final String tag;
  final String apk;
  final int build;
  final int size;
  final String changelog;
  final List<DeltaInfo> patches;

  const UpdateInfo({
    required this.version,
    required this.tag,
    required this.apk,
    required this.build,
    this.size = 0,
    this.changelog = '',
    this.patches = const [],
  });

  bool get hasUpdate => build > kAppBuild;
  String get sizeText => size <= 0 ? '未知大小' : '${(size / 1048576).toStringAsFixed(1)} MB';
}

enum DownloadStatus { preparing, running, done, failed, canceled }

class DownloadTask {
  final String id;
  final String url;
  final String fileName;
  final bool isApk;
  int received = 0;
  int total = 0;
  DownloadStatus status = DownloadStatus.preparing;
  String? error;
  String? path;

  DownloadTask({required this.id, required this.url, required this.fileName, this.isApk = false});

  double get progress => total > 0 ? (received / total).clamp(0.0, 1.0) : 0;
  bool get finished => status == DownloadStatus.done ||
      status == DownloadStatus.failed ||
      status == DownloadStatus.canceled;
  String get statusText => switch (status) {
        DownloadStatus.preparing => '准备中',
        DownloadStatus.running => '下载中',
        DownloadStatus.done => '已完成',
        DownloadStatus.failed => '失败',
        DownloadStatus.canceled => '已取消',
      };
}

/// 检查更新（gh-proxy.com） + 通用下载模块（安装包走 v4.gh-proxy.com）。
class UpdateService extends ChangeNotifier {
  static const _native = MethodChannel('ms_app/native');

  UpdateInfo? info;
  bool checking = false;
  String? checkError;
  DateTime? lastCheck;
  final Map<String, DownloadTask> tasks = {};
  final Map<String, http.Client> _clients = {};
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  DownloadTask? get apkTask => tasks['apk'];
  DownloadTask? get deltaTask => tasks['delta'];

  /// 差量更新状态：idle / downloading / patching / ready / failed
  String deltaStage = 'idle';
  double deltaPatchProgress = 0;
  String? deltaError;
  String? patchedApkPath;

  /// 当前安装版本能用的差分包
  DeltaInfo? deltaForCurrent() {
    final u = info;
    if (u == null || !u.hasUpdate) return null;
    for (final p in u.patches) {
      if (p.from == kAppBuild && p.to == u.build) return p;
    }
    return null;
  }

  /// 差分包下载也走 v4.gh-proxy.com，失败直连兜底
  String _deltaProxyUrl(String tag, String file) =>
      '$kDownloadProxy${_deltaDirectUrl(tag, file)}';
  String _deltaDirectUrl(String tag, String file) =>
      'https://github.com/$kRepo/releases/download/$tag/$file';
  List<DownloadTask> get allTasks => tasks.values.toList()
    ..sort((a, b) => a.id.compareTo(b.id));

  Future<UpdateInfo?> check() async {
    if (checking) return info;
    checking = true;
    checkError = null;
    notifyListeners();
    for (final url in [
      kVersionJsonUrl,
      kLatestApiUrl,
      kDirectVersionJsonUrl,
      kDirectLatestApiUrl,
    ]) {
      try {
        final res = await http.get(
          Uri.parse(url),
          headers: const {'User-Agent': 'ms-app', 'Accept': 'application/json'},
        ).timeout(const Duration(seconds: 15));
        if (res.statusCode != 200) continue;
        final raw = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        if (raw is! Map) continue;
        final parsed = _parse(Map<String, dynamic>.from(raw));
        if (parsed == null) continue;
        info = parsed;
        lastCheck = DateTime.now();
        checking = false;
        notifyListeners();
        return parsed;
      } catch (_) {}
    }
    checking = false;
    checkError = '检查更新失败，请检查网络或稍后重试';
    notifyListeners();
    return null;
  }

  UpdateInfo? _parse(Map<String, dynamic> d) {
    // 兼容 version.json 与 GitHub Releases API 两种结构
    final tag = (d['tag'] ?? d['tag_name'] ?? '').toString();
    if (tag.isEmpty) return null;
    String version = (d['version'] ?? '').toString();
    int build = d['build'] is num ? (d['build'] as num).toInt() : 0;
    if (version.isEmpty) {
      version = tag.replaceFirst(RegExp(r'^v'), '').split('+').first;
    }
    if (build == 0) {
      final m = RegExp(r'\+(\d+)$').firstMatch(tag);
      build = m == null ? 0 : int.tryParse(m.group(1)!) ?? 0;
    }
    String apk = (d['apk'] ?? '').toString();
    int size = d['size'] is num ? (d['size'] as num).toInt() : 0;
    final assets = d['assets'];
    if (assets is List) {
      for (final a in assets) {
        if (a is Map && a['name'].toString().endsWith('.apk')) {
          apk = a['name'].toString();
          size = a['size'] is num ? (a['size'] as num).toInt() : size;
          break;
        }
      }
    }
    if (apk.isEmpty) apk = 'app-release.apk';
    final patches = <DeltaInfo>[];
    final plist = d['patches'];
    if (plist is List) {
      for (final e in plist) {
        if (e is! Map) continue;
        final m = Map<String, dynamic>.from(e);
        final f = (m['file'] ?? '').toString();
        if (f.isEmpty || (m['baseSha256'] ?? '').toString().isEmpty ||
            (m['targetSha256'] ?? '').toString().isEmpty) continue;
        patches.add(DeltaInfo(
          from: m['from'] is num ? (m['from'] as num).toInt() : 0,
          to: m['to'] is num ? (m['to'] as num).toInt() : 0,
          file: f,
          size: m['size'] is num ? (m['size'] as num).toInt() : 0,
          baseSha256: m['baseSha256'].toString(),
          targetSha256: m['targetSha256'].toString(),
        ));
      }
    }
    return UpdateInfo(
      version: version,
      tag: tag,
      apk: apk,
      build: build,
      size: size,
      changelog: (d['changelog'] ?? d['body'] ?? '优化播放体验').toString().trim(),
      patches: patches,
    );
  }

  /// 安装包：优先 v4.gh-proxy.com，失败再直连兜底
  Future<void> downloadApk([UpdateInfo? given]) async {
    final u = given ?? info;
    if (u == null) return;
    await startDownload(
      id: 'apk',
      url: releaseApkProxyUrl(u.tag, u.apk),
      fileName: 'ms-app-${u.tag.replaceAll(RegExp(r'[^\w.+-]'), '_')}.apk',
      isApk: true,
      fallbackUrl: releaseApkDirectUrl(u.tag, u.apk),
    );
  }

  /// 差量更新：下载补丁 → 校验底包 → 合成 APK → 校验目标 → 供安装。
  /// 任一环节失败自动回退全量包下载。
  Future<bool> updateWithDelta() async {
    final p = deltaForCurrent();
    final u = info;
    if (p == null || u == null) {
      await downloadApk();
      return false;
    }
    try {
      deltaStage = 'downloading';
      deltaError = null;
      deltaPatchProgress = 0;
      notifyListeners();
      await startDownload(
        id: 'delta',
        url: _deltaProxyUrl(u.tag, p.file),
        fileName: p.file,
        fallbackUrl: _deltaDirectUrl(u.tag, p.file),
        subDir: 'updates',
      );
      final task = deltaTask;
      if (task == null || task.status != DownloadStatus.done || task.path == null) {
        throw StateError(task?.error ?? '差分包下载失败');
      }

      deltaStage = 'patching';
      notifyListeners();
      final base = await _native.invokeMethod<String>('getBaseApkPath');
      if (base == null || base.isEmpty) throw StateError('无法读取已安装 APK');
      final baseSha = await sha256File(base);
      if (baseSha.toLowerCase() != p.baseSha256.toLowerCase()) {
        throw StateError('底包校验不匹配，需下载完整安装包');
      }

      final ext = await getExternalStorageDirectory();
      if (ext == null) throw StateError('无法获取存储目录');
      final dir = Directory('${ext.path}/updates');
      await dir.create(recursive: true);
      final out = '${dir.path}/patched-${u.tag.replaceAll(RegExp(r'[^\w.+-]'), '_')}.apk';
      final result = await DeltaPatcher.apply(base, task.path!, out,
          onProgress: (v) {
        deltaPatchProgress = v;
        notifyListeners();
      });
      final sha = result[0] as String;
      if (sha.toLowerCase() != p.targetSha256.toLowerCase()) {
        await File(out).delete();
        throw StateError('合成结果校验失败');
      }
      patchedApkPath = out;
      deltaStage = 'ready';
      notifyListeners();
      return true;
    } catch (e) {
      deltaError = e.toString().replaceFirst('Exception: ', '');
      deltaStage = 'failed';
      notifyListeners();
      await downloadApk();
      return false;
    }
  }

  Future<bool> installPatchedApk() async {
    final p = patchedApkPath;
    if (p == null || deltaStage != 'ready') return false;
    try {
      return await _native.invokeMethod<bool>('installApk', {'path': p}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 音乐下载：拿到音源直链后落盘到应用外部目录
  Future<void> downloadTrack(Track t, String url, {String quality = ''}) async {
    var ext = '.mp3';
    try {
      final p = Uri.parse(url).path.toLowerCase();
      if (p.contains('.flac')) ext = '.flac';
      else if (p.contains('.m4a') || p.contains('.mp4')) ext = '.m4a';
      else if (p.contains('.ogg')) ext = '.ogg';
    } catch (_) {}
    final safe = '${t.name}_${t.singer}'
        .replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_');
    final suffix = quality.isEmpty ? '' : '_$quality';
    await startDownload(
      id: 'track:${t.key}:$quality',
      url: url,
      fileName: '${safe.length > 70 ? safe.substring(0, 70) : safe}$suffix$ext',
    );
  }

  Future<void> startDownload({
    required String id,
    required String url,
    required String fileName,
    bool isApk = false,
    String? fallbackUrl,
    String? subDir,
  }) async {
    final old = tasks[id];
    if (old != null && !old.finished) cancel(id);
    final base = await getExternalStorageDirectory();
    if (base == null) throw StateError('无法获取存储目录');
    final dir = Directory('${base.path}/${subDir ?? (isApk ? 'updates' : 'music')}');
    await dir.create(recursive: true);
    final path = '${dir.path}/$fileName';
    final task = DownloadTask(id: id, url: url, fileName: fileName, isApk: isApk)
      ..path = path;
    tasks[id] = task;
    notifyListeners();

    await _run(task, path, url);
    if (task.status == DownloadStatus.failed && fallbackUrl != null) {
      await _run(task, path, fallbackUrl);
    }
  }

  Future<void> _run(DownloadTask task, String path, String url) async {
    final client = http.Client();
    _clients[task.id] = client;
    task.status = DownloadStatus.preparing;
    task.error = null;
    task.received = 0;
    notifyListeners();
    IOSink? sink;
    try {
      final req = http.Request('GET', Uri.parse(url))
        ..headers.addAll({'User-Agent': 'ms-app', 'Accept-Encoding': 'identity'});
      final res = await client.send(req).timeout(const Duration(seconds: 30));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('HTTP ${res.statusCode}');
      }
      task.total = res.contentLength ?? 0;
      task.status = DownloadStatus.running;
      sink = File(path).openWrite();
      await for (final chunk in res.stream) {
        sink.add(chunk);
        task.received += chunk.length;
        final now = DateTime.now();
        if (now.difference(_lastNotify).inMilliseconds > 90) {
          _lastNotify = now;
          notifyListeners();
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      task.status = DownloadStatus.done;
    } catch (e) {
      try { await sink?.close(); } catch (_) {}
      if (task.status != DownloadStatus.canceled) {
        task.status = DownloadStatus.failed;
        task.error = e.toString().replaceFirst('Exception: ', '');
      }
    } finally {
      if (_clients[task.id] == client) _clients.remove(task.id);
      client.close();
      notifyListeners();
    }
  }

  void cancel(String id) {
    final t = tasks[id];
    if (t == null || t.finished) return;
    t.status = DownloadStatus.canceled;
    _clients.remove(id)?.close();
    notifyListeners();
  }

  void remove(String id) {
    cancel(id);
    tasks.remove(id);
    notifyListeners();
  }

  Future<bool> installApk() async {
    final p = apkTask?.path;
    if (p == null || apkTask?.status != DownloadStatus.done) return false;
    try {
      return await _native.invokeMethod<bool>('installApk', {'path': p}) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openFile(String path) async {
    try {
      return await _native.invokeMethod<bool>('openFile', {'path': path}) ?? false;
    } catch (_) {
      return false;
    }
  }
}
