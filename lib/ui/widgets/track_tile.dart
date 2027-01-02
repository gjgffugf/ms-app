import 'package:flutter/material.dart';
import '../../core/models.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../services/artwork.dart';
import '../glass.dart';
import 'package:provider/provider.dart';

/// 封面：自动反查补全 + 多候选 CDN 回退 + 加载失败可读占位。
class CoverArt extends StatelessWidget {
  final String? url;
  final double size;
  final double radius;
  final IconData icon;
  final Track? track;
  final String? label;

  const CoverArt({
    super.key,
    this.url,
    this.size = 48,
    this.radius = 12,
    this.icon = Icons.music_note_rounded,
    this.track,
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final word = (label ?? track?.name ?? '').trim();
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          colors: [cs.primaryContainer, cs.tertiaryContainer],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: word.isEmpty
            ? Icon(icon, color: cs.onPrimaryContainer.withOpacity(.75), size: size * .46)
            : Text(word.characters.first.toUpperCase(),
                style: TextStyle(
                  fontSize: size * .42,
                  fontWeight: FontWeight.w700,
                  color: cs.onPrimaryContainer.withOpacity(.85),
                )),
      ),
    );

    var effective = normalizeArtUrl(url);
    final art = context.read<ArtworkService>();
    if (effective == null && track != null) effective = art.cached(track!.key);

    final candidates = artCandidates(effective);
    if (candidates.isNotEmpty) {
      return _ArtImage(
        candidates: candidates,
        size: size,
        radius: radius,
        placeholder: placeholder,
      );
    }
    // 列表里的酷狗歌曲没有封面字段：按平台反查后回填
    if (track == null) return SizedBox(width: size, height: size, child: placeholder);
    return FutureBuilder<String?>(
      future: art.resolve(track!),
      builder: (_, snap) {
        final list = artCandidates(snap.data);
        if (list.isEmpty) return SizedBox(width: size, height: size, child: placeholder);
        return _ArtImage(candidates: list, size: size, radius: radius, placeholder: placeholder);
      },
    );
  }
}

/// 依次尝试候选地址；任一失败切到下一个，全部失败才显示占位。
class _ArtImage extends StatefulWidget {
  final List<String> candidates;
  final double size;
  final double radius;
  final Widget placeholder;

  const _ArtImage({
    required this.candidates,
    required this.size,
    required this.radius,
    required this.placeholder,
  });

  @override
  State<_ArtImage> createState() => _ArtImageState();
}

class _ArtImageState extends State<_ArtImage> {
  int _index = 0;

  @override
  void didUpdateWidget(covariant _ArtImage old) {
    super.didUpdateWidget(old);
    if (old.candidates.join('|') != widget.candidates.join('|')) _index = 0;
  }

  void _next() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _index + 1 < widget.candidates.length) {
        setState(() => _index++);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_index >= widget.candidates.length) {
      return SizedBox(width: widget.size, height: widget.size, child: widget.placeholder);
    }
    final url = widget.candidates[_index];
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: Image.network(
        key: ValueKey(url),
        url,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        cacheWidth: (widget.size * MediaQuery.devicePixelRatioOf(context)).round(),
        headers: artHeaders(url),
        errorBuilder: (_, __, ___) {
          _next();
          return SizedBox(width: widget.size, height: widget.size, child: widget.placeholder);
        },
      ),
    );
  }
}

class PlatformChip extends StatelessWidget {
  final String code;
  const PlatformChip({super.key, required this.code});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: cs.primary.withOpacity(.1),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(platformLabel(code),
          style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600,
              color: cs.primary.withOpacity(.9))),
    );
  }
}

class TrackTile extends StatelessWidget {
  final Track track;
  final VoidCallback onTap;
  final bool active;
  final VoidCallback? onMore;
  final Widget? trailing;

  const TrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.active = false,
    this.onMore,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tile = ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      leading: CoverArt(url: track.cover, track: track, size: 48),
      title: Text(track.name.isEmpty ? '未知歌曲' : track.name,
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? cs.primary : null, fontSize: 14.5)),
      subtitle: Row(children: [
        PlatformChip(code: track.source),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '${track.singer.isEmpty ? '未知歌手' : track.singer}'
            '${track.durationMs > 0 ? ' · ${track.durationText}' : ''}',
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: cs.onSurface.withOpacity(.6)),
          ),
        ),
      ]),
      trailing: (trailing == null && onMore == null)
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: [
              if (trailing != null) trailing!,
              if (onMore != null)
                IconButton(icon: const Icon(Icons.more_horiz_rounded, size: 20), onPressed: onMore),
            ]),
      onTap: onTap,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: TapScale(
        onTap: onTap,
        child: isGlass(context)
            ? GlassSurface(radius: 16, blur: 10, padding: EdgeInsets.zero, child: tile)
            : Card(child: tile),
      ),
    );
  }
}
