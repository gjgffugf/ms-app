import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../core/constants.dart';
import '../core/models.dart';

class UpdateInfo {
  final String version;
  final String tag;
  final String apk;
  final int build;
  final int size;
  final String changelog;

  const UpdateInfo({
    required this.version,
    required this.tag,
    required this.apk,
    required this.build,
    this.size = 0,
    this.changelog = '',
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
    return UpdateInfo(
      version: version,
      tag: tag,
      apk: apk,
      build: build,
      size: size,
      changelog: (d['changelog'] ?? d['body'] ?? '优化播放体验').toString().trim(),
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
  }) async {
    final old = tasks[id];
    if (old != null && !old.finished) cancel(id);
    final base = await getExternalStorageDirectory();
    if (base == null) throw StateError('无法获取存储目录');
    final dir = Directory('${base.path}/${isApk ? 'updates' : 'music'}');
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
