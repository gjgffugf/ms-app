import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/motion.dart';
import '../core/theme.dart';
import '../services/lx_source.dart';
import '../services/update.dart';
import '../state/app_state.dart';
import 'glass.dart';
import 'pages/library_page.dart';
import 'pages/search_page.dart';
import 'pages/settings_page.dart';
import 'widgets/mini_player.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  double _opacity = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final app = context.read<AppState>();
      context.read<LxSource>().initialize(app.sourceUrl);
      // 静默检查更新，不打扰启动流程
      context.read<UpdateService>().check();
    });
  }

  void _switch(int i) {
    if (i == _index) return;
    setState(() => _opacity = .82);
    Future.delayed(const Duration(milliseconds: 90), () {
      if (!mounted) return;
      setState(() { _index = i; _opacity = 1; });
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = const [SearchPage(), LibraryPage(), SettingsPage()];
    final nav = NavigationBar(
      selectedIndex: _index,
      onDestinationSelected: _switch,
      destinations: const [
        NavigationDestination(icon: Icon(Icons.search_rounded), selectedIcon: Icon(Icons.search_rounded), label: '发现'),
        NavigationDestination(icon: Icon(Icons.library_music_outlined), selectedIcon: Icon(Icons.library_music_rounded), label: '曲库'),
        NavigationDestination(icon: Icon(Icons.tune_outlined), selectedIcon: Icon(Icons.tune_rounded), label: '设置'),
      ],
    );

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: AmbientBackground(
        child: SafeArea(
          bottom: false,
          child: AnimatedOpacity(
            opacity: _opacity,
            duration: kFastDuration,
            curve: kSpringish,
            child: IndexedStack(index: _index, children: pages),
          ),
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayer(),
          isGlass(context)
              ? GlassSurface(radius: 0, blur: 18, padding: EdgeInsets.zero, force: true, child: nav)
              : nav,
        ],
      ),
    );
  }
}
