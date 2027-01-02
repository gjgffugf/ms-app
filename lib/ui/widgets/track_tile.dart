import 'package:flutter/material.dart';
import '../../core/models.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../glass.dart';

class CoverArt extends StatelessWidget {
  final String? url;
  final double size;
  final double radius;
  final IconData icon;
  const CoverArt({super.key, this.url, this.size = 48, this.radius = 12, this.icon = Icons.music_note_rounded});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          colors: [cs.primaryContainer, cs.tertiaryContainer],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Icon(icon, color: cs.onPrimaryContainer.withOpacity(.75), size: size * .46),
    );
    final art = normalizeArtUrl(url);
    if (art == null) {
      return SizedBox(width: size, height: size, child: placeholder);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.network(
        art,
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
        headers: const {'User-Agent': 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 Chrome/120 Safari/537.36'},
        errorBuilder: (_, __, ___) => SizedBox(width: size, height: size, child: placeholder),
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
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: cs.primary.withOpacity(.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(platformLabel(code),
          style: TextStyle(fontSize: 10, color: cs.primary, fontWeight: FontWeight.w600)),
    );
  }
}

class TrackTile extends StatelessWidget {
  final Track track;
  final bool active;
  final VoidCallback onTap;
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
      leading: CoverArt(url: track.cover, size: 48),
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
