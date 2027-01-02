import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/permissions.dart';
import 'core/refresh.dart';
import 'core/theme.dart';
import 'services/artwork.dart';
import 'services/lx_source.dart';
import 'services/player.dart';
import 'services/update.dart';
import 'state/app_state.dart';
import 'ui/app_shell.dart';

/// 启动诊断信息写入本地，供「设置 → 关于」查看，避免异常时只留白屏。
const String kDiagKey = 'startup_diagnostics';

Future<void> _record(SharedPreferences prefs, String msg) async {
  final old = prefs.getString(kDiagKey) ?? '';
  final line = '${DateTime.now().toIso8601String().substring(0, 19)} $msg';
  await prefs.setString(kDiagKey, '$old\n$line'.trim());
}

/// 供其他模块记录启动/运行时诊断（设置 → 关于 → 启动诊断可查看）
Future<void> recordDiagnostics(String msg) async {
  final prefs = await SharedPreferences.getInstance();
  await _record(prefs, msg);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();

  // 构建期异常在 release 下默认是灰白屏，改成可读的错误页
  ErrorWidget.builder = (details) => Material(
        child: ColoredBox(
          color: const Color(0xFF1B1B22),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.error_outline_rounded, color: Colors.orangeAccent, size: 42),
                  const SizedBox(height: 12),
                  const Text('界面渲染出错', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  Text(details.exceptionAsString(),
                      style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
                ]),
              ),
            ),
          ),
        ),
      );

  FlutterError.onError = (d) {
    unawaited(_record(prefs, 'FlutterError ${d.exceptionAsString()}'));
    FlutterError.presentError(d);
  };

  // 首帧不等待任何平台服务：AudioService.init 在部分机型上会因前台服务
  // 绑定失败而挂起，导致 runApp 迟迟不执行 —— 表现为「白屏加载不出来」。
  // 先创建本地播放器并立即渲染，再在后台尝试接入通知栏/媒体按键（复用同一实例）。
  audioHandler = MusicAudioHandler();
  runZonedGuarded(
    () => runApp(MsApp(prefs: prefs)),
    (e, s) => unawaited(_record(prefs, '未捕获异常 $e')),
  );
  // 首帧之后立刻申请通知权限（仅首次启动）并自适应设备最高刷新率
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(() async {
      try {
        final status = await ensureNotificationPermission();
        await _record(prefs, '启动检查通知权限：$status');
      } catch (e) {
        await _record(prefs, '通知权限检查失败：$e');
      }
      if (prefs.getBool('highRefresh') ?? true) {
        final hz = await RefreshRate.applyHighest();
        await _record(prefs, '刷新率已设为 ${RefreshRate.label(hz)}');
      }
    }());
  });
  unawaited(() async {
    try {
      await AudioService.init(
        builder: () => audioHandler,
        config: AudioServiceConfig(
          androidNotificationChannelId: 'com.msapp.music.audio',
          androidNotificationChannelName: 'MS 音乐播放',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: false,
          androidNotificationIcon: 'mipmap/ic_launcher',
        ),
      ).timeout(const Duration(seconds: 10));
      await _record(prefs, '通知栏服务就绪');
    } catch (e) {
      await _record(prefs, '通知栏服务不可用，已降级为本地播放：$e');
    }
  }());
}

class MsApp extends StatelessWidget {
  final SharedPreferences prefs;
  const MsApp({super.key, required this.prefs});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppState(prefs)),
        ChangeNotifierProvider(create: (_) => ArtworkService(prefs)),
        ChangeNotifierProvider(create: (_) => LxSource()),
        ChangeNotifierProvider(
          create: (c) => PlayerController(
            app: c.read<AppState>(),
            source: c.read<LxSource>(),
            artwork: c.read<ArtworkService>(),
          ),
        ),
        ChangeNotifierProvider(create: (_) => UpdateService()),
      ],
      child: Consumer<AppState>(
        builder: (_, app, __) => MaterialApp(
          title: 'MS 音乐',
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(Brightness.light, app.glass),
          darkTheme: buildAppTheme(Brightness.dark, app.glass),
          themeMode: app.materialThemeMode,
          home: const AppShell(),
        ),
      ),
    );
  }
}
