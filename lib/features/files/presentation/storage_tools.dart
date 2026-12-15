import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/widgets/app_dialogs.dart';
import '../../library/application/media_library.dart';
import '../../library/data/media_source.dart';
import '../../library/domain/media_item.dart';
import '../../library/presentation/media_actions.dart';
import '../../library/presentation/media_widgets.dart';
import '../../library/presentation/open_media.dart';
import 'device_files.dart';

/// What uses space: volumes, media by type, largest files and folders.
///
/// Built from Android's media index (videos, music, photos). Other files
/// are only counted inside the volume totals, because MediaPro can't see
/// them without folder access.
class StorageAnalyzerScreen extends ConsumerWidget {
  const StorageAnalyzerScreen({super.key});

  static const path = '/storage-analyzer';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final volumes = ref.watch(storageVolumesProvider);
    final palette = AppPalette.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Storage analyzer')),
      body: LibraryGate(
        subject: 'storage',
        builder: (context, library) {
          int total(List<MediaItem> l) => l.fold(0, (a, i) => a + i.size);
          final byKind = [
            ('Videos', Icons.movie_rounded, total(library.videos)),
            ('Music', Icons.music_note_rounded, total(library.audio)),
            ('Photos', Icons.image_rounded, total(library.images)),
          ];
          final mediaTotal = byKind.fold(0, (a, k) => a + k.$3);
          final largest = [...library.all]
            ..sort((a, b) => b.size.compareTo(a.size));
          final folders = [for (final f in library.folders) (f, total(f.items))]
            ..sort((a, b) => b.$2.compareTo(a.$2));
          final primary = switch (volumes) {
            AsyncData(:final value) =>
              value.where((v) => v.primary && v.total != null).firstOrNull,
            _ => null,
          };

          return ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              if (primary != null) ...[
                Text('Internal storage', style: theme.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.sm),
                _StackedBar(
                  total: primary.total!,
                  parts: [
                    for (final (i, k) in byKind.indexed)
                      (k.$1, k.$3, _colors(context)[i]),
                    (
                      'Apps, system and other files',
                      (primary.total! - primary.free! - mediaTotal).clamp(
                        0,
                        primary.total!,
                      ),
                      palette.textSecondary,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '${formatBytes(primary.free!)} free of '
                  '${formatBytes(primary.total!)}',
                  style: TextStyle(color: palette.textSecondary),
                ),
                const SizedBox(height: AppSpacing.lg),
              ],
              Text('Media by type', style: theme.textTheme.titleSmall),
              for (final (i, k) in byKind.indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(k.$2, color: _colors(context)[i]),
                  title: Text(k.$1),
                  trailing: Text(formatBytes(k.$3)),
                ),
              const Divider(),
              Text('Largest files', style: theme.textTheme.titleSmall),
              if (largest.isEmpty) const Text('No media found.'),
              for (final (i, item) in largest.take(15).indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: ThumbBox(item: item, width: 48, height: 48),
                  title: Text(
                    item.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    item.folderName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Text(formatBytes(item.size)),
                  onTap: () => openMedia(context, ref, largest, i),
                  onLongPress: () => showMediaActions(context, ref, largest, i),
                ),
              const Divider(),
              Text('Largest media folders', style: theme.textTheme.titleSmall),
              for (final (f, size) in folders.take(10))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.folder_rounded, color: palette.warning),
                  title: Text(f.name),
                  subtitle: Text(
                    f.path,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Text(formatBytes(size)),
                ),
            ],
          );
        },
      ),
    );
  }

  List<Color> _colors(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return [s.primary, s.tertiary, s.secondary];
  }
}

class _StackedBar extends StatelessWidget {
  const _StackedBar({required this.total, required this.parts});

  final int total;
  final List<(String, int, Color)> parts;

  @override
  Widget build(BuildContext context) {
    final track = Theme.of(context).colorScheme.surfaceContainerHighest;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          label: [for (final p in parts) '${p.$1} ${formatBytes(p.$2)}']
              .join(', '),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 14,
              child: Row(
                children: [
                  for (final p in parts)
                    if (p.$2 > 0)
                      Flexible(
                        flex: (p.$2 * 1000 ~/ total).clamp(1, 1000),
                        child: Container(color: p.$3),
                      ),
                  Flexible(
                    flex:
                        (1000 -
                                parts.fold(0, (a, p) => a + p.$2) *
                                    1000 ~/
                                    total)
                            .clamp(0, 1000),
                    child: Container(color: track),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: 4,
          children: [
            for (final p in parts)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 10, height: 10, color: p.$3),
                  const SizedBox(width: 4),
                  Flexible(child: Text('${p.$1} ${formatBytes(p.$2)}')),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

/// Finds identical media: same size first, then a content fingerprint
/// (SHA-256 of the size plus the first and last megabyte).
class DuplicatesScreen extends ConsumerStatefulWidget {
  const DuplicatesScreen({super.key});

  static const path = '/duplicates';

  @override
  ConsumerState<DuplicatesScreen> createState() => _DuplicatesScreenState();
}

class _DuplicatesScreenState extends ConsumerState<DuplicatesScreen> {
  List<List<MediaItem>>? _groups;
  int _checked = 0;
  int _toCheck = 0;
  bool _running = false;
  bool _stop = false;

  Future<void> _scan(MediaLibrary library) async {
    setState(() {
      _running = true;
      _stop = false;
      _groups = null;
      _checked = 0;
    });
    final bySize = <int, List<MediaItem>>{};
    for (final item in library.all) {
      if (item.size <= 0) continue;
      (bySize[item.size] ??= []).add(item);
    }
    final candidates = bySize.values.where((l) => l.length > 1).toList();
    setState(() => _toCheck = candidates.fold(0, (a, l) => a + l.length));
    final source = ref.read(mediaSourceProvider);
    final groups = <List<MediaItem>>[];
    for (final same in candidates) {
      if (_stop || !mounted) break;
      final byPrint = <String, List<MediaItem>>{};
      for (final item in same) {
        if (_stop || !mounted) break;
        final print = await source.fingerprint(item);
        if (print != null) (byPrint[print] ??= []).add(item);
        if (mounted) setState(() => _checked++);
      }
      groups.addAll(byPrint.values.where((l) => l.length > 1));
    }
    groups.sort(
      (a, b) => (b.first.size * (b.length - 1)).compareTo(
        a.first.size * (a.length - 1),
      ),
    );
    if (!mounted) return;
    setState(() {
      _groups = groups;
      _running = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Find duplicates')),
      body: LibraryGate(
        subject: 'media',
        builder: (context, library) {
          // Drop files deleted since the scan.
          final groups = _groups
              ?.map(
                (g) => [
                  for (final i in g)
                    if (library.byUri.containsKey(i.uri)) i,
                ],
              )
              .where((g) => g.length > 1)
              .toList();
          final wasted = groups?.fold<int>(
            0,
            (a, g) => a + g.first.size * (g.length - 1),
          );
          if (_running) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LinearProgressIndicator(
                      value: _toCheck == 0 ? null : _checked / _toCheck,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text('Comparing files… $_checked of $_toCheck'),
                    const SizedBox(height: AppSpacing.md),
                    OutlinedButton(
                      onPressed: () => setState(() => _stop = true),
                      child: const Text('Stop'),
                    ),
                  ],
                ),
              ),
            );
          }
          if (groups == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.content_copy_rounded, size: 48),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Compare your ${library.all.length} videos, songs and '
                      'photos to find exact copies. Files are only read on '
                      'this phone.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    FilledButton.icon(
                      onPressed: () => _scan(library),
                      icon: const Icon(Icons.search_rounded),
                      label: const Text('Find duplicates'),
                    ),
                  ],
                ),
              ),
            );
          }
          if (groups.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('No duplicates found.'),
                  TextButton(
                    onPressed: () => _scan(library),
                    child: const Text('Check again'),
                  ),
                ],
              ),
            );
          }
          return ListView(
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(
                  '${groups.length} sets of identical files. Removing the '
                  'extra copies would free ${formatBytes(wasted!)}. '
                  'Android asks you to confirm each deletion.',
                  style: TextStyle(color: palette.textSecondary),
                ),
              ),
              for (final g in groups) _DuplicateGroup(group: g),
            ],
          );
        },
      ),
    );
  }
}

class _DuplicateGroup extends ConsumerWidget {
  const _DuplicateGroup({required this.group});

  final List<MediaItem> group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppPalette.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      child: Column(
        children: [
          ListTile(
            title: Text(
              '${group.length} copies · ${formatBytes(group.first.size)} each',
            ),
            trailing: TextButton(
              onPressed: () async {
                final ok = await showConfirmDialog(
                  context,
                  title: 'Delete ${group.length - 1} extra copies?',
                  message:
                      'Keeps "${group.first.folder}/${group.first.name}" and '
                      'permanently deletes the others.',
                  confirmLabel: 'Delete copies',
                  destructive: true,
                );
                if (ok && context.mounted) {
                  await deleteMedia(context, ref, group.sublist(1));
                }
              },
              child: const Text('Keep one'),
            ),
          ),
          for (final (i, item) in group.indexed)
            ListTile(
              dense: true,
              leading: ThumbBox(item: item, width: 40, height: 40),
              title: Text(
                item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                item.folder,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.textSecondary),
              ),
              onTap: () => openMedia(context, ref, group, i),
              onLongPress: () => showMediaActions(context, ref, group, i),
            ),
        ],
      ),
    );
  }
}
