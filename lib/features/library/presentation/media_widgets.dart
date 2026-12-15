import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/permissions/permission_service.dart';
import '../../../core/widgets/state_message.dart';
import '../application/media_library.dart';
import '../data/media_source.dart';
import '../domain/media_item.dart';

/// Preview image for a media item, with an icon fallback when the item has
/// no artwork or cannot be decoded.
class MediaThumbnail extends ConsumerStatefulWidget {
  const MediaThumbnail({
    super.key,
    required this.item,
    this.size = 256,
    this.fit = BoxFit.cover,
    this.iconSize = 24,
  });

  final MediaItem item;

  /// Requested decode size in pixels.
  final int size;
  final BoxFit fit;
  final double iconSize;

  @override
  ConsumerState<MediaThumbnail> createState() => _MediaThumbnailState();
}

class _MediaThumbnailState extends ConsumerState<MediaThumbnail> {
  late Future<Uint8List?> _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MediaThumbnail old) {
    super.didUpdateWidget(old);
    if (old.item.uri != widget.item.uri || old.size != widget.size) _load();
  }

  void _load() =>
      _future = ref.read(thumbnailCacheProvider).get(widget.item, widget.size);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          switch (widget.item.kind) {
            MediaKind.video => Icons.movie_outlined,
            MediaKind.audio => Icons.music_note_rounded,
            MediaKind.image => Icons.image_outlined,
          },
          size: widget.iconSize,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) return fallback;
        return Image.memory(
          bytes,
          fit: widget.fit,
          gaplessPlayback: true,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => fallback,
        );
      },
    );
  }
}

/// Resolves the library's loading / no-access / error states and only calls
/// [builder] with a readable library.
class LibraryGate extends ConsumerWidget {
  const LibraryGate({super.key, required this.builder, this.subject = 'media'});

  final Widget Function(BuildContext context, MediaLibrary library) builder;

  /// What this screen shows, for the messages ("videos", "music"...).
  final String subject;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(visibleLibraryProvider);
    return library.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => StateMessage(
        kind: StateKind.error,
        icon: Icons.error_outline_rounded,
        title: "Couldn't read your $subject",
        message: 'Android did not return the media list. Try again.',
        primaryAction: StateAction(
          label: 'Try again',
          icon: Icons.refresh_rounded,
          onPressed: () => ref.invalidate(mediaLibraryProvider),
        ),
      ),
      data: (lib) {
        if (!lib.hasAccess) {
          final blocked = lib.access == AccessStatus.permanentlyDenied;
          return StateMessage(
            kind: StateKind.permission,
            icon: Icons.perm_media_outlined,
            title: 'Allow access to see your $subject',
            message: blocked
                ? 'Media access is turned off for MediaPro. Turn on '
                      '"Photos and videos" and "Music and audio" in Android '
                      'settings, then come back.'
                : 'MediaPro needs permission to list the videos, music and '
                      'photos on this phone. Nothing leaves your device.',
            primaryAction: StateAction(
              label: blocked ? 'Open settings' : 'Allow access',
              icon: blocked ? Icons.settings_outlined : Icons.lock_open_rounded,
              onPressed: () => requestMediaAccess(ref),
            ),
          );
        }
        return Column(
          children: [
            const ScanBanner(),
            Expanded(child: builder(context, lib)),
          ],
        );
      },
    );
  }
}

/// Shown while the library is being rescanned, with a Stop button.
class ScanBanner extends ConsumerWidget {
  const ScanBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scan = ref.watch(scanProgressProvider);
    if (scan == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.xs,
            AppSpacing.xs,
          ),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  value: scan.done == 0 ? null : scan.done / 3,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  scan.found == 0
                      ? 'Scanning your media…'
                      : 'Scanning… ${scan.found} items found',
                ),
              ),
              TextButton(
                onPressed: () =>
                    ref.read(scanProgressProvider.notifier).cancel(),
                child: const Text('Stop'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Banner explaining partial access (e.g. Android 14 "selected photos").
class PartialAccessBanner extends ConsumerWidget {
  const PartialAccessBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppPalette.of(context);
    return Material(
      color: palette.warning.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(AppRadius.button),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.xs,
          AppSpacing.sm,
        ),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, color: palette.warning),
            const SizedBox(width: AppSpacing.sm),
            const Expanded(
              child: Text('MediaPro can only see some of your media.'),
            ),
            TextButton(
              onPressed: () => requestMediaAccess(ref),
              child: const Text('Allow all'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small rounded rectangle preview used in list rows.
class ThumbBox extends StatelessWidget {
  const ThumbBox({
    super.key,
    required this.item,
    required this.width,
    required this.height,
    this.badge,
  });

  final MediaItem item;
  final double width;
  final double height;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.thumb),
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            MediaThumbnail(item: item, size: 256),
            if (badge != null)
              Positioned(
                right: 4,
                bottom: 4,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    child: Text(
                      badge!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class VideoTile extends StatelessWidget {
  const VideoTile({
    super.key,
    required this.item,
    required this.onTap,
    this.onLongPress,
    this.progress,
  });

  final MediaItem item;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Watched fraction (0–1) for "Continue watching", or null.
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListTile(
      onTap: onTap,
      onLongPress: onLongPress,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: 2,
      ),
      leading: ThumbBox(
        item: item,
        width: 104,
        height: 60,
        badge: item.duration > Duration.zero
            ? formatDuration(item.duration)
            : null,
      ),
      title: Text(
        item.displayTitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${formatBytes(item.size)} · ${item.folderName}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: palette.textSecondary),
          ),
          if (progress != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: LinearProgressIndicator(
                value: progress!.clamp(0.0, 1.0),
                minHeight: 3,
                semanticsLabel: 'Watched',
              ),
            ),
        ],
      ),
    );
  }
}

class AudioTile extends StatelessWidget {
  const AudioTile({
    super.key,
    required this.item,
    required this.onTap,
    this.playing = false,
    this.favourite = false,
    this.onLongPress,
  });

  final MediaItem item;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool playing;
  final bool favourite;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = AppPalette.of(context);
    final details = [
      item.artist ?? 'Unknown artist',
      if (item.duration > Duration.zero) formatDuration(item.duration),
    ].join(' · ');
    return ListTile(
      onTap: onTap,
      onLongPress: onLongPress,
      selected: playing,
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      leading: ThumbBox(item: item, width: 48, height: 48),
      title: Text(
        item.displayTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        details,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: palette.textSecondary),
      ),
      trailing: playing
          ? Icon(
              Icons.graphic_eq_rounded,
              color: scheme.primary,
              semanticLabel: 'Now playing',
            )
          : favourite
          ? Icon(
              Icons.favorite_rounded,
              size: 18,
              color: scheme.primary,
              semanticLabel: 'Favourite',
            )
          : null,
    );
  }
}

/// Square photo cell for grids.
class PhotoCell extends StatelessWidget {
  const PhotoCell({
    super.key,
    required this.item,
    required this.onTap,
    this.onLongPress,
  });

  final MediaItem item;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Photo ${item.name}',
      onLongPressHint: onLongPress == null ? null : 'Show actions',
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.thumb),
          child: MediaThumbnail(item: item, size: 256),
        ),
      ),
    );
  }
}

/// Search field + sort menu shown above media lists.
class LibraryToolbar extends StatelessWidget {
  const LibraryToolbar({
    super.key,
    required this.hint,
    required this.onQuery,
    required this.sort,
    required this.onSort,
    this.sorts = MediaSort.values,
    this.trailing,
  });

  final String hint;
  final ValueChanged<String> onQuery;
  final MediaSort sort;
  final ValueChanged<MediaSort> onSort;
  final List<MediaSort> sorts;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.xs,
        AppSpacing.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              onChanged: onQuery,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: hint,
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
              ),
            ),
          ),
          PopupMenuButton<MediaSort>(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort_rounded),
            initialValue: sort,
            onSelected: onSort,
            itemBuilder: (context) => [
              for (final s in sorts)
                CheckedPopupMenuItem(
                  value: s,
                  checked: s == sort,
                  child: Text(s.label),
                ),
            ],
          ),
          ?trailing,
        ],
      ),
    );
  }
}
