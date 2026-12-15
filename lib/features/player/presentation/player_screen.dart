import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/permissions/permission_service.dart';
import '../../../core/storage/user_data.dart';
import '../../../core/widgets/app_dialogs.dart';
import '../../../core/widgets/state_message.dart';
import '../../audio/presentation/music_library.dart';
import '../../library/application/media_library.dart';
import '../../library/domain/media_item.dart';
import '../../library/presentation/media_actions.dart';
import '../../library/presentation/media_widgets.dart';
import '../../library/presentation/open_media.dart';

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
      appBar: AppBar(
        title: const Text('Player'),
        actions: [
          IconButton(
            tooltip: 'Search',
            onPressed: () => context.push(AppRoutes.search),
            icon: const Icon(Icons.search_rounded),
          ),
          IconButton(
            tooltip: 'Open network stream',
            onPressed: () => openNetworkStream(context),
            icon: const Icon(Icons.cast_connected_outlined),
          ),
        ],
      ),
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
              builder: (context, library) => tab == PlayerTab.videos
                  ? _VideoList(library: library)
                  : library.audio.isEmpty
                  ? const _Empty(video: false)
                  : MusicLibraryView(library: library),
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for an HTTPS address and plays it in the video player.
///
/// Only HTTPS is accepted so streams are encrypted in transit; nothing about
/// the address is stored or added to history.
Future<void> openNetworkStream(BuildContext context) async {
  final text = await askName(
    context,
    title: 'Open network stream',
    label: 'Video address (https://…)',
    action: 'Play',
    keyboard: TextInputType.url,
  );
  if (text == null || !context.mounted) return;
  final url = Uri.tryParse(text.trim());
  if (url == null || url.scheme != 'https' || url.host.isEmpty) {
    showAppSnackBar(
      context,
      'Enter a full https:// address. Plain http is not supported.',
    );
    return;
  }
  unawaited(
    context.push(
      AppRoutes.watch,
      extra: PlaybackRequest([MediaItem.network(url)], 0),
    ),
  );
}

class _Empty extends ConsumerWidget {
  const _Empty({required this.video});

  final bool video;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      onRefresh: () => ref.refresh(mediaLibraryProvider.future),
      child: ListView(
        children: [
          const SizedBox(height: 48),
          StateMessage(
            icon: video
                ? Icons.video_library_outlined
                : Icons.library_music_outlined,
            title: video ? 'No videos found' : 'No music found',
            message: video
                ? 'Android has no videos indexed on this phone. Videos '
                      "in folders with a .nomedia file aren't listed."
                : 'Android has no audio files indexed on this phone. '
                      "Ringtones and notification sounds aren't listed.",
          ),
        ],
      ),
    );
  }
}

class _VideoList extends ConsumerStatefulWidget {
  const _VideoList({required this.library});

  final MediaLibrary library;

  @override
  ConsumerState<_VideoList> createState() => _VideoListState();
}

class _VideoListState extends ConsumerState<_VideoList> {
  MediaSort _sort = MediaSort.newest;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final all = widget.library.videos;
    if (all.isEmpty) return const _Empty(video: true);
    final items = sortAndFilter(all, sort: _sort, query: _query);
    final history = ref.watch(userDataProvider.select((d) => d.watchHistory));
    final continuing = _query.isNotEmpty
        ? const <(MediaItem, double)>[]
        : [
            for (final w in history)
              if (w.resumable && widget.library.byUri.containsKey(w.uri))
                (
                  widget.library.byUri[w.uri]!,
                  w.duration.inMilliseconds == 0
                      ? 0.0
                      : w.position.inMilliseconds / w.duration.inMilliseconds,
                ),
          ].take(5).toList();
    final theme = Theme.of(context);

    return Column(
      children: [
        if (widget.library.access == AccessStatus.partial)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: PartialAccessBanner(),
          ),
        LibraryToolbar(
          hint: 'Search ${all.length} videos',
          onQuery: (q) => setState(() => _query = q),
          sort: _sort,
          onSort: (s) => setState(() => _sort = s),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref.refresh(mediaLibraryProvider.future),
            child: CustomScrollView(
              slivers: [
                if (continuing.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(
                        'Continue watching',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                  ),
                  SliverList.builder(
                    itemCount: continuing.length,
                    itemBuilder: (context, i) {
                      final (item, progress) = continuing[i];
                      final list = [for (final c in continuing) c.$1];
                      return VideoTile(
                        item: item,
                        progress: progress,
                        onTap: () => openMedia(context, ref, list, i),
                        onLongPress: () =>
                            showMediaActions(context, ref, list, i),
                      );
                    },
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(
                        'All videos',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                  ),
                ],
                if (items.isEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Text(
                        'Nothing matches your search.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                else
                  SliverList.builder(
                    itemCount: items.length,
                    itemBuilder: (context, i) => VideoTile(
                      item: items[i],
                      onTap: () => openMedia(context, ref, items, i),
                      onLongPress: () =>
                          showMediaActions(context, ref, items, i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
