import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../services/player.dart';
import '../../services/update.dart';
import '../glass.dart';
import '../pages/player_page.dart';
import 'track_tile.dart';

/// 常驻暂停控制条：进度、封面、播放/暂停、下一首
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  void _open(BuildContext context) {
    Navigator.of(context).push(FadeScaleRoute(page: const PlayerPage(), duration: kSheetDuration));
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<PlayerController>(
      builder: (context, p, _) {
        final t = p.current;
        if (t == null) return const SizedBox.shrink();
        final cs = Theme.of(context).colorScheme;
        final bar = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 直接订阅播放器的时间流：即使控制条被折叠/缩小也持续刷新
            StreamBuilder<Duration?>(
              stream: p.durationStream,
              initialData: p.duration,
              builder: (_, ds) => StreamBuilder<Duration>(
                stream: p.positionStream,
                initialData: p.position,
                builder: (_, ps) {
                  final total = ds.data?.inMilliseconds ?? 0;
                  final pos = ps.data ?? Duration.zero;
                  final value = total > 0 ? (pos.inMilliseconds / total).clamp(0.0, 1.0) : 0.0;
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: value.toDouble(),
                      minHeight: 2.5,
                      backgroundColor: cs.primary.withOpacity(.12),
                      color: cs.primary,
                    ),
                  );
                },
              ),
            ),
            Row(children: [
              const SizedBox(width: 8),
              Hero(tag: 'cover:${t.key}', child: CoverArt(url: p.coverUrl ?? t.cover, track: t, size: 42, radius: 10)),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _open(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(t.singer.isEmpty ? '未知歌手' : t.singer, maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: cs.onSurface.withOpacity(.6))),
                    ],
                  ),
                ),
              ),
              IconButton(
                icon: Icon(p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 28),
                onPressed: p.toggle,
                tooltip: p.playing ? '暂停' : '播放',
              ),
              IconButton(icon: const Icon(Icons.skip_next_rounded, size: 26), onPressed: p.next),
              const SizedBox(width: 4),
            ]),
            const SizedBox(height: 6),
          ],
        );

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: GlassSurface(
              radius: 18,
              blur: 16,
              padding: EdgeInsets.zero,
              force: isGlass(context),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => _open(context),
                child: AnimatedSwitcher(
                  duration: kFastDuration,
                  child: KeyedSubtree(key: ValueKey(t.key), child: bar),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 供页面复用：跳转播放页
void openPlayerPage(BuildContext context) =>
    Navigator.of(context).push(FadeScaleRoute(page: const PlayerPage(), duration: kSheetDuration));
