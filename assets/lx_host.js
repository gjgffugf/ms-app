/* MS App — 洛雪自定义音源脚本宿主（globalThis.lx 兼容层）
 * 音源脚本运行在 WebView 沙箱中，所有网络能力由 Dart 侧桥接。
 */
(function () {
  var bridge = (typeof window !== 'undefined' && window.flutter_inappwebview)
    ? window.flutter_inappwebview : null;
  var handlers = {};
  var EVENT_NAMES = {
    inited: 'inited',
    request: 'request',
    updateAlert: 'updateAlert'
  };

  function encode(str) {
    try { return btoa(unescape(encodeURIComponent(str == null ? '' : String(str)))); }
    catch (e) { return ''; }
  }

  globalThis.lx = {
    EVENT_NAMES: EVENT_NAMES,
    env: { platform: 'android' },
    version: '2.12.0',
    currentScriptInfo: {
      name: '星海音乐源', description: '', version: '', author: '',
      homepage: '', rawScript: ''
    },
    utils: {
      buffer: {
        from: function (s) { return String(s == null ? '' : s); },
        bufToString: function (b, enc) {
          var s = String(b == null ? '' : b);
          return enc === 'base64' ? encode(s) : s;
        }
      },
      crypto: {
        md5: function (s) { return String(s); },
        randomBytes: function (n) { var a = []; for (var i = 0; i < n; i++) a.push(Math.floor(Math.random() * 256)); return a; }
      }
    },
    on: function (name, cb) {
      if (!handlers[name]) handlers[name] = [];
      handlers[name].push(cb);
    },
    send: function (name, data) {
      if (name === EVENT_NAMES.inited || name === EVENT_NAMES.updateAlert) {
        if (bridge) bridge.callHandler('LX_EVENT', name, JSON.stringify(data == null ? {} : data));
      }
    },
    request: function (url, options, callback) {
      if (!bridge) { callback(new Error('JS 桥不可用'), null); return; }
      bridge.callHandler('LX_HTTP', String(url), JSON.stringify(options || {}))
        .then(function (raw) {
          var d;
          try { d = JSON.parse(raw); } catch (e) { d = { error: '桥接返回格式错误' }; }
          if (d.error) { callback(new Error(String(d.error)), null); return; }
          callback(null, {
            body: d.body,
            statusCode: d.statusCode,
            headers: d.headers || {}
          });
        })
        .catch(function (e) { callback(new Error(String(e)), null); });
    }
  };

  // Dart 侧通过 __lxInvoke 触发 request 事件，结果用 requestId 回传
  globalThis.__lxInvoke = function (payloadJson) {
    var p = JSON.parse(payloadJson);
    var list = handlers[p.event] || [];
    var jobs = list.map(function (h) {
      try { return Promise.resolve(h(p.data)); }
      catch (e) { return Promise.reject(e); }
    });
    return Promise.all(jobs).then(function (r) {
      if (bridge) bridge.callHandler('LX_RESULT', p.id,
        JSON.stringify({ ok: true, value: r.length <= 1 ? r[0] : r }));
    }).catch(function (e) {
      if (bridge) bridge.callHandler('LX_RESULT', p.id,
        JSON.stringify({ ok: false, error: String((e && e.message) || e) }));
    });
  };

  globalThis.__lxReady = true;
})();
