import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;

/// 洛雪自定义音源的 JS 运行时宿主。
/// 在隐藏 WebView 中执行 latest.js，并注入符合 globalThis.lx 规范的桥，
/// 使脚本的 request / on / send / utils 全部可用。
class LxHost {
  HeadlessInAppWebView? _headless;
  InAppWebViewController? _controller;
  final Map<String, Completer<dynamic>> _waiting = {};
  int _seq = 0;
  bool _ready = false;

  void Function(String event, Map<String, dynamic> data)? onEvent;
  void Function(String message)? onLog;

  bool get ready => _ready;

  Future<void> start() async {
    if (_ready) return;
    final hostJs = await rootBundle.loadString('assets/lx_host.js');
    final ready = Completer<void>();

    _headless = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: WebUri('about:blank')),
      onWebViewCreated: (c) {
        _controller = c;
        _register(c);
      },
      onConsoleMessage: (c, m) => onLog?.call(m.message),
      onLoadStop: (c, u) async {
        try {
          await c.evaluateJavascript(source: hostJs);
          _ready = true;
          if (!ready.isCompleted) ready.complete();
        } catch (e) {
          if (!ready.isCompleted) ready.completeError(e);
        }
      },
    );

    await _headless!.run();
    await ready.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () => throw TimeoutException('音源运行时启动超时'),
    );
  }

  /// 重新加载音源前重置 JS 全局上下文（音源脚本使用 const 顶层声明）
  Future<void> reset() async {
    if (_controller == null) return start();
    _ready = false;
    for (final c in _waiting.values) {
      if (!c.isCompleted) c.completeError(const StateError('音源已重载'));
    }
    _waiting.clear();
    await _controller!.loadUrl(urlRequest: URLRequest(url: WebUri('about:blank')));
    for (var i = 0; i < 60 && !_ready; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!_ready) throw TimeoutException('音源运行时重载超时');
  }

  void _register(InAppWebViewController c) {
    c.addJavaScriptHandler(
      handlerName: 'LX_HTTP',
      callback: (List<dynamic> args) async => _http(args),
    );
    c.addJavaScriptHandler(
      handlerName: 'LX_RESULT',
      callback: (List<dynamic> args) {
        if (args.length < 2) return null;
        final id = args[0].toString();
        final c0 = _waiting.remove(id);
        if (c0 == null || c0.isCompleted) return null;
        try {
          final d = Map<String, dynamic>.from(jsonDecode(args[1].toString()) as Map);
          if (d['ok'] == true) {
            c0.complete(d['value']);
          } else {
            c0.completeError(Exception(d['error']?.toString() ?? '音源返回错误'));
          }
        } catch (e) {
          c0.completeError(Exception('音源结果解析失败: $e'));
        }
        return null;
      },
    );
    c.addJavaScriptHandler(
      handlerName: 'LX_EVENT',
      callback: (List<dynamic> args) {
        if (args.isEmpty) return null;
        Map<String, dynamic> data = {};
        if (args.length > 1 && args[1] != null) {
          try {
            data = Map<String, dynamic>.from(jsonDecode(args[1].toString()) as Map);
          } catch (_) {}
        }
        onEvent?.call(args[0].toString(), data);
        return null;
      },
    );
  }

  /// 音源脚本唯一的出网通道：request(url, options, callback)
  Future<String> _http(List<dynamic> args) async {
    if (args.isEmpty) return jsonEncode({'error': '缺少 URL'});
    final url = args[0].toString();
    Map<String, dynamic> opts = {};
    if (args.length > 1 && args[1] != null) {
      try {
        opts = Map<String, dynamic>.from(jsonDecode(args[1].toString()) as Map);
      } catch (_) {}
    }
    final headers = <String, String>{'User-Agent': 'lx-music'};
    final h = opts['headers'];
    if (h is Map) h.forEach((k, v) => headers[k.toString()] = v.toString());
    final ms = opts['timeout'] is num ? (opts['timeout'] as num).toInt() : 12000;
    final timeout = Duration(milliseconds: ms.clamp(1500, 30000));
    final method = (opts['method'] ?? 'GET').toString().toUpperCase();

    try {
      final uri = Uri.parse(url);
      final http.Response res;
      if (method == 'POST') {
        res = await http
            .post(uri, headers: headers, body: opts['body']?.toString() ?? '')
            .timeout(timeout);
      } else {
        res = await http.get(uri, headers: headers).timeout(timeout);
      }
      final body = utf8.decode(res.bodyBytes, allowMalformed: true);
      return jsonEncode({
        'body': body,
        'statusCode': res.statusCode,
        'headers': res.headers,
      });
    } catch (e) {
      return jsonEncode({'error': e.toString()});
    }
  }

  Future<void> loadScript(String js) async {
    await start();
    await _controller!.evaluateJavascript(source: js);
  }

  /// 触发音源的 on(EVENT_NAMES.request) 处理器
  Future<dynamic> invoke(String event, Map<String, dynamic> data) async {
    if (!_ready) throw StateError('音源运行时未就绪');
    final id = 'q${++_seq}';
    final c = Completer<dynamic>();
    _waiting[id] = c;
    final payload = jsonEncode({'id': id, 'event': event, 'data': data});
    try {
      await _controller!.evaluateJavascript(
        source: 'globalThis.__lxInvoke(${jsonEncode(payload)});',
      );
    } catch (e) {
      _waiting.remove(id);
      throw Exception('调用音源失败: $e');
    }
    return c.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        _waiting.remove(id);
        throw TimeoutException('音源响应超时');
      },
    );
  }

  void dispose() {
    try { _headless?.dispose(); } catch (_) {}
    _headless = null;
    _controller = null;
    _ready = false;
  }
}
