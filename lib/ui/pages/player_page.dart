import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/models.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../services/player.dart';
import '../../state/app_state.dart';
import '../glass.dart';
import '../widgets/sheets.dart';
import '../widgets/track_tile.dart';

String _mmss(Duration d) =>
    '${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key});
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  final _lyricScroll = ScrollController();
  int _lastLyric = -1;
  double? _dragValue;

  @override
  void dispose() {
    _lyricScroll.dispose();
    super.dispose();
  }

  void _scrollLyric(int index, int count) {
    if (index == _lastLyric || !_lyricScroll.hasClients || count == 0) return;
    _lastLyric = index;
    final offset = (index * 42 - 90).clamp(0.0, _lyricScroll.position.maxScrollExtent);
    _lyricScroll.animateTo(offset.toDouble(), duration: kPageDuration, curve: kSpringish);
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<PlayerController>(
      builder: (context, p, _) {
        final t = p.current;
        final cs = Theme.of(context).colorScheme;
        final app = context.watch<AppState>();
        if (t == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('还没有播放中的歌曲')),
          );
        }
        final lyrics = p.lyrics;
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
                onPressed: () => Navigator.pop(context)),
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('正在播放', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              Text(platformLabel(t.source), style: TextStyle(fontSize: 10.5, color: cs.onSurface.withOpacity(.6))),
            ]),
            actions: [
              IconButton(icon: const Icon(Icons.queue_music_rounded), tooltip: '播放队列',
                  onPressed: () => showQueueSheet(context)),
              const SizedBox(width: 4),
            ],
          ),
          body: AmbientBackground(
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Column(children: [
                  const SizedBox(height: 8),
                  Expanded(
                    flex: 5,
                    child: Center(
                      child: AnimatedScale(
                        scale: p.playing ? 1 : .94,
                        duration: const Duration(milliseconds: 420),
                        curve: kSpringish,
                        child: Hero(
                          tag: 'cover:${t.key}',
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(28),
                            child: CoverArt(
                              url: p.coverUrl ?? t.cover,
                              size: MediaQuery.of(context).size.width - 76,
                              radius: 28,
                              icon: Icons.album_rounded,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  AnimatedSwitcher(
                    duration: kFastDuration,
                    child: Column(
                      key: ValueKey(t.key),
                      children: [
                        Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text(t.singer.isEmpty ? '未知歌手' : t.singer, maxLines: 1,
                            style: TextStyle(fontSize: 13, color: cs.onSurface.withOpacity(.62))),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    flex: 3,
                    child: p.loading
                        ? const Center(child: CircularProgressIndicator())
                        : p.notice != null
                            ? Center(child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                child: Text(p.notice!, textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 12.5, color: cs.error))))
                            : lyrics.isEmpty
                                ? Center(child: Text('暂无歌词',
                                    style: TextStyle(fontSize: 12.5, color: cs.onSurface.withOpacity(.45))))
                                : StreamBuilder<Duration>(
                                    stream: p.positionStream,
                                    initialData: p.position,
                                    builder: (_, snap) {
                                      final pos = snap.data ?? Duration.zero;
                                      var idx = 0;
                                      for (var i = 0; i < lyrics.length; i++) {
                                        if (lyrics[i].time <= pos) idx = i; else break;
                                      }
                                      WidgetsBinding.instance.addPostFrameCallback(
                                          (_) => _scrollLyric(idx, lyrics.length));
                                      return ShaderMask(
                                        shaderCallback: (r) => const LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
                                          stops: [0, .18, .82, 1],
                                        ).createShader(r),
                                        child: ListView.builder(
                                          controller: _lyricScroll,
                                          padding: const EdgeInsets.symmetric(vertical: 18),
                                          itemCount: lyrics.length,
                                          itemBuilder: (_, i) => Container(
                                            height: 42,
                                            alignment: Alignment.center,
                                            child: AnimatedDefaultTextStyle(
                                              duration: kFastDuration,
                                              style: TextStyle(
                                                fontSize: i == idx ? 15 : 13,
                                                fontWeight: i == idx ? FontWeight.w700 : FontWeight.w400,
                                                color: i == idx ? cs.primary : cs.onSurface.withOpacity(.45),
                                              ),
                                              child: Text(lyrics[i].text, textAlign: TextAlign.center, maxLines: 2),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                  ),
                  StreamBuilder<Duration>(
                    stream: p.positionStream,
                    initialData: p.position,
                    builder: (_, snap) {
                      final pos = snap.data ?? Duration.zero;
                      final totalMs = p.duration.inMilliseconds;
                      return Column(children: [
                        Slider(
                          value: _dragValue ??
                              (totalMs > 0 ? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0) : 0),
                          onChanged: totalMs > 0
                              ? (v) => setState(() => _dragValue = v)
                              : null,
                          onChangeEnd: (v) {
                            p.seek(Duration(milliseconds: (v * totalMs).round()));
                            setState(() => _dragValue = null);
                          },
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                            Text(_mmss(pos), style: const TextStyle(fontSize: 11)),
                            Text(_mmss(p.duration), style: const TextStyle(fontSize: 11)),
                          ]),
                        ),
                      ]);
                    },
                  ),
                  const SizedBox(height: 6),
                  GlassSurface(
                    radius: 24,
                    blur: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    force: isGlass(context),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      IconButton(
                        icon: Icon(p.repeat == RepeatMode.off ? Icons.repeat_rounded :
                            (p.repeat == RepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_on_rounded)),
                        tooltip: '循环模式',
                        onPressed: () => p.setRepeat(RepeatMode.values[(p.repeat.index + 1) % 3]),
                      ),
                      IconButton(icon: const Icon(Icons.skip_previous_rounded, size: 32), onPressed: p.previous),
                      GestureDetector(
                        onTap: p.toggle,
                        child: AnimatedContainer(
                          duration: kFastDuration,
                          width: 60, height: 60,
                          decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle),
                          child: Icon(p.loading ? Icons.hourglass_top_rounded :
                              (p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                              color: cs.onPrimary, size: 32),
                        ),
                      ),
                      IconButton(icon: const Icon(Icons.skip_next_rounded, size: 32), onPressed: p.next),
                      IconButton(
                        icon: Icon(p.shuffle ? Icons.shuffle_on_rounded : Icons.shuffle_rounded),
                        tooltip: '随机播放',
                        onPressed: p.toggleShuffle,
                      ),
                    ]),
                  ),
                  const SizedBox(height: 10),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    IconButton(
                      icon: Icon(app.isLiked(t) ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                          color: app.isLiked(t) ? cs.primary : null),
                      tooltip: '收藏', onPressed: () => app.toggleLike(t),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.high_quality_rounded, size: 18),
                      label: Text(qualityLabel(p.effectiveQuality(t.source)), style: const TextStyle(fontSize: 11.5)),
                      onPressed: () => showQualitySheet(context, track: t),
                    ),
                    IconButton(icon: const Icon(Icons.bedtime_outlined), tooltip: '睡眠定时',
                        onPressed: () => showSleepSheet(context)),
                    IconButton(icon: const Icon(Icons.more_horiz_rounded), tooltip: '更多',
                        onPressed: () => showTrackSheet(context, t)),
                    if (p.sleepLeft != null)
                      Text('${p.sleepLeft!.inMinutes}:${(p.sleepLeft!.inSeconds % 60).toString().padLeft(2, '0')}',
                          style: TextStyle(fontSize: 11, color: cs.primary)),
                  ]),
                  const SizedBox(height: 12),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}
