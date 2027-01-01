import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../core/theme.dart';

/// 轻量液态玻璃表面：
/// 真实背景模糊(BackdropFilter) + 通透边缘 + 镜面高光 + 边缘色散/折射近似。
/// 光学思路参考开源项目 liquid_glass_widgets / kyant_glass / cupertino_liquid_glass，
/// 这里用纯 Flutter 自绘实现，避免运行时着色器编译失败、保证 Android 上稳定 60/120fps。
class GlassSurface extends StatelessWidget {
  final Widget child;
  final double radius;
  final double blur;
  final EdgeInsets padding;
  final Color? tint;
  final bool force;

  const GlassSurface({
    super.key,
    required this.child,
    this.radius = 22,
    this.blur = 20,
    this.padding = const EdgeInsets.all(16),
    this.tint,
    this.force = false,
  });

  @override
  Widget build(BuildContext context) {
    final g = Theme.of(context).extension<GlassTheme>();
    final on = force || (g?.enabled ?? false);
    final borderRadius = BorderRadius.circular(radius);
    final content = Padding(padding: padding, child: child);

    if (!on) {
      return Card(
        elevation: 0,
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: borderRadius),
        clipBehavior: Clip.antiAlias,
        child: content,
      );
    }

    final brightness = Theme.of(context).brightness;
    final effectiveBlur = blur > 0 ? blur : (g?.blurSigma ?? 20);
    final base = tint ?? g?.tint ?? const Color(0x18FFFFFF);

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: effectiveBlur, sigmaY: effectiveBlur),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [base, base.withOpacity(base.opacity * .32)],
              ),
            ),
            child: CustomPaint(
              foregroundPainter: _GlassEdgePainter(radius: radius, brightness: brightness),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassEdgePainter extends CustomPainter {
  final double radius;
  final Brightness brightness;
  const _GlassEdgePainter({required this.radius, required this.brightness});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final dark = brightness == Brightness.dark;
    final hi = dark ? .58 : .82;

    // 1. 方向性边缘光：左上强、右下弱，模拟厚度折射
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withOpacity(hi),
          Colors.white.withOpacity(.06),
          Colors.white.withOpacity(hi * .55),
        ],
        stops: const [0, .52, 1],
      ).createShader(rect);
    canvas.drawRRect(rrect.deflate(1.1), rim);

    // 2. 顶部镜面高光带（specular sheen）
    final sheenH = math.min(size.height * .42, 26.0);
    final sheenRect = RRect.fromLTRBR(
        radius * .45, 2, size.width - radius * .45, sheenH, Radius.circular(radius * .6));
    canvas.drawRRect(
      sheenRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withOpacity(dark ? .16 : .3), Colors.white.withOpacity(0)],
        ).createShader(sheenRect.outerRect),
    );

    // 3. 边缘色散：青/品红细线，模拟背景折射的 RGB 偏移
    final dispersion = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..shader = const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [Color(0x3377E8FF), Color(0x00000000), Color(0x33FF8AD8)],
      ).createShader(rect);
    canvas.drawRRect(rrect.deflate(2.6), dispersion);

    // 4. 内侧暗边，给玻璃"厚度"
    canvas.drawRRect(
      rrect.deflate(3.4),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = Colors.black.withOpacity(dark ? .16 : .055),
    );
  }

  @override
  bool shouldRepaint(covariant _GlassEdgePainter old) =>
      old.radius != radius || old.brightness != brightness;
}

class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final Color? color;
  final String? tooltip;

  const GlassIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.size = 22,
    this.color,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final btn = IconButton(
      onPressed: onPressed,
      icon: Icon(icon, size: size, color: color),
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
    );
    if (!isGlass(context)) return btn;
    return GlassSurface(
      radius: 999,
      blur: 10,
      padding: EdgeInsets.zero,
      child: SizedBox(width: 46, height: 46, child: btn),
    );
  }
}

/// 液态玻璃主题下的动态背景：随主题切换做柔和色彩流动
class AmbientBackground extends StatelessWidget {
  final Widget child;
  const AmbientBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!isGlass(context)) return child;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: dark
                    ? const [Color(0xFF101A35), Color(0xFF0A0C18), Color(0xFF1B1230)]
                    : const [Color(0xFFDCE7FF), Color(0xFFF3EEFF), Color(0xFFE4F5FF)],
              ),
            ),
          ),
        ),
        Positioned(
          top: -120, left: -80,
          child: _blob(const Color(0x556D8BE8), 320),
        ),
        Positioned(
          bottom: -140, right: -100,
          child: _blob(const Color(0x44F48FCB), 360),
        ),
        child,
      ],
    );
  }

  Widget _blob(Color color, double size) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, color.withOpacity(0)]),
        ),
      );
}
