import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../services/player.dart';
import '../../services/update.dart';
import '../../state/app_state.dart';
import '../glass.dart';
import '../widgets/sheets.dart';
import '../widgets/track_tile.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> with AutomaticKeepAliveClientMixin {
  String? _openedPlaylist;

  @override
  bool get wantKeepAlive => true;

  Future<void> _newPlaylist(BuildContext context) async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('新建歌单'),
        content: TextField(controller: ctrl, autofocus: true, decoration: const InputDecoration(hintText: '歌单名称')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('创建')),
        ],
      ),
    );
    if (name != null && context.mounted) context.read<AppState>().createPlaylist(name);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cs = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('我的曲库', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: cs.onSurface)),
            ),
          ),
          TabBar(
            isScrollable: false,
            labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            tabs: const [Tab(text: '喜欢'), Tab(text: '最近'), Tab(text: '歌单'), Tab(text: '下载')],
            onTap: (_) => setState(() => _openedPlaylist = null),
          ),
          Expanded(
            child: TabBarView(children: [
              _TrackList(
                tracks: (c) => c.watch<AppState>().liked,
                empty: '还没有收藏的歌曲',
                actions: const [],
              ),
              _TrackList(
                tracks: (c) => c.watch<AppState>().recent,
                empty: '还没有播放记录',
                actions: [
                  TextButton.icon(
                    icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                    label: const Text('清空'),
                    onPressed: () => context.read<AppState>().clearRecent(),
                  ),
                ],
              ),
              _PlaylistView(opened: _openedPlaylist, onOpen: (n) => setState(() => _openedPlaylist = n),
                  onNew: () => _newPlaylist(context)),
              const _DownloadList(),
            ]),
          ),
        ],
      ),
    );
  }
}

class _TrackList extends StatelessWidget {
  final List<Track> Function(BuildContext) tracks;
  final String empty;
  final List<Widget> actions;
  const _TrackList({required this.tracks, required this.empty, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    final list = tracks(context);
    final player = context.read<PlayerController>();
    if (list.isEmpty) {
      return Center(child: Text(empty, style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withOpacity(.5))));
    }
    return Column(children: [
      if (actions.isNotEmpty) Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
      Expanded(
        child: ListView.builder(
          padding: const EdgeInsets.only(bottom: 90),
          itemCount: list.length,
          itemBuilder: (c, i) => Consumer<PlayerController>(
            builder: (_, p, __) => TrackTile(
              track: list[i],
              active: p.current?.key == list[i].key,
              onTap: () => player.playTrack(list[i], queue: list),
              onMore: () => showTrackSheet(c, list[i]),
            ),
          ),
        ),
      ),
    ]);
  }
}

class _PlaylistView extends StatelessWidget {
  final String? opened;
  final void Function(String?) onOpen;
  final VoidCallback onNew;
  const _PlaylistView({required this.opened, required this.onOpen, required this.onNew});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final player = context.read<PlayerController>();
    if (opened != null && app.playlists.containsKey(opened)) {
      final list = app.playlists[opened]!;
      return Column(children: [
        ListTile(
          leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => onOpen(null)),
          title: Text(opened!, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${list.length} 首'),
          trailing: IconButton(icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () { app.deletePlaylist(opened!); onOpen(null); }),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('在歌曲菜单里「加入歌单」'))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 90),
                  itemCount: list.length,
                  itemBuilder: (c, i) => TrackTile(
                    track: list[i],
                    active: player.current?.key == list[i].key,
                    onTap: () => player.playTrack(list[i], queue: list),
                    trailing: IconButton(icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => app.removeFromPlaylist(opened!, list[i])),
                    onMore: () => showTrackSheet(c, list[i]),
                  ),
                ),
        ),
      ]);
    }
    final names = app.playlists.keys.toList();
    return Column(children: [
      Align(alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextButton.icon(icon: const Icon(Icons.add_rounded), label: const Text('新建歌单'), onPressed: onNew),
          )),
      Expanded(
        child: names.isEmpty
            ? const Center(child: Text('还没有歌单'))
            : ListView.builder(
                padding: const EdgeInsets.only(bottom: 90),
                itemCount: names.length,
                itemBuilder: (c, i) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                  child: GlassSurface(
                    radius: 16, blur: 10, padding: EdgeInsets.zero,
                    force: isGlass(context),
                    child: ListTile(
                      leading: const Icon(Icons.playlist_play_rounded),
                      title: Text(names[i]),
                      subtitle: Text('${app.playlists[names[i]]!.length} 首'),
                      onTap: () => onOpen(names[i]),
                    ),
                  ),
                ),
              ),
      ),
    ]);
  }
}

class _DownloadList extends StatelessWidget {
  const _DownloadList();

  @override
  Widget build(BuildContext context) {
    return Consumer<UpdateService>(
      builder: (c, u, _) {
        final list = u.allTasks;
        if (list.isEmpty) {
          return Center(child: Text('暂无下载任务', style: TextStyle(color: Theme.of(c).colorScheme.onSurface.withOpacity(.5))));
        }
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 90),
          itemCount: list.length,
          itemBuilder: (_, i) {
            final t = list[i];
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: GlassSurface(
                radius: 16, blur: 10, padding: const EdgeInsets.all(10),
                force: isGlass(context),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(t.isApk ? Icons.android_rounded : Icons.audio_file_rounded, size: 20),
                    const SizedBox(width: 8),
                    Expanded(child: Text(t.fileName, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
                    IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => u.remove(t.id)),
                  ]),
                  const SizedBox(height: 4),
                  LinearProgressIndicator(value: t.status == DownloadStatus.done ? 1 : t.progress.toDouble()),
                  const SizedBox(height: 6),
                  Row(children: [
                    Text('${t.statusText}${t.total > 0 ? ' · ${(t.received / 1048576).toStringAsFixed(1)}/${(t.total / 1048576).toStringAsFixed(1)} MB' : ''}',
                        style: const TextStyle(fontSize: 11)),
                    const Spacer(),
                    if (!t.finished)
                      TextButton(onPressed: () => u.cancel(t.id), child: const Text('取消')),
                    if (t.status == DownloadStatus.done)
                      TextButton(
                        onPressed: () async {
                          final ok = t.isApk ? await u.installApk() : await u.openFile(t.path!);
                          if (c.mounted) {
                            ScaffoldMessenger.of(c).showSnackBar(SnackBar(
                                content: Text(ok ? '已打开文件' : '无法打开该文件'), behavior: SnackBarBehavior.floating));
                          }
                        },
                        child: Text(t.isApk ? '安装' : '打开'),
                      ),
                    if (t.status == DownloadStatus.failed)
                      TextButton(onPressed: () => u.startDownload(id: t.id, url: t.url, fileName: t.fileName, isApk: t.isApk),
                          child: const Text('重试')),
                  ]),
                ]),
              ),
            );
          },
        );
      },
    );
  }
}
