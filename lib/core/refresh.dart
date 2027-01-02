import 'package:flutter/services.dart';

/// 自适应设备最高刷新率（60 / 90 / 120 / 144Hz），由原生侧在同分辨率下选最高档。
class RefreshRate {
  static const _ch = MethodChannel('ms_app/native');

  static Future<double> current() async {
    try {
      return await _ch.invokeMethod<double>('getRefreshRate') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<double> applyHighest() async {
    try {
      return await _ch.invokeMethod<double>('setHighRefreshRate') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<double> applyAuto() async {
    try {
      return await _ch.invokeMethod<double>('setAutoRefreshRate') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static String label(double hz) => hz <= 0 ? '未知' : '${hz.round()} Hz';
}
