import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as crypto;

/// 差量更新异常
class DeltaPatchException implements Exception {
  final String message;
  DeltaPatchException(this.message);
  @override
  String toString() => message;
}

/// 标准 BSDIFF40 的 bspatch 实现（纯 Dart）：
/// 头部 "BSDIFF40" + 三段 bzip2 压缩的控制/差异/附加数据，
/// 以本机已安装的 base.apk 为底包合成新 APK，签名与底包一致（同一密钥）。
class DeltaPatcher {
  static const _magic = 'BSDIFF40';

  static int _offt(Uint8List b, int at) {
    var y = 0;
    for (var i = 0; i < 7; i++) {
      y += b[at + i] << (8 * i);
    }
    if ((b[at + 7] & 0x80) != 0) y = -y;
    return y;
  }

  static Uint8List _bunzip(Uint8List data, String name) {
    try {
      final out = BZip2Decoder().decodeBytes(data);
      if (out == null) throw DeltaPatchException('$name 解压为空');
      return Uint8List.fromList(out);
    } catch (e) {
      throw DeltaPatchException('$name 解压失败：$e');
    }
  }

  /// 合成差分包。返回 [目标 sha256, 目标字节数]。
  static Future<List<dynamic>> apply(
    String basePath,
    String patchPath,
    String outPath, {
    void Function(double progress)? onProgress,
  }) async {
    final baseFile = File(basePath);
    final patchFile = File(patchPath);
    if (!await baseFile.exists()) throw DeltaPatchException('找不到已安装 APK');
    if (!await patchFile.exists()) throw DeltaPatchException('找不到差分包');

    final base = await baseFile.readAsBytes();
    final patch = await patchFile.readAsBytes();
    if (patch.length < 32 || ascii.decode(patch.sublist(0, 8)) != _magic) {
      throw DeltaPatchException('差分包格式不正确');
    }

    final ctrlLen = _offt(patch, 8);
    final diffLen = _offt(patch, 16);
    final newSize = _offt(patch, 24);
    if (ctrlLen < 0 || diffLen < 0 || newSize <= 0 || 32 + ctrlLen + diffLen > patch.length) {
      throw DeltaPatchException('差分包头部损坏');
    }

    final ctrl = _bunzip(Uint8List.sublistView(patch, 32, 32 + ctrlLen), '控制块');
    final diff = _bunzip(
        Uint8List.sublistView(patch, 32 + ctrlLen, 32 + ctrlLen + diffLen), '差异块');
    final extra = _bunzip(Uint8List.sublistView(patch, 32 + ctrlLen + diffLen), '附加块');

    final out = Uint8List(newSize);
    var oldpos = 0, newpos = 0, cp = 0, dp = 0, ep = 0, lastReport = 0;
    while (newpos < newSize) {
      if (cp + 24 > ctrl.length) throw DeltaPatchException('控制块提前结束');
      final x = _offt(ctrl, cp);
      final y = _offt(ctrl, cp + 8);
      final z = _offt(ctrl, cp + 16);
      cp += 24;
      if (x < 0 || y < 0 || newpos + x > newSize || dp + x > diff.length) {
        throw DeltaPatchException('差异块越界');
      }
      for (var i = 0; i < x; i++) {
        final b = oldpos + i < base.length ? base[oldpos + i] : 0;
        out[newpos + i] = (b + diff[dp + i]) & 0xff;
      }
      dp += x;
      newpos += x;
      oldpos += x;
      if (newpos + y > newSize || ep + y > extra.length) {
        throw DeltaPatchException('附加块越界');
      }
      for (var i = 0; i < y; i++) {
        out[newpos + i] = extra[ep + i];
      }
      ep += y;
      newpos += y;
      oldpos += z;
      if (newpos - lastReport >= (1 << 20)) {
        lastReport = newpos;
        onProgress?.call((newpos / newSize).clamp(0.0, 1.0));
      }
    }
    onProgress?.call(1);

    final sink = File(outPath).openWrite();
    // 分块写入，避免一次性占用双倍内存
    const chunk = 1 << 20;
    for (var i = 0; i < out.length; i += chunk) {
      final end = (i + chunk < out.length) ? i + chunk : out.length;
      sink.add(Uint8List.sublistView(out, i, end));
    }
    await sink.flush();
    await sink.close();
    final sha = await sha256File(outPath);
    return [sha, out.length];
  }
}

Future<String> sha256File(String path) async {
  final f = File(path);
  final digest = await crypto.sha256.bind(f.openRead()).first;
  return digest.toString();
}
