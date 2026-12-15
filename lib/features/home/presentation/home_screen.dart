import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/brand_mark.dart';

/// Home dashboard (design.md §4.2).
///
/// Library-backed sections (Continue, Recently added, Recent folders, storage
/// summary) appear once media discovery exists (Phase 3). Until then the
/// screen shows only real navigation and an honest first-use state: no
/// placeholder statistics.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);

    final tiles = [
      _QuickTile(
        label: 'Videos',
        icon: Icons.movie_outlined,
        color: theme.colorScheme.primary,
        route: AppRoutes.player,
      ),
      _QuickTile(
        label: 'Music',
        icon: Icons.music_note_outlined,
        color: palette.primaryBright,
        route: AppRoutes.player,
      ),
      _QuickTile(
        label: 'Files',
        icon: Icons.folder_outlined,
        color: palette.warning,
        route: AppRoutes.files,
      ),
      _QuickTile(
        label: 'Private Vault',
        icon: Icons.shield_outlined,
        color: theme.colorScheme.secondary,
        route: AppRoutes.vault,
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: const BrandWordmark()),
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
            AppCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconBadge(
                    icon: Icons.video_library_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Nothing here yet',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Videos and music you play will show up here so '
                          'you can continue where you left off.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: palette.textSecondary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        OutlinedButton.icon(
                          onPressed: () => context.go(AppRoutes.files),
                          icon: const Icon(Icons.folder_open_outlined),
                          label: const Text('Browse files'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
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
    required this.route,
  });

  final String label;
  final IconData icon;
  final Color color;
  final String route;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      semanticLabel: 'Open $label',
      onTap: () => context.go(route),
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
