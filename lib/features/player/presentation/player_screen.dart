import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/permissions/permission_service.dart';
import '../../../core/widgets/state_message.dart';
import '../../library/application/media_library.dart';
import '../../library/domain/media_item.dart';
import '../../library/presentation/media_widgets.dart';
import '../../library/presentation/open_media.dart';
import '../application/audio_controller.dart';

enum PlayerTab { videos, music }

/// Which Player segment is showing; Home's quick tiles set it.
class PlayerTabController extends Notifier<PlayerTab> {
  @override
  PlayerTab build() => PlayerTab.videos;

  void show(PlayerTab tab) => state = tab;
}

final playerTabProvider = NotifierProvider<PlayerTabController, PlayerTab>(
  PlayerTabController.new,
);

/// Videos and music on this phone (design.md §3).
class PlayerScreen extends ConsumerWidget {
  const PlayerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(playerTabProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Player')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SegmentedButton<PlayerTab>(
              segments: const [
                ButtonSegment(
                  value: PlayerTab.videos,
                  label: Text('Videos'),
                  icon: Icon(Icons.movie_outlined),
                ),
                ButtonSegment(
                  value: PlayerTab.music,
                  label: Text('Music'),
                  icon: Icon(Icons.music_note_outlined),
                ),
              ],
              selected: {tab},
              onSelectionChanged: (s) =>
                  ref.read(playerTabProvider.notifier).show(s.first),
            ),
          ),
          Expanded(
            child: LibraryGate(
              subject: tab == PlayerTab.videos ? 'videos' : 'music',
              builder: (context, library) => _MediaList(
                key: ValueKey(tab),
                kind: tab == PlayerTab.videos
                    ? MediaKind.video
                    : MediaKind.audio,
                library: library,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MediaList extends ConsumerStatefulWidget {
  const _MediaList({super.key, required this.kind, required this.library});

  final MediaKind kind;
  final MediaLibrary library;

  @override
  ConsumerState<_MediaList> createState() => _MediaListState();
}

class _MediaListState extends ConsumerState<_MediaList> {
  MediaSort _sort = MediaSort.newest;
  String _query = '';

  bool get _isVideo => widget.kind == MediaKind.video;

  @override
  Widget build(BuildContext context) {
    final all = widget.library.of(widget.kind);
    final items = sortAndFilter(all, sort: _sort, query: _query);
    final current = _isVideo
        ? null
        : ref.watch(audioControllerProvider.select((s) => s.current));

    if (all.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => ref.refresh(mediaLibraryProvider.future),
        child: ListView(
          children: [
            const SizedBox(height: 48),
            StateMessage(
              icon: _isVideo
                  ? Icons.video_library_outlined
                  : Icons.library_music_outlined,
              title: _isVideo ? 'No videos found' : 'No music found',
              message: _isVideo
                  ? 'Android has no videos indexed on this phone. Videos '
                        "in folders with a .nomedia file aren't listed."
                  : 'Android has no audio files indexed on this phone. '
                        "Ringtones and notification sounds aren't listed.",
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        if (widget.library.access == AccessStatus.partial)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: PartialAccessBanner(),
          ),
        LibraryToolbar(
          hint: _isVideo
              ? 'Search ${all.length} videos'
              : 'Search ${all.length} songs',
          onQuery: (q) => setState(() => _query = q),
          sort: _sort,
          onSort: (s) => setState(() => _sort = s),
          sorts: _isVideo
              ? MediaSort.values
              : const [
                  MediaSort.newest,
                  MediaSort.name,
                  MediaSort.longest,
                  MediaSort.largest,
                ],
          trailing: _isVideo
              ? null
              : IconButton(
                  tooltip: 'Play all',
                  onPressed: items.isEmpty
                      ? null
                      : () => unawaited(
                          ref
                              .read(audioControllerProvider.notifier)
                              .playQueue(items, 0),
                        ),
                  icon: const Icon(Icons.play_circle_outline_rounded),
                ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref.refresh(mediaLibraryProvider.future),
            child: items.isEmpty
                ? ListView(
                    children: const [
                      Padding(
                        padding: EdgeInsets.all(32),
                        child: Text(
                          'Nothing matches your search.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, i) => _isVideo
                        ? VideoTile(
                            item: items[i],
                            onTap: () => openMedia(context, ref, items, i),
                          )
                        : AudioTile(
                            item: items[i],
                            playing: items[i] == current,
                            onTap: () => openMedia(context, ref, items, i),
                          ),
                  ),
          ),
        ),
      ],
    );
  }
}
