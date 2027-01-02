import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../services/lx_source.dart';
import '../../services/player.dart';
import '../../services/update.dart';
import '../../state/app_state.dart';
import '../glass.dart';

void _toast(BuildContext context, String msg) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
}

Future<T?> _sheet<T>(BuildContext context, Widget child) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .72),
            child: GlassSurface(
              radius: 24,
              blur: 24,
              padding: const EdgeInsets.symmetric(vertical: 10),
              force: isGlass(context),
              child: child,
            ),
          ),
        ),
      ),
    );

Widget _title(BuildContext context, String text) => Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
      child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
    );

Future<void> showTrackSheet(BuildContext context, Track t) async {
  final app = context.read<AppState>();
  final player = context.read<PlayerController>();
  final cs = Theme.of(context).colorScheme;

  await _sheet<void>(
    context,
    Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _title(context, t.name),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
          child: Text('${t.singer.isEmpty ? '未知歌手' : t.singer} · ${platformLabel(t.source)}',
              style: TextStyle(fontSize: 12, color: cs.onSurface.withOpacity(.6))),
        ),
        const Divider(height: 12),
        Flexible(
          child: ListView(shrinkWrap: true, children: [
            ListTile(leading: const Icon(Icons.play_arrow_rounded), title: const Text('立即播放'),
                onTap: () { Navigator.pop(context); player.playTrack(t); }),
            ListTile(leading: const Icon(Icons.queue_music_rounded), title: const Text('下一首播放'),
                onTap: () { Navigator.pop(context); player.enqueue(t, next: true); _toast(context, '已加入下一首'); }),
            ListTile(
              leading: Icon(app.isLiked(t) ? Icons.favorite_rounded : Icons.favorite_border_rounded),
              title: Text(app.isLiked(t) ? '取消收藏' : '收藏到我喜欢'),
              onTap: () { app.toggleLike(t); Navigator.pop(context); },
            ),
            if (app.playlists.isNotEmpty)
              ListTile(leading: const Icon(Icons.playlist_add_rounded), title: const Text('加入歌单'),
                onTap: () { Navigator.pop(context); showAddToPlaylistSheet(context, t); }),
            ListTile(leading: const Icon(Icons.download_rounded), title: const Text('下载到本地'),
              subtitle: const Text('可选择音质', style: TextStyle(fontSize: 11)),
              onTap: () {
                Navigator.pop(context);
                showDownloadQualitySheet(context, t);
              }),
          ]),
        ),
      ],
    ),
  );
}

/// 下载前选音质：每个档位单独向音源取链，文件名带档位标识
Future<void> showDownloadQualitySheet(BuildContext context, Track t) async {
  final player = context.read<PlayerController>();
  final source = context.read<LxSource>();
  final updater = context.read<UpdateService>();
  final list = availableQualityList(source, track: t);
  final preferred = player.effectiveQuality(t.source);

  await _sheet<void>(
    context,
    Column(mainAxisSize: MainAxisSize.min, children: [
      _title(context, '下载音质 · ${t.name}'),
      Flexible(
        child: ListView(shrinkWrap: true, children: [
          ...list.map((q) => ListTile(
            leading: Icon(q == preferred ? Icons.check_circle_rounded : Icons.high_quality_rounded,
                color: q == preferred ? Theme.of(context).colorScheme.primary : null),
            title: Text(qualityLabel(q)),
            subtitle: Text(q == preferred ? '当前播放音质' : '按该档位请求音源，无资源时自动降档',
                style: const TextStyle(fontSize: 11)),
            onTap: () async {
              Navigator.pop(context);
              _toast(context, '正在获取 ${qualityLabel(q)} 下载链接…');
              try {
                final url = await source.musicUrl(t, q);
                await updater.downloadTrack(t, url, quality: q);
                _toast(context, '已加入下载：${t.name} · ${qualityLabel(q)}');
              } catch (e) {
                _toast(context, '下载失败：$e');
              }
            },
          )),
        ]),
      ),
    ]),
  );
}

Future<void> showAddToPlaylistSheet(BuildContext context, Track t) async {
  final app = context.read<AppState>();
  await _sheet<void>(
    context,
    Column(mainAxisSize: MainAxisSize.min, children: [
      _title(context, '加入歌单'),
      Flexible(
        child: ListView(shrinkWrap: true,
          children: app.playlists.keys.map((name) => ListTile(
            leading: const Icon(Icons.playlist_play_rounded),
            title: Text(name),
            onTap: () { app.addToPlaylist(name, t); Navigator.pop(context); _toast(context, '已加入 $name'); },
          )).toList()),
      ),
    ]),
  );
}

List<String> availableQualityList(LxSource source, {Track? track}) {
  final set = <String>{};
  for (final p in (track == null ? ['wy', 'kg'] : [track.source])) {
    if (source.ready) {
      set.addAll(source.availableQualities(p));
    } else {
      set.addAll(kQualities);
    }
  }
  final list = kQualities.where((q) => set.contains(q)).toList();
  for (final q in set) {
    if (!list.contains(q)) list.add(q);
  }
  return list;
}

Future<void> showQualitySheet(BuildContext context, {Track? track}) async {
  final app = context.read<AppState>();
  final player = context.read<PlayerController>();
  final source = context.read<LxSource>();
  final list = availableQualityList(source, track: track);
  await _sheet<void>(
    context,
    Column(mainAxisSize: MainAxisSize.min, children: [
      _title(context, '音质选择'),
      Flexible(
        child: ListView(shrinkWrap: true, children: list.map((q) => ListTile(
          leading: Icon(app.quality == q ? Icons.check_circle_rounded : Icons.graphic_eq_rounded,
              color: app.quality == q ? Theme.of(context).colorScheme.primary : null),
          title: Text(qualityLabel(q)),
          subtitle: Text(app.quality == q ? '当前选择 · 切换后从当前进度续播' : '请求档位由音源决定，无资源时自动降档'),
          onTap: () { Navigator.pop(context); player.setQuality(q); },
        )).toList()),
      ),
    ]),
  );
}

Future<void> showQueueSheet(BuildContext context) async {
  await _sheet<void>(
    context,
    Consumer<PlayerController>(
      builder: (_, p, __) => Column(mainAxisSize: MainAxisSize.min, children: [
        _title(context, '播放队列 · ${p.queue.length} 首'),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: p.queue.length,
            itemBuilder: (c, i) {
              final t = p.queue[i];
              return ListTile(
                dense: true,
                leading: Icon(i == p.index ? Icons.graphic_eq_rounded : Icons.music_note_rounded,
                    color: i == p.index ? Theme.of(c).colorScheme.primary : null),
                title: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(t.singer, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => p.removeAt(i)),
                onTap: () { Navigator.pop(c); p.playTrack(t, queue: p.queue); },
              );
            },
          ),
        ),
      ]),
    ),
  );
}

Future<void> showSleepSheet(BuildContext context) async {
  final p = context.read<PlayerController>();
  await _sheet<void>(
    context,
    Column(mainAxisSize: MainAxisSize.min, children: [
      _title(context, '睡眠定时'),
      Flexible(
        child: ListView(shrinkWrap: true, children: [
          ...[5, 10, 15, 30, 60].map((m) => ListTile(
            leading: const Icon(Icons.bedtime_outlined),
            title: Text('$m 分钟后暂停'),
            onTap: () { p.setSleepTimer(Duration(minutes: m)); Navigator.pop(context); },
          )),
          ListTile(leading: const Icon(Icons.cancel_outlined), title: const Text('取消定时'),
              onTap: () { p.setSleepTimer(null); Navigator.pop(context); }),
        ]),
      ),
    ]),
  );
}

Future<void> showUpdateSheet(BuildContext context) async {
  await _sheet<void>(
    context,
    Consumer<UpdateService>(
      builder: (c, u, __) {
        final info = u.info;
        final task = u.apkTask;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          _title(c, info == null ? '检查更新' : (info.hasUpdate ? '发现新版本 ${info.version}' : '已是最新版本')),
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              if (u.checking) const ListTile(leading: CircularProgressIndicator(), title: Text('正在检查…')),
              if (u.checkError != null) ListTile(leading: const Icon(Icons.error_outline_rounded), title: Text(u.checkError!)),
              if (info != null) ...[
                ListTile(
                  leading: const Icon(Icons.new_releases_outlined),
                  title: Text('当前 ${'$kAppVersion'} · 最新 ${info.version}'),
                  subtitle: Text('构建号 ${info.build} · ${info.sizeText} · ${info.tag}'),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                  child: Text(info.changelog.isEmpty ? '优化播放体验' : info.changelog,
                      style: TextStyle(fontSize: 12.5, color: Theme.of(c).colorScheme.onSurface.withOpacity(.72))),
                ),
                if (task != null && task.status == DownloadStatus.running)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      LinearProgressIndicator(value: task.progress.toDouble()),
                      const SizedBox(height: 6),
                      Text('${task.statusText} ${(task.progress * 100).toStringAsFixed(0)}% · ${task.fileName}',
                          style: const TextStyle(fontSize: 11.5)),
                    ]),
                  ),
                if (u.deltaStage == 'patching')
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      LinearProgressIndicator(value: u.deltaPatchProgress.toDouble()),
                      const SizedBox(height: 6),
                      Text('正在合成差量包 ${(u.deltaPatchProgress * 100).toStringAsFixed(0)}%',
                          style: const TextStyle(fontSize: 11.5)),
                    ]),
                  ),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  if (task != null && !task.finished)
                    TextButton(onPressed: () => u.cancel('apk'), child: const Text('取消下载')),
                  if (u.deltaStage == 'ready')
                    FilledButton.icon(
                      icon: const Icon(Icons.install_mobile_rounded),
                      label: const Text('安装差量包'),
                      onPressed: () async {
                        final ok = await u.installPatchedApk();
                        _toast(c, ok ? '已唤起安装程序' : '无法唤起安装');
                      },
                    )
                  else if (u.deltaForCurrent() != null && info.hasUpdate)
                    FilledButton.icon(
                      icon: const Icon(Icons.bolt_rounded),
                      label: Text('差量 ${u.deltaForCurrent()!.sizeText}'),
                      onPressed: (u.deltaStage == 'downloading' || u.deltaStage == 'patching')
                          ? null : () => u.updateWithDelta(),
                    )
                  else if (task?.status == DownloadStatus.done)
                    FilledButton.icon(
                      icon: const Icon(Icons.install_mobile_rounded),
                      label: const Text('安装'),
                      onPressed: () async {
                        final ok = await u.installApk();
                        _toast(c, ok ? '已唤起安装程序' : '无法唤起安装，请在下载页手动打开');
                      },
                    )
                  else if (info.hasUpdate)
                    FilledButton.icon(
                      icon: const Icon(Icons.download_rounded),
                      label: const Text('下载安装包'),
                      onPressed: () => u.downloadApk(),
                    ),
                  const SizedBox(width: 16),
                ]),
              ],
            ]),
          ),
        ]);
      },
    ),
  );
}
