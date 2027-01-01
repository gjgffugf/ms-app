import 'package:flutter/material.dart';

const kPageDuration = Duration(milliseconds: 360);
const kSheetDuration = Duration(milliseconds: 420);
const kFastDuration = Duration(milliseconds: 180);
const kSpringish = Curves.easeOutCubic;

/// 淡入 + 轻微缩放：用于页面进入、弹层
class FadeScaleRoute<T> extends PageRouteBuilder<T> {
  FadeScaleRoute({required Widget page, Duration duration = kPageDuration})
      : super(
          pageBuilder: (_, __, ___) => page,
          transitionDuration: duration,
          reverseTransitionDuration: Duration(milliseconds: (duration.inMilliseconds * .72).round()),
          transitionsBuilder: (context, animation, secondary, child) {
            final c = CurvedAnimation(parent: animation, curve: kSpringish, reverseCurve: Curves.easeInCubic);
            return FadeTransition(
              opacity: c,
              child: ScaleTransition(
                scale: Tween<double>(begin: .965, end: 1).animate(c),
                child: child,
              ),
            );
          },
        );
}

/// 共享轴位移：用于搜索 -> 详情、列表 -> 播放页
class SharedAxisRoute<T> extends PageRouteBuilder<T> {
  SharedAxisRoute({required Widget page, Axis axis = Axis.horizontal})
      : super(
          pageBuilder: (_, __, ___) => page,
          transitionDuration: kPageDuration,
          reverseTransitionDuration: const Duration(milliseconds: 260),
          transitionsBuilder: (context, animation, secondary, child) {
            final enter = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
            final exit = CurvedAnimation(parent: secondary, curve: Curves.easeInCubic);
            final offset = axis == Axis.horizontal ? const Offset(.12, 0) : const Offset(0, .08);
            return SlideTransition(
              position: Tween<Offset>(begin: offset, end: Offset.zero).animate(enter),
              child: FadeTransition(
                opacity: enter,
                child: SlideTransition(
                  position: Tween<Offset>(begin: Offset.zero, end: -offset * .45).animate(exit),
                  child: FadeTransition(opacity: Tween<double>(begin: 1, end: .72).animate(exit), child: child),
                ),
              ),
            );
          },
        );
}

/// 底部弹性上升：用于音质/队列等 bottom sheet 的替代路由
class RiseRoute<T> extends PageRouteBuilder<T> {
  RiseRoute({required Widget page})
      : super(
          pageBuilder: (_, __, ___) => page,
          transitionDuration: kSheetDuration,
          reverseTransitionDuration: const Duration(milliseconds: 280),
          opaque: false,
          barrierColor: Colors.black38,
          barrierDismissible: true,
          transitionsBuilder: (context, animation, secondary, child) {
            final c = CurvedAnimation(parent: animation, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
            return FadeTransition(
              opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
              child: SlideTransition(
                position: Tween<Offset>(begin: const Offset(0, .3), end: Offset.zero).animate(c),
                child: ScaleTransition(scale: Tween<double>(begin: .96, end: 1).animate(c), child: child),
              ),
            );
          },
        );
}

/// 按压回弹：列表项、按钮通用
class TapScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  const TapScale({super.key, required this.child, this.onTap, this.pressedScale = .965});

  @override
  State<TapScale> createState() => _TapScaleState();
}

class _TapScaleState extends State<TapScale> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: kFastDuration, value: 1);
  @override
  void dispose() { _c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _c.animateTo(widget.pressedScale, curve: Curves.easeOut),
        onTapUp: (_) => _c.animateTo(1, curve: Curves.easeOutBack),
        onTapCancel: () => _c.animateTo(1, curve: Curves.easeOutBack),
        onTap: widget.onTap,
        child: ScaleTransition(
          scale: _c,
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, child) => Opacity(opacity: .78 + .22 * _c.value, child: child),
            child: widget.child,
          ),
        ),
      );
}
