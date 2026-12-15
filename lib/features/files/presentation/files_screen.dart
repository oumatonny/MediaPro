import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/permissions/permission_service.dart';
import '../../../core/widgets/state_message.dart';
import '../../library/application/media_library.dart';
import '../../library/domain/media_item.dart';
import '../../library/presentation/media_actions.dart';
import '../../library/presentation/media_widgets.dart';
import '../../library/presentation/open_media.dart';
import 'device_files.dart';

enum _FilesTab { folders, photos, device }

/// Media grouped by folder, a photo grid, and the device file manager
/// (design.md §4.6).
///
/// Folders and Photos come from Android's media index. Device manages any
/// file inside folders the user opens through the Storage Access
/// Framework, plus storage tools.
class FilesScreen extends ConsumerStatefulWidget {
  const FilesScreen({super.key});

  @override
  ConsumerState<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends ConsumerState<FilesScreen> {
  _FilesTab _tab = _FilesTab.folders;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Files'),
        actions: [
          IconButton(
            tooltip: 'Search',
            onPressed: () => context.push(AppRoutes.search),
            icon: const Icon(Icons.search_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SegmentedButton<_FilesTab>(
              segments: const [
                ButtonSegment(
                  value: _FilesTab.folders,
                  label: Text('Folders'),
                  icon: Icon(Icons.folder_outlined),
                ),
                ButtonSegment(
                  value: _FilesTab.photos,
                  label: Text('Photos'),
                  icon: Icon(Icons.photo_library_outlined),
                ),
                ButtonSegment(
                  value: _FilesTab.device,
                  label: Text('Device'),
                  icon: Icon(Icons.sd_storage_outlined),
                ),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
          ),
          Expanded(
            child: _tab == _FilesTab.device
                ? const DeviceStorageView()
                : LibraryGate(
                    subject: _tab == _FilesTab.folders ? 'files' : 'photos',
                    builder: (context, library) => RefreshIndicator(
                      onRefresh: () => ref.refresh(mediaLibraryProvider.future),
                      child: _tab == _FilesTab.folders
                          ? _FolderList(library: library)
                          : _PhotoGrid(items: library.images, library: library),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _FolderList extends StatelessWidget {
  const _FolderList({required this.library});

  final MediaLibrary library;

  @override
  Widget build(BuildContext context) {
    final folders = library.folders;
    if (folders.isEmpty) {
      return ListView(
        children: const [
          SizedBox(height: 48),
          StateMessage(
            icon: Icons.folder_off_outlined,
            title: 'No media folders found',
            message:
                "Android hasn't indexed any videos, music or photos on this "
                'phone yet.',
          ),
        ],
      );
    }
    final palette = AppPalette.of(context);
    return ListView.builder(
      itemCount:
          folders.length + (library.access == AccessStatus.partial ? 1 : 0),
      itemBuilder: (context, i) {
        if (library.access == AccessStatus.partial) {
          if (i == 0) {
            return const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: PartialAccessBanner(),
            );
          }
          i--;
        }
        final folder = folders[i];
        final counts = [
          if (folder.count(MediaKind.video) > 0)
            '${folder.count(MediaKind.video)} videos',
          if (folder.count(MediaKind.audio) > 0)
            '${folder.count(MediaKind.audio)} songs',
          if (folder.count(MediaKind.image) > 0)
            '${folder.count(MediaKind.image)} photos',
        ].join(' · ');
        return ListTile(
          leading: Icon(
            folder.onSdCard ? Icons.sd_card_outlined : Icons.folder_rounded,
            color: palette.warning,
            size: 32,
          ),
          title: Text(
            folder.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            counts,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: palette.textSecondary),
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => context.push(AppRoutes.folder, extra: folder),
        );
      },
    );
  }
}

class _PhotoGrid extends ConsumerWidget {
  const _PhotoGrid({required this.items, required this.library});

  final List<MediaItem> items;
  final MediaLibrary library;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (items.isEmpty) {
      return ListView(
        children: const [
          SizedBox(height: 48),
          StateMessage(
            icon: Icons.photo_library_outlined,
            title: 'No photos found',
            message: 'Android has no photos indexed on this phone.',
          ),
        ],
      );
    }
    final sorted = sortAndFilter(items);
    return CustomScrollView(
      slivers: [
        if (library.access == AccessStatus.partial)
          const SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            sliver: SliverToBoxAdapter(child: PartialAccessBanner()),
          ),
        SliverPadding(
          padding: const EdgeInsets.all(AppSpacing.xs),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 130,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
            ),
            itemCount: sorted.length,
            itemBuilder: (context, i) => PhotoCell(
              item: sorted[i],
              onTap: () => openMedia(context, ref, sorted, i),
              onLongPress: () => showMediaActions(context, ref, sorted, i),
            ),
          ),
        ),
      ],
    );
  }
}

/// The media inside one folder.
class FolderScreen extends ConsumerStatefulWidget {
  const FolderScreen({super.key, required this.folder});

  final MediaFolder folder;

  @override
  ConsumerState<FolderScreen> createState() => _FolderScreenState();
}

class _FolderScreenState extends ConsumerState<FolderScreen> {
  MediaSort _sort = MediaSort.newest;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final folder = widget.folder;
    final items = sortAndFilter(folder.items, sort: _sort, query: _query);
    final palette = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(folder.name),
            Text(
              folder.path.isEmpty ? 'Storage root' : folder.path,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: palette.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          LibraryToolbar(
            hint: 'Search ${folder.items.length} files',
            onQuery: (q) => setState(() => _query = q),
            sort: _sort,
            onSort: (s) => setState(() => _sort = s),
          ),
          Expanded(
            child: items.isEmpty
                ? const Center(child: Text('Nothing matches your search.'))
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final item = items[i];
                      void open() => openMedia(context, ref, items, i);
                      void actions() =>
                          showMediaActions(context, ref, items, i);
                      return switch (item.kind) {
                        MediaKind.video => VideoTile(
                          item: item,
                          onTap: open,
                          onLongPress: actions,
                        ),
                        MediaKind.audio => AudioTile(
                          item: item,
                          onTap: open,
                          onLongPress: actions,
                        ),
                        MediaKind.image => ListTile(
                          onTap: open,
                          onLongPress: actions,
                          leading: ThumbBox(item: item, width: 56, height: 56),
                          title: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${formatBytes(item.size)} · '
                            '${formatDate(item.dateAdded)}',
                            style: TextStyle(color: palette.textSecondary),
                          ),
                        ),
                      };
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
