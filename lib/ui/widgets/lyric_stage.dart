import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../core/models.dart';
import '../../core/motion.dart';
import '../../services/player.dart';

/// 歌词样式 id → 名称（Folia 风格的全屏歌词舞台参考 chthollyphile/folia-major）
const lyricStyleNames = <String, String>{
  'classic': '经典滚动',
  'shangyang': '商鞅·上扬',
  'liuguang': '流光',
};

/// 播放页歌词区域统一样式；按个性化设置切换渲染模式。
class LyricView extends StatelessWidget {
  final PlayerController player;
  final List<LyricLine> lyrics;
  final String? cover;
  final String style;
  final double scale;
  final double glow;

  const LyricView({
    super.key,
    required this.player,
    required this.lyrics,
    required this.cover,
    required this.style,
    required this.scale,
    required this.glow,
  });

  @override
  Widget build(BuildContext context) {
    if (lyrics.isEmpty) {
      return Center(child: Text('暂无歌词',
          style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurface.withOpacity(.45))));
    }
    return StreamBuilder<Duration>(
      stream: player.positionStream,
      initialData: player.position,
      builder: (context, snap) {
        final pos = snap.data ?? Duration.zero;
        var idx = 0;
        for (var i = 0; i < lyrics.length; i++) {
          if (lyrics[i].time <= pos) idx = i; else break;
        }
        final end = idx + 1 < lyrics.length ? lyrics[idx + 1].time : (lyrics[idx].time + const Duration(seconds: 4));
        final span = end - lyrics[idx].time;
        final lineProgress = span.inMilliseconds <= 0
            ? 0.0
            : ((pos - lyrics[idx].time).inMilliseconds / span.inMilliseconds).clamp(0.0, 1.0);
        return switch (style) {
          'shangyang' => _Stage(
              style: _StageStyle.shangyang, lyrics: lyrics, idx: idx,
              progress: lineProgress, cover: cover, scale: scale, glow: glow),
          'liuguang' => _Stage(
              style: _StageStyle.liuguang, lyrics: lyrics, idx: idx,
              progress: lineProgress, cover: cover, scale: scale, glow: glow),
          _ => _ClassicLyrics(lyrics: lyrics, idx: idx, scale: scale),
        };
      },
    );
  }
}

enum _StageStyle { shangyang, liuguang }

/// 全屏沉浸式歌词舞台：封面模糊背景 + 上扬/流光大字 + 逐字扫光。
class _Stage extends StatelessWidget {
  final _StageStyle style;
  final List<LyricLine> lyrics;
  final int idx;
  final double progress;
  final String? cover;
  final double scale;
  final double glow;

  const _Stage({
    required this.style,
    required this.lyrics,
    required this.idx,
    required this.progress,
    required this.cover,
    required this.scale,
    required this.glow,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final art = normalizeArtUrl(cover);
    final shangyang = style == _StageStyle.shangyang;

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Stack(fit: StackFit.expand, children: [
        // 封面打底：模糊 + 暗化，动效收在字的后面
        if (art != null)
          Positioned.fill(
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 34, sigmaY: 34),
              child: Image.network(art, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            ),
          ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft, end: Alignment.bottomRight,
                colors: dark
                    ? [const Color(0xCC0B1020), const Color(0xB3101226), const Color(0xCC1A1030)]
                    : [const Color(0xAAE8EEFF), const Color(0xAAF3ECFF), const Color(0xAAE2F3FF)],
              ),
            ),
          ),
        ),
        // 随主题的光晕
        Positioned(
          top: -60, left: -40,
          child: Container(width: 220, height: 220,
              decoration: BoxDecoration(shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [cs.primary.withOpacity(.22 * glow + .06), Colors.transparent]))),
        ),
        Positioned(
          bottom: -80, right: -60,
          child: Container(width: 260, height: 260,
              decoration: BoxDecoration(shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [cs.tertiary.withOpacity(.22 * glow + .06), Colors.transparent]))),
        ),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 420),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, anim) {
                final dir = shangyang ? 0.32 : 0.12;
                return SlideTransition(
                  position: Tween<Offset>(begin: Offset(0, dir), end: Offset.zero)
                      .animate(anim),
                  child: FadeTransition(
                    opacity: anim,
                    child: ScaleTransition(
                      scale: Tween<double>(begin: shangyang ? .9 : .98, end: 1).animate(anim),
                      child: child,
                    ),
                  ),
                );
              },
              child: KeyedSubtree(
                key: ValueKey('$idx-${style.name}'),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 上一句向上淡出
                    if (idx > 0)
                      AnimatedOpacity(
                        duration: kPageDuration, opacity: .28,
                        child: Text(lyrics[idx - 1].text, textAlign: TextAlign.center, maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13 * scale,
                                color: cs.onSurface.withOpacity(.5))),
                      ),
                    const SizedBox(height: 16),
                    _StageLine(
                      text: lyrics[idx].text,
                      progress: progress,
                      scale: scale,
                      glow: glow,
                      shangyang: shangyang,
                    ),
                    const SizedBox(height: 22),
                    // 下一句提示：从下方上扬淡入
                    if (idx + 1 < lyrics.length)
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 520),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, child) => Opacity(
                          opacity: .18 + .32 * v,
                          child: Transform.translate(offset: Offset(0, 12 * (1 - v)), child: child),
                        ),
                        child: Text(lyrics[idx + 1].text, textAlign: TextAlign.center, maxLines: 2,
                            style: TextStyle(fontSize: 14 * scale,
                                color: cs.onSurface.withOpacity(.8))),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// 当前行：逐字扫光 + 发光 + 呼吸缩放
class _StageLine extends StatefulWidget {
  final String text;
  final double progress;
  final double scale;
  final double glow;
  final bool shangyang;

  const _StageLine({required this.text, required this.progress,
      required this.scale, required this.glow, required this.shangyang});

  @override
  State<_StageLine> createState() => _StageLineState();
}

class _StageLineState extends State<_StageLine> {
  double _displayed = 0;

  List<double> _stops(double stop) {
    final raw = <double>[
      0,
      (stop - .18).clamp(0.0, 1.0),
      stop.clamp(0.0, 1.0),
      (stop + .16).clamp(0.0, 1.0),
      1,
    ];
    for (var i = 1; i < raw.length; i++) {
      if (raw[i] <= raw[i - 1]) raw[i] = (raw[i - 1] + .0001).clamp(0.0, 1.0);
    }
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final base = TextStyle(
      fontSize: (widget.shangyang ? 27 : 25) * widget.scale,
      height: 1.35,
      fontWeight: FontWeight.w800,
      letterSpacing: widget.shangyang ? .6 : .2,
      color: Colors.white,
      shadows: [
        Shadow(color: cs.primary.withOpacity(.35 + .45 * widget.glow),
            blurRadius: 18 + 22 * widget.glow),
        Shadow(color: cs.tertiary.withOpacity(.18 * widget.glow), blurRadius: 30),
      ],
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: _displayed, end: widget.progress),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOut,
      builder: (_, v, __) {
        _displayed = v;
        final stop = v.clamp(0.0, 1.0);
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (r) => LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              cs.onSurface.withOpacity(.62),
              cs.onSurface.withOpacity(.62),
              Colors.white,
              cs.onSurface.withOpacity(.72),
              cs.onSurface.withOpacity(.62),
            ],
            stops: _stops(stop),
          ).createShader(r),
          child: AnimatedScale(
            scale: 1 + .02 * widget.glow * (widget.shangyang ? 1 : .5),
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeInOut,
            child: Text(widget.text, textAlign: TextAlign.center, style: base, maxLines: 3),
          ),
        );
      },
    );
  }
}

/// 经典逐行滚动歌词
class _ClassicLyrics extends StatefulWidget {
  final List<LyricLine> lyrics;
  final int idx;
  final double scale;
  const _ClassicLyrics({required this.lyrics, required this.idx, required this.scale});
  @override
  State<_ClassicLyrics> createState() => _ClassicLyricsState();
}

class _ClassicLyricsState extends State<_ClassicLyrics> {
  final _scroll = ScrollController();
  int _last = -1;

  @override
  void dispose() { _scroll.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    if (widget.idx != _last) {
      _last = widget.idx;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        _scroll.animateTo(
          (widget.idx * 42 - 90).clamp(0.0, _scroll.position.maxScrollExtent).toDouble(),
          duration: kPageDuration, curve: kSpringish);
      });
    }
    final cs = Theme.of(context).colorScheme;
    return ShaderMask(
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
        stops: [0, .18, .82, 1],
      ).createShader(r),
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.symmetric(vertical: 18),
        itemCount: widget.lyrics.length,
        itemBuilder: (_, i) => Container(
          height: 42,
          alignment: Alignment.center,
          child: AnimatedDefaultTextStyle(
            duration: kFastDuration,
            style: TextStyle(
              fontSize: (i == widget.idx ? 15 : 13) * widget.scale,
              fontWeight: i == widget.idx ? FontWeight.w700 : FontWeight.w400,
              color: i == widget.idx ? cs.primary : cs.onSurface.withOpacity(.45),
            ),
            child: Text(widget.lyrics[i].text, textAlign: TextAlign.center, maxLines: 2),
          ),
        ),
      ),
    );
  }
}
