import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/brand_mark.dart';
import '../../library/application/media_library.dart';
import '../../library/domain/media_item.dart';
import '../../library/presentation/media_actions.dart';
import '../../library/presentation/media_widgets.dart';
import '../../library/presentation/open_media.dart';
import '../../player/presentation/player_screen.dart';

/// Home dashboard (design.md §4.2).
///
/// Quick navigation plus a summary of the real media library: counts and the
/// most recently added items. No placeholder statistics.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void showPlayer(PlayerTab tab) {
      ref.read(playerTabProvider.notifier).show(tab);
      context.go(AppRoutes.player);
    }

    final theme = Theme.of(context);
    final palette = AppPalette.of(context);

    final tiles = [
      _QuickTile(
        label: 'Videos',
        icon: Icons.movie_outlined,
        color: theme.colorScheme.primary,
        onTap: () => showPlayer(PlayerTab.videos),
      ),
      _QuickTile(
        label: 'Music',
        icon: Icons.music_note_outlined,
        color: palette.primaryBright,
        onTap: () => showPlayer(PlayerTab.music),
      ),
      _QuickTile(
        label: 'Files',
        icon: Icons.folder_outlined,
        color: palette.warning,
        onTap: () => context.go(AppRoutes.files),
      ),
      _QuickTile(
        label: 'Private Vault',
        icon: Icons.shield_outlined,
        color: theme.colorScheme.secondary,
        onTap: () => context.go(AppRoutes.vault),
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const BrandWordmark(),
        actions: [
          IconButton(
            tooltip: 'Search',
            onPressed: () => context.push(AppRoutes.search),
            icon: const Icon(Icons.search_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.xl,
          ),
          children: [
            Text('Play. Manage. Secure.', style: theme.textTheme.bodySmall),
            const SectionHeader(title: 'Quick access'),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 560 ? 4 : 2;
                const gap = AppSpacing.sm + 4;
                final width =
                    (constraints.maxWidth - gap * (columns - 1)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final tile in tiles)
                      SizedBox(width: width, child: tile),
                  ],
                );
              },
            ),
            const SectionHeader(title: 'Your library'),
            const _LibrarySummary(),
          ],
        ),
      ),
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      semanticLabel: 'Open $label',
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBadge(icon: icon, color: color),
          const SizedBox(height: AppSpacing.md),
          Text(
            label,
            style: Theme.of(context).textTheme.titleMedium,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _LibrarySummary extends ConsumerWidget {
  const _LibrarySummary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final library = ref.watch(visibleLibraryProvider);

    Widget card({
      required IconData icon,
      required String title,
      required String message,
      Widget? action,
    }) => AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBadge(icon: icon, color: theme.colorScheme.primary),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleMedium),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  action,
                ],
              ],
            ),
          ),
        ],
      ),
    );

    return library.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(AppSpacing.lg),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => card(
        icon: Icons.error_outline_rounded,
        title: "Couldn't read your media",
        message: 'Android did not return the media list.',
        action: OutlinedButton.icon(
          onPressed: () => ref.invalidate(mediaLibraryProvider),
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Try again'),
        ),
      ),
      data: (lib) {
        if (!lib.hasAccess) {
          return card(
            icon: Icons.perm_media_outlined,
            title: 'See your videos, music and photos',
            message:
                'Allow MediaPro to read the media on this phone. Nothing '
                'leaves your device.',
            action: FilledButton.icon(
              onPressed: () => requestMediaAccess(ref),
              icon: const Icon(Icons.lock_open_rounded),
              label: const Text('Allow access'),
            ),
          );
        }
        if (lib.isEmpty) {
          return card(
            icon: Icons.video_library_outlined,
            title: 'No media found',
            message:
                "Android hasn't indexed any videos, music or photos on this "
                'phone yet.',
          );
        }
        final recent = sortAndFilter([
          ...lib.videos,
          ...lib.audio,
          ...lib.images,
        ]).take(12).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${lib.videos.length} videos · ${lib.audio.length} songs · '
              '${lib.images.length} photos',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: palette.textSecondary,
              ),
            ),
            const SectionHeader(title: 'Recently added'),
            SizedBox(
              height: 150,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: recent.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: AppSpacing.sm),
                itemBuilder: (context, i) {
                  final item = recent[i];
                  return SizedBox(
                    width: 120,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.thumb),
                      onTap: () => openMedia(context, ref, recent, i),
                      onLongPress: () =>
                          showMediaActions(context, ref, recent, i),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ThumbBox(
                            item: item,
                            width: 120,
                            height: 110,
                            badge: item.kind == MediaKind.image
                                ? null
                                : formatDuration(item.duration),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            item.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
