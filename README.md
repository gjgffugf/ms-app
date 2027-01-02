# MS 音乐

简洁流畅的 Flutter 音乐播放器。搜索侧只从**网易云 / 酷狗**取歌曲 ID 与元数据，播放直链统一交给**洛雪自定义音源（星海音源）**解析；双主题、通知栏控制、音质选择、歌词、歌单、下载与自动更新一应俱全。

## 功能

- **搜索**：网易云 `music.163.com/api/search/get/web`、酷狗 `mobilecdn.kugou.com/api/v3/search/song`，聚合 / 单平台切换、分页加载。
- **音源**：在线导入 `https://gh-proxy.org/raw.githubusercontent.com/pdone/lx-music-source/main/xinghai/latest.js`，不可达时自动回退直连，再回退到内置的同版本 `assets/xinghai_latest.js`。
  脚本在隐藏 WebView 的 `globalThis.lx` 兼容层里执行（LX 移动端自定义源协议：`inited` / `request` 事件、`lx.request` 出网桥），按 `source + quality + musicInfo` 调用 `musicUrl` 换取直链。
- **播放**：`just_audio` + `audio_service`，通知栏 / 锁屏 / 耳机与蓝牙媒体按键、进度拖拽、上一首下一首、循环与随机、音量、睡眠定时、歌词滚动。
- **音质**：128k / 192k / 320k / FLAC / Hi-Res / 全景声 / 母带等档位，按音源声明动态展示，切换后从当前进度续播，无资源时音源自动降档。
- **曲库**：我喜欢、最近播放、自建歌单、下载管理（进度 / 取消 / 重试 / 打开）；下载前可**选择音质**。
- **封面**：网易云 / 酷狗按平台反查补全并持久化缓存，CDN 防盗链头、协议与备用域名多候选重试；补全结果回写队列与曲库。
- **个性化**：歌词样式三选（经典滚动 / **商鞅·上扬** / 流光），后两者为全屏沉浸式歌词舞台（封面模糊打底、大字上扬入场、逐字扫光），参考 `chthollyphile/folia-major`；可调歌词字号与光晕强度；自适应设备最高刷新率（90/120/144Hz）。
- **启动与切换**：每次进入应用检查通知权限，未授权即发起申请；底栏切换为滑入淡出过渡；播放页与迷你控制条进度直接订阅播放时间流，折叠状态下也实时刷新。
- **主题**：默认 Material 3 与**液态玻璃**两套。液态玻璃用 `BackdropFilter` 真实背景模糊 + 自绘通透边缘、方向性边缘光、镜面高光与 RGB 色散近似（思路参考 `liquid_glass_widgets` / `liquid_glass_renderer` 等开源实现），避免运行时着色器编译失败，Android 上稳定流畅。
- **动画克制**：页面淡入缩放、共享轴位移、底部弹性弹层、列表轻淡入、按压回弹，均为 180–420ms 轻量隐式动画，不叠加多层转场。
- **检查更新**：`gh-proxy.com` 代理读取 `releases/latest/download/version.json`（失败回退 GitHub Releases API），对比构建号。
- **下载模块**：安装包经 `v4.gh-proxy.com` 代理流式下载带进度，失败直连兜底；下载完成通过原生 `FileProvider` 唤起安装。音乐下载复用同一任务管理器。

## 构建与发布

GitHub Actions（`.github/workflows/build-release.yml`）在 push 到 `main` 时：

1. `flutter create` 生成 Android 壳，`tools/patch_android.py` 覆盖 Manifest、注入签名配置与原生安装桥；
2. 从 Actions Secret `KEYSTORE_BASE64` 还原**本地生成的 100 年签名密钥**（alias `msapp`）；
3. `flutter build apk --release` 并注入 `APP_VERSION` / `APP_BUILD`；
4. `tools/gen_version.py` 生成 `version.json`，随后自动发布 Release，附带 `app-release.apk` 与 `version.json`。

签名材料（`*.jks`、`key.properties`、base64）按 `.gitignore` 规则永不入库。

## 本地开发

```bash
flutter create --platforms=android --org com.msapp.music --project-name ms_app .
python3 tools/patch_android.py
flutter pub get
flutter run
```

> 本项目仅用于学习交流，请支持正版音乐；音源脚本来自第三方开源项目，其可用性由上游决定。

## 差量更新

CI 在每次发布时用 `bsdiff` 以上一版 `app-release.apk` 为底包生成 `patch-<fromBuild>-<toBuild>.bsdiff`，
连同 `baseSha256` / `targetSha256` 写入 `version.json` 的 `patches`。应用内「设置 → 检查更新」：

1. 找到 `from == 当前构建号 && to == 目标构建号` 的补丁（无匹配则直接下完整包）；
2. 经 `v4.gh-proxy.com` 下载补丁（失败直连兜底）；
3. 原生侧返回 `applicationInfo.sourceDir`，校验底包 SHA256；
4. 纯 Dart 实现 BSDIFF40 `bspatch`（`archive` 解 bzip2 三段），以底包合成新 APK；
5. 校验目标 SHA256 后唤起安装；任一环节失败自动回退完整安装包。

合成出的 APK 与 CI 签名产物逐字节一致，因此沿用 100 年密钥可覆盖安装。
