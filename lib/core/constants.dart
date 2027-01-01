/// 版本号由 CI 构建时通过 --dart-define 注入，保证与发布清单一致。
const String kAppVersion = String.fromEnvironment('APP_VERSION', defaultValue: '0.1.0');
const int kAppBuild = int.fromEnvironment('APP_BUILD', defaultValue: 1);

const String kRepo = 'gjgffugf/ms-app';

/// 检查更新固定走 gh-proxy.com 加速
const String kCheckProxy = 'https://gh-proxy.com/https://';
/// 安装包下载固定走 v4.gh-proxy.com 加速
const String kDownloadProxy = 'https://v4.gh-proxy.com/https://';

const String kVersionJsonUrl =
    '${kCheckProxy}github.com/$kRepo/releases/latest/download/version.json';
const String kLatestApiUrl =
    '${kCheckProxy}api.github.com/repos/$kRepo/releases/latest';
/// 代理链路整体不可达时的最终直连兜底，保证检查更新始终可用
const String kDirectVersionJsonUrl =
    'https://github.com/$kRepo/releases/latest/download/version.json';
const String kDirectLatestApiUrl =
    'https://api.github.com/repos/$kRepo/releases/latest';

String releaseApkDirectUrl(String tag, String apk) =>
    'https://github.com/$kRepo/releases/download/$tag/$apk';
String releaseApkProxyUrl(String tag, String apk) =>
    '$kDownloadProxy${releaseApkDirectUrl(tag, apk)}';
