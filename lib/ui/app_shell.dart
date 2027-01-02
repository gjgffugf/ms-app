import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/permissions.dart';
import '../core/theme.dart';
import '../main.dart' show recordDiagnostics;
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

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final app = context.read<AppState>();
      context.read<LxSource>().initialize(app.sourceUrl);
      // 静默检查更新，不打扰启动流程
      context.read<UpdateService>().check();
    });
    _checkPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 冷启动与每次从后台回到前台都检查通知权限
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkPermission();
  }

  void _checkPermission() {
    Future(() async {
      try {
        final status = await ensureNotificationPermission();
        await recordDiagnostics('进入应用检查通知权限：$status');
      } catch (_) {}
    });
  }

  void _switch(int i) {
    if (i == _index) return;
    setState(() => _index = i);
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
          child: _SlideFadeStack(index: _index, children: pages),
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

/// 底栏切换：旧页轻微左移淡出，新页从右侧滑入淡入；内部仍是 IndexedStack 保活页面状态。
class _SlideFadeStack extends StatefulWidget {
  final int index;
  final List<Widget> children;
  const _SlideFadeStack({required this.index, required this.children});

  @override
  State<_SlideFadeStack> createState() => _SlideFadeStackState();
}

class _SlideFadeStackState extends State<_SlideFadeStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
    value: 1,
  );
  late int _shown = widget.index;
  int? _pending;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (_pending != null && _c.value >= .5) {
        final next = _pending!;
        _pending = null;
        if (next != _shown) setState(() => _shown = next);
      }
    });
  }

  @override
  void didUpdateWidget(covariant _SlideFadeStack old) {
    super.didUpdateWidget(old);
    if (widget.index != old.index) {
      _pending = widget.index;
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() { _c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final t = _c.value;
        final out = (t / .5).clamp(0.0, 1.0);
        final inn = ((t - .5) / .5).clamp(0.0, 1.0);
        final dx = t < .5 ? -0.055 * out : 0.055 * (1 - inn);
        final opacity = t < .5 ? 1 - .9 * out : inn;
        return Transform.translate(
          offset: Offset(dx * width, 0),
          child: Opacity(
            opacity: opacity,
            child: IndexedStack(index: _shown, children: widget.children),
          ),
        );
      },
    );
  }
}
