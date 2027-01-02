import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants.dart';
import '../../core/refresh.dart';
import '../../main.dart' show kDiagKey;
import '../../core/theme.dart';
import '../../services/lx_source.dart';
import '../../services/player.dart';
import '../../services/update.dart';
import '../../state/app_state.dart';
import '../glass.dart';
import '../widgets/sheets.dart';
import '../widgets/lyric_stage.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> with AutomaticKeepAliveClientMixin {
  late final TextEditingController _sourceCtrl;
  double _hz = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _sourceCtrl = TextEditingController(text: context.read<AppState>().sourceUrl);
    RefreshRate.current().then((v) {
      if (mounted) setState(() => _hz = v);
    });
  }

  @override
  void dispose() {
    _sourceCtrl.dispose();
    super.dispose();
  }

  Widget _card(BuildContext context, String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: GlassSurface(
          radius: 20,
          blur: 14,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          force: isGlass(context),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(title, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.primary)),
            ),
            ...children,
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final app = context.watch<AppState>();
    final player = context.watch<PlayerController>();
    final cs = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.only(bottom: 100, top: 8),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
          child: Text('设置', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: cs.onSurface)),
        ),
        _card(context, '外观与动画', [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('默认'), icon: Icon(Icons.palette_outlined)),
                ButtonSegment(value: true, label: Text('液态玻璃'), icon: Icon(Icons.blur_on_rounded)),
              ],
              selected: {app.glass},
              onSelectionChanged: (s) => app.glass = s.first,
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text('液态玻璃：通透边缘、背景折射与柔和镜面高光；页面切换与列表入场使用克制的轻量过渡。',
                style: TextStyle(fontSize: 11.5, height: 1.5, color: cs.onSurface.withOpacity(.6))),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('跟随系统')),
                ButtonSegment(value: 1, label: Text('浅色')),
                ButtonSegment(value: 2, label: Text('深色')),
              ],
              selected: {app.themeMode},
              onSelectionChanged: (s) => app.themeMode = s.first,
            ),
          ),
        ]),
        _card(context, '个性化 · 歌词舞台', [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: SegmentedButton<String>(
              segments: lyricStyleNames.entries
                  .map((e) => ButtonSegment<String>(value: e.key, label: Text(e.value)))
                  .toList(),
              selected: {app.lyricStyle},
              onSelectionChanged: (v) => app.lyricStyle = v.first,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text('商鞅·上扬与流光为全屏沉浸式舞台：封面模糊打底、大字上扬/流光入场、逐字扫光推进，参考 Folia 的歌词动画思路。',
                style: TextStyle(fontSize: 11.5, height: 1.5, color: cs.onSurface.withOpacity(.6))),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(children: [
              const Text('歌词字号', style: TextStyle(fontSize: 12)),
              Expanded(child: Slider(value: app.lyricScale, min: .8, max: 1.4,
                  onChanged: (v) => app.lyricScale = v)),
              Text('${(app.lyricScale * 100).round()}%', style: const TextStyle(fontSize: 11)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(children: [
              const Text('光晕强度', style: TextStyle(fontSize: 12)),
              Expanded(child: Slider(value: app.glow, min: 0, max: 1,
                  onChanged: (v) => app.glow = v)),
              Text('${(app.glow * 100).round()}%', style: const TextStyle(fontSize: 11)),
            ]),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.speed_rounded),
            title: const Text('自适应最高刷新率'),
            subtitle: Text('当前 ${RefreshRate.label(_hz)} · 自动匹配设备支持的 90 / 120 / 144Hz',
                style: const TextStyle(fontSize: 11)),
            value: app.highRefresh,
            onChanged: (v) async {
              app.highRefresh = v;
              final hz = v ? await RefreshRate.applyHighest() : await RefreshRate.applyAuto();
              if (mounted) setState(() => _hz = hz);
            },
          ),
        ]),
        _card(context, '播放', [
          ListTile(
            leading: const Icon(Icons.high_quality_rounded),
            title: const Text('默认音质'),
            subtitle: Text(qualityLabel(app.quality)),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => showQualitySheet(context),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              const Icon(Icons.volume_up_rounded, size: 20),
              Expanded(
                child: Slider(
                  value: app.volume,
                  onChanged: (v) => player.setVolume(v),
                ),
              ),
              Text('${(app.volume * 100).round()}%', style: const TextStyle(fontSize: 11.5)),
            ]),
          ),
        ]),
        _card(context, '音源 · 星海音乐源', [
          Consumer<LxSource>(
            builder: (c, s, __) => ListTile(
              leading: Icon(s.ready ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                  color: s.ready ? Colors.green : cs.error),
              title: Text(s.status),
              subtitle: Text(s.error ?? '在线导入 latest.js，脚本在独立 JS 运行时中换取播放直链',
                  maxLines: 2, style: const TextStyle(fontSize: 11)),
              trailing: IconButton(icon: const Icon(Icons.refresh_rounded),
                  tooltip: '重载音源',
                  onPressed: () => s.initialize(app.sourceUrl, reload: true)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
            child: TextField(
              controller: _sourceCtrl,
              maxLines: 2,
              style: const TextStyle(fontSize: 11.5),
              decoration: const InputDecoration(
                labelText: '音源脚本地址',
                hintText: 'https://gh-proxy.org/.../latest.js',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(onPressed: () {
                _sourceCtrl.text = kDefaultSourceUrl;
                app.sourceUrl = kDefaultSourceUrl;
                context.read<LxSource>().initialize(kDefaultSourceUrl, reload: true);
              }, child: const Text('恢复默认')),
              FilledButton(onPressed: () {
                app.sourceUrl = _sourceCtrl.text;
                context.read<LxSource>().initialize(app.sourceUrl, reload: true);
              }, child: const Text('保存并重载')),
            ]),
          ),
        ]),
        _card(context, '检查更新', [
          Consumer<UpdateService>(
            builder: (c, u, __) {
              final info = u.info;
              final task = u.apkTask;
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ListTile(
                  leading: const Icon(Icons.system_update_rounded),
                  title: Text('当前版本 $kAppVersion +$kAppBuild'),
                  subtitle: Text(info == null
                      ? (u.checking ? '正在检查…' : (u.checkError ?? '通过 gh-proxy.com 获取最新版本'))
                      : (info.hasUpdate ? '发现新版本 ${info.version} · ${info.sizeText}' : '已是最新版本')),
                  trailing: u.checking
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: () => u.check()),
                  onTap: () => showUpdateSheet(c),
                ),
                if (info != null && info.hasUpdate)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (u.deltaTask != null && !u.deltaTask!.finished)
                        LinearProgressIndicator(value: u.deltaTask!.progress.toDouble()),
                      if (u.deltaStage == 'patching')
                        LinearProgressIndicator(value: u.deltaPatchProgress.toDouble()),
                      if (task != null && !task.finished)
                        LinearProgressIndicator(value: task.progress.toDouble()),
                      const SizedBox(height: 8),
                      Row(children: [
                        if (u.deltaForCurrent() != null)
                          FilledButton.icon(
                            icon: const Icon(Icons.bolt_rounded),
                            label: Text(u.deltaStage == 'ready'
                                ? '差量包已就绪'
                                : (u.deltaStage == 'downloading' || u.deltaStage == 'patching'
                                    ? '差量更新中…'
                                    : '差量更新 ${u.deltaForCurrent()!.sizeText}')),
                            onPressed: (u.deltaStage == 'downloading' || u.deltaStage == 'patching')
                                ? null : () => u.updateWithDelta(),
                          ),
                        const SizedBox(width: 8),
                        FilledButton.tonalIcon(
                          icon: const Icon(Icons.download_rounded),
                          label: Text(task?.status == DownloadStatus.done
                              ? '重新下载' : (task?.status == DownloadStatus.running ? '下载中…' : '完整包')),
                          onPressed: task?.status == DownloadStatus.running ? null : () => u.downloadApk(),
                        ),
                        const Spacer(),
                        if (u.deltaStage == 'ready')
                          TextButton(onPressed: () async {
                            final ok = await u.installPatchedApk();
                            if (c.mounted) {
                              ScaffoldMessenger.of(c).showSnackBar(SnackBar(
                                  content: Text(ok ? '已唤起安装程序' : '无法唤起安装'),
                                  behavior: SnackBarBehavior.floating));
                            }
                          }, child: const Text('安装')),
                        if (task?.status == DownloadStatus.done && u.deltaStage != 'ready')
                          TextButton(onPressed: () async {
                            final ok = await u.installApk();
                            if (c.mounted) {
                              ScaffoldMessenger.of(c).showSnackBar(SnackBar(
                                  content: Text(ok ? '已唤起安装程序' : '无法唤起安装'),
                                  behavior: SnackBarBehavior.floating));
                            }
                          }, child: const Text('安装')),
                      ]),
                      const SizedBox(height: 4),
                      Text(u.deltaError != null
                          ? '差分包不可用（${u.deltaError}），已自动回退完整安装包'
                          : (u.deltaForCurrent() != null
                              ? '差分包合成后校验签名一致再安装；完整包 ${info.sizeText}，差量包 ${u.deltaForCurrent()!.sizeText}'
                              : '安装包经 v4.gh-proxy.com 加速下载'),
                          style: TextStyle(fontSize: 10.5, color: cs.onSurface.withOpacity(.5))),
                    ]),
                  ),
              ]);
            },
          ),
        ]),
        _card(context, '关于', [
          const ListTile(
            leading: Icon(Icons.music_note_rounded),
            title: Text('MS 音乐'),
            subtitle: Text('Flutter · 洛雪自定义音源 · 网易云 / 酷狗搜索', style: TextStyle(fontSize: 11)),
          ),
          ListTile(
            leading: const Icon(Icons.code_rounded),
            title: Text(kRepo),
            subtitle: const Text('通知栏控制、音质选择、歌词、睡眠定时、下载与自动更新', style: TextStyle(fontSize: 11)),
          ),
          FutureBuilder<String?>(
            future: Future.value(context.read<AppState>().prefs.getString(kDiagKey)),
            builder: (_, snap) => ListTile(
              leading: const Icon(Icons.medical_information_outlined),
              title: const Text('启动诊断'),
              subtitle: Text(snap.data?.isEmpty ?? true
                  ? '暂无异常记录'
                  : snap.data!.split('\n').take(4).join('\n'),
                  style: const TextStyle(fontSize: 10.5)),
              onTap: () => showDialog<void>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('启动诊断'),
                  content: SingleChildScrollView(
                      child: Text(snap.data ?? '暂无异常记录', style: const TextStyle(fontSize: 11))),
                  actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('关闭'))],
                ),
              ),
            ),
          ),
        ]),
      ],
    );
  }
}
