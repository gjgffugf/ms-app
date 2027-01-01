import 'dart:ui' as ui show lerpDouble;
import 'package:flutter/material.dart';

/// 液态玻璃主题的全局开关与光学参数
class GlassTheme extends ThemeExtension<GlassTheme> {
  final bool enabled;
  final double blurSigma;
  final Color tint;

  const GlassTheme({
    required this.enabled,
    this.blurSigma = 20,
    this.tint = const Color(0x18FFFFFF),
  });

  @override
  GlassTheme copyWith({bool? enabled, double? blurSigma, Color? tint}) => GlassTheme(
        enabled: enabled ?? this.enabled,
        blurSigma: blurSigma ?? this.blurSigma,
        tint: tint ?? this.tint,
      );

  @override
  GlassTheme lerp(ThemeExtension<GlassTheme>? other, double t) {
    if (other is! GlassTheme) return this;
    return GlassTheme(
      enabled: t < .5 ? enabled : other.enabled,
      blurSigma: ui.lerpDouble(blurSigma, other.blurSigma, t) ?? blurSigma,
      tint: Color.lerp(tint, other.tint, t) ?? tint,
    );
  }
}

bool isGlass(BuildContext context) =>
    Theme.of(context).extension<GlassTheme>()?.enabled ?? false;

ThemeData buildAppTheme(Brightness brightness, bool glass) {
  final seed = glass ? const Color(0xFF6D8BE8) : const Color(0xFF6C5CE7);
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  final bg = brightness == Brightness.dark
      ? (glass ? const Color(0xFF080C18) : null)
      : (glass ? const Color(0xFFEEF2FC) : null);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: glass ? Colors.transparent : null,
      elevation: 0,
      height: 68,
      labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
    ),
    cardTheme: CardTheme(
      elevation: 0,
      color: glass ? Colors.transparent : scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
    ),
    listTileTheme: const ListTileThemeData(minVerticalPadding: 8),
    extensions: <ThemeExtension<dynamic>>[
      GlassTheme(
        enabled: glass,
        blurSigma: brightness == Brightness.dark ? 24 : 18,
        tint: brightness == Brightness.dark
            ? const Color(0x14FFFFFF)
            : const Color(0x26FFFFFF),
      ),
    ],
  );
}
