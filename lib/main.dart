import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/theme.dart';
import 'services/lx_source.dart';
import 'services/player.dart';
import 'services/update.dart';
import 'state/app_state.dart';
import 'ui/app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  audioHandler = await AudioService.init(
    builder: () => MusicAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.msapp.music.audio',
      androidNotificationChannelName: 'MS 音乐播放',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: false,
      androidNotificationIcon: 'mipmap/ic_launcher',
    ),
  );
  runApp(MsApp(prefs: prefs));
}

class MsApp extends StatelessWidget {
  final SharedPreferences prefs;
  const MsApp({super.key, required this.prefs});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppState(prefs)),
        ChangeNotifierProvider(create: (_) => LxSource()),
        ChangeNotifierProvider(
          create: (c) => PlayerController(
            app: c.read<AppState>(),
            source: c.read<LxSource>(),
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
