import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/storage/user_data.dart';
import '../../audio/presentation/music_library.dart';
import '../../files/data/saf_files.dart';
import '../../library/application/media_library.dart';
import '../../library/domain/media_item.dart';
import '../../library/presentation/media_actions.dart';
import '../../library/presentation/media_widgets.dart';
import '../../library/presentation/open_media.dart';

enum SearchFilter { all, videos, audio, images, folders, documents }

extension on SearchFilter {
  String get label => switch (this) {
    SearchFilter.all => 'All',
    SearchFilter.videos => 'Videos',
    SearchFilter.audio => 'Music',
    SearchFilter.images => 'Photos',
    SearchFilter.folders => 'Folders',
    SearchFilter.documents => 'Documents',
  };
}

/// Matches [query] against a media item's name, title, artist, album and
/// folder. Case-insensitive; every word must match.
bool matchesQuery(MediaItem item, String query) {
  final hay = [
    item.name,
    ?item.title,
    ?item.artist,
    ?item.album,
    item.folder,
  ].join(' ').toLowerCase();
  return query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .every(hay.contains);
}

/// Searches the media library, playlists, media folders and (for
/// documents) the folders the user opened in Files. The Private Vault is
/// never searched here.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  static const path = '/search';

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';
  SearchFilter _filter = SearchFilter.all;
  List<DocEntry>? _docs;
  bool _docsLoading = false;
  int _docsRun = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _changed(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      setState(() {
        _query = q.trim();
        _docs = null;
      });
      if (_filter == SearchFilter.documents) unawaited(_searchDocs());
    });
  }

  Future<void> _searchDocs() async {
    final q = _query;
    if (q.length < 2) return;
    final run = ++_docsRun;
    setState(() => _docsLoading = true);
    final files = ref.read(safFilesProvider);
    final out = <DocEntry>[];
    try {
      for (final root in await files.roots()) {
        out.addAll(await files.search(root, q));
        if (run != _docsRun) return;
      }
    } on FileOpException {
      // A folder whose access was removed is skipped.
    }
    if (!mounted || run != _docsRun) return;
    setState(() {
      _docs = out.where((e) => !e.isDir).toList();
      _docsLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(visibleLibraryProvider).value;
    final user = ref.watch(userDataProvider);
    final palette = AppPalette.of(context);
    final q = _query;

    final media = library == null || q.isEmpty
        ? const <MediaItem>[]
        : library.all.where((i) => matchesQuery(i, q)).toList();
    List<MediaItem> of(MediaKind k) => [
      for (final i in media)
        if (i.kind == k) i,
    ];
    final folders = library == null || q.isEmpty
        ? const <MediaFolder>[]
        : library.folders
              .where(
                (f) =>
                    f.name.toLowerCase().contains(q.toLowerCase()) ||
                    f.path.toLowerCase().contains(q.toLowerCase()),
              )
              .toList();
    final playlists = q.isEmpty
        ? const <Playlist>[]
        : user.playlists
              .where((p) => p.name.toLowerCase().contains(q.toLowerCase()))
              .toList();

    Widget section(String title, List<Widget> children, {int limit = 50}) {
      if (children.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Semantics(
              header: true,
              child: Text(
                '$title (${children.length})',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          ),
          ...children.take(_filter == SearchFilter.all ? 5 : limit),
        ],
      );
    }

    List<Widget> tiles(List<MediaItem> list) => [
      for (final (i, item) in list.indexed)
        switch (item.kind) {
          MediaKind.video => VideoTile(
            item: item,
            onTap: () => openMedia(context, ref, list, i),
            onLongPress: () => showMediaActions(context, ref, list, i),
          ),
          MediaKind.audio => AudioTile(
            item: item,
            favourite: user.favourites.contains(item.uri),
            onTap: () => openMedia(context, ref, list, i),
            onLongPress: () => showMediaActions(context, ref, list, i),
          ),
          MediaKind.image => ListTile(
            leading: ThumbBox(item: item, width: 48, height: 48),
            title: Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(item.folderName),
            onTap: () => openMedia(context, ref, list, i),
            onLongPress: () => showMediaActions(context, ref, list, i),
          ),
        },
    ];

    final showAll = _filter == SearchFilter.all;
    final results = <Widget>[
      if (showAll || _filter == SearchFilter.videos)
        section('Videos', tiles(of(MediaKind.video))),
      if (showAll || _filter == SearchFilter.audio) ...[
        section('Playlists', [
          for (final p in playlists)
            ListTile(
              leading: const Icon(Icons.queue_music_rounded),
              title: Text(p.name),
              subtitle: Text('${p.uris.length} songs'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PlaylistScreen(playlistId: p.id),
                ),
              ),
            ),
        ]),
        section('Music', tiles(of(MediaKind.audio))),
      ],
      if (showAll || _filter == SearchFilter.images)
        section('Photos', tiles(of(MediaKind.image))),
      if (showAll || _filter == SearchFilter.folders)
        section('Folders', [
          for (final f in folders)
            ListTile(
              leading: Icon(Icons.folder_rounded, color: palette.warning),
              title: Text(f.name),
              subtitle: Text(
                f.path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => context.push(AppRoutes.folder, extra: f),
            ),
        ]),
      if (_filter == SearchFilter.documents)
        section('In your opened folders', [
          for (final d in _docs ?? const <DocEntry>[])
            ListTile(
              leading: const Icon(Icons.insert_drive_file_outlined),
              title: Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(formatBytes(d.size)),
            ),
        ], limit: 300),
    ];
    final empty =
        q.isNotEmpty &&
        (_filter == SearchFilter.documents
            ? (_docs?.isEmpty ?? false)
            : media.isEmpty && folders.isEmpty && playlists.isEmpty);

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Search videos, music, photos, folders',
            border: InputBorder.none,
          ),
          onChanged: _changed,
        ),
        actions: [
          if (_controller.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear',
              icon: const Icon(Icons.close_rounded),
              onPressed: () {
                _controller.clear();
                _changed('');
              },
            ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
              children: [
                for (final f in SearchFilter.values)
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: ChoiceChip(
                      label: Text(f.label),
                      selected: _filter == f,
                      onSelected: (_) {
                        setState(() => _filter = f);
                        if (f == SearchFilter.documents && _docs == null) {
                          unawaited(_searchDocs());
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
          if (_docsLoading && _filter == SearchFilter.documents)
            const LinearProgressIndicator(),
          Expanded(
            child: q.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      child: Text(
                        _filter == SearchFilter.documents
                            ? 'Searches file names in the folders you opened '
                                  'in Files.'
                            : 'Search by name, title, artist, album or folder. '
                                  'The Private Vault is never included.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: palette.textSecondary),
                      ),
                    ),
                  )
                : empty
                ? Center(child: Text('Nothing found for "$q".'))
                : ListView(children: results),
          ),
        ],
      ),
    );
  }
}
