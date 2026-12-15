import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/storage/user_data.dart';
import '../../../core/widgets/app_dialogs.dart';
import '../../../core/widgets/state_message.dart';
import '../../library/application/media_library.dart';
import '../../library/domain/media_item.dart';
import '../../library/presentation/media_actions.dart';
import '../../library/presentation/media_widgets.dart';
import '../../player/application/audio_controller.dart';

/// A named group of songs (album, artist or folder).
class SongGroup {
  SongGroup(this.name, this.songs, {this.subtitle});

  final String name;
  final String? subtitle;
  final List<MediaItem> songs;
}

List<SongGroup> groupSongs(
  List<MediaItem> songs,
  String Function(MediaItem) key, {
  String? Function(List<MediaItem>)? subtitle,
}) {
  final map = <String, List<MediaItem>>{};
  for (final s in songs) {
    (map[key(s)] ??= []).add(s);
  }
  final groups = [
    for (final e in map.entries)
      SongGroup(
        e.key,
        sortAndFilter(e.value, sort: MediaSort.name),
        subtitle: subtitle?.call(e.value),
      ),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return groups;
}

/// Music: Songs, Albums, Artists, Folders and Playlists.
class MusicLibraryView extends StatelessWidget {
  const MusicLibraryView({super.key, required this.library});

  final MediaLibrary library;

  @override
  Widget build(BuildContext context) {
    final songs = library.audio;
    return DefaultTabController(
      length: 5,
      child: Column(
        children: [
          const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Songs'),
              Tab(text: 'Albums'),
              Tab(text: 'Artists'),
              Tab(text: 'Folders'),
              Tab(text: 'Playlists'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _SongsTab(songs: songs),
                _GroupsTab(
                  icon: Icons.album_rounded,
                  groups: groupSongs(
                    songs,
                    (s) => s.album ?? 'Unknown album',
                    subtitle: (l) => l.first.artist,
                  ),
                ),
                _GroupsTab(
                  icon: Icons.person_rounded,
                  groups: groupSongs(
                    songs,
                    (s) => s.artist ?? 'Unknown artist',
                  ),
                ),
                _GroupsTab(
                  icon: Icons.folder_rounded,
                  groups: groupSongs(
                    songs,
                    (s) => s.folderName,
                    subtitle: (l) => l.first.folder,
                  ),
                ),
                _PlaylistsTab(library: library),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SongsTab extends ConsumerStatefulWidget {
  const _SongsTab({required this.songs});

  final List<MediaItem> songs;

  @override
  ConsumerState<_SongsTab> createState() => _SongsTabState();
}

class _SongsTabState extends ConsumerState<_SongsTab>
    with AutomaticKeepAliveClientMixin {
  MediaSort _sort = MediaSort.name;
  String _query = '';

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (widget.songs.isEmpty) {
      return const StateMessage(
        icon: Icons.library_music_outlined,
        title: 'No music found',
        message:
            'Android has no audio files indexed on this phone. Ringtones and '
            "notification sounds aren't listed.",
      );
    }
    final items = sortAndFilter(widget.songs, sort: _sort, query: _query);
    return Column(
      children: [
        LibraryToolbar(
          hint: 'Search ${widget.songs.length} songs',
          onQuery: (q) => setState(() => _query = q),
          sort: _sort,
          onSort: (s) => setState(() => _sort = s),
          sorts: const [
            MediaSort.name,
            MediaSort.newest,
            MediaSort.longest,
            MediaSort.largest,
          ],
          trailing: IconButton(
            tooltip: 'Shuffle all',
            onPressed: items.isEmpty
                ? null
                : () {
                    final c = ref.read(audioControllerProvider.notifier);
                    if (!ref.read(audioControllerProvider).shuffle) {
                      c.toggleShuffle();
                    }
                    playAll(ref, items);
                  },
            icon: const Icon(Icons.shuffle_rounded),
          ),
        ),
        Expanded(
          child: SongList(songs: items, empty: 'Nothing matches your search.'),
        ),
      ],
    );
  }
}

/// Songs with play-on-tap, current-track highlight and long-press actions.
class SongList extends ConsumerWidget {
  const SongList({
    super.key,
    required this.songs,
    this.empty = 'No songs.',
    this.header,
  });

  final List<MediaItem> songs;
  final String empty;
  final Widget? header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(audioControllerProvider.select((s) => s.current));
    final favourites = ref.watch(userDataProvider.select((d) => d.favourites));
    final extra = header == null ? 0 : 1;
    return RefreshIndicator(
      onRefresh: () => ref.refresh(mediaLibraryProvider.future),
      child: songs.isEmpty
          ? ListView(
              children: [
                ?header,
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(empty, textAlign: TextAlign.center),
                ),
              ],
            )
          : ListView.builder(
              itemCount: songs.length + extra,
              itemBuilder: (context, i) {
                if (header != null && i == 0) return header!;
                final index = i - extra;
                final song = songs[index];
                return GestureDetector(
                  onLongPress: () =>
                      showMediaActions(context, ref, songs, index),
                  child: AudioTile(
                    item: song,
                    playing: song == current,
                    favourite: favourites.contains(song.uri),
                    onTap: () => playAll(ref, songs, index: index),
                  ),
                );
              },
            ),
    );
  }
}

class _GroupsTab extends StatelessWidget {
  const _GroupsTab({required this.groups, required this.icon});

  final List<SongGroup> groups;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (groups.isEmpty) {
      return const Center(child: Text('No music found.'));
    }
    return ListView.builder(
      itemCount: groups.length,
      itemBuilder: (context, i) {
        final g = groups[i];
        return ListTile(
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.thumb),
            child: SizedBox.square(
              dimension: 48,
              child: MediaThumbnail(item: g.songs.first, size: 128),
            ),
          ),
          title: Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            [
              '${g.songs.length} song${g.songs.length == 1 ? '' : 's'}',
              ?g.subtitle,
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: palette.textSecondary),
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SongGroupScreen(group: g, icon: icon),
            ),
          ),
        );
      },
    );
  }
}

class SongGroupScreen extends ConsumerWidget {
  const SongGroupScreen({super.key, required this.group, required this.icon});

  final SongGroup group;
  final IconData icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        title: Text(group.name),
        actions: [
          IconButton(
            tooltip: 'Add all to playlist',
            onPressed: () => addToPlaylist(context, ref, [
              for (final s in group.songs) s.uri,
            ]),
            icon: const Icon(Icons.playlist_add_rounded),
          ),
        ],
      ),
      body: SongList(
        songs: group.songs,
        header: _PlayHeader(songs: group.songs),
      ),
    );
  }
}

class _PlayHeader extends ConsumerWidget {
  const _PlayHeader({required this.songs});

  final List<MediaItem> songs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total = songs.fold(Duration.zero, (d, s) => d + s.duration);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${songs.length} songs · ${formatDuration(total)}',
              style: TextStyle(color: AppPalette.of(context).textSecondary),
            ),
          ),
          OutlinedButton.icon(
            onPressed: songs.isEmpty
                ? null
                : () {
                    final c = ref.read(audioControllerProvider.notifier);
                    if (!ref.read(audioControllerProvider).shuffle) {
                      c.toggleShuffle();
                    }
                    playAll(ref, songs);
                  },
            icon: const Icon(Icons.shuffle_rounded),
            label: const Text('Shuffle'),
          ),
          const SizedBox(width: AppSpacing.sm),
          FilledButton.icon(
            onPressed: songs.isEmpty
                ? null
                : () {
                    if (ref.read(audioControllerProvider).shuffle) {
                      ref
                          .read(audioControllerProvider.notifier)
                          .toggleShuffle();
                    }
                    playAll(ref, songs);
                  },
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Play'),
          ),
        ],
      ),
    );
  }
}

class _PlaylistsTab extends ConsumerWidget {
  const _PlaylistsTab({required this.library});

  final MediaLibrary library;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(userDataProvider);
    List<MediaItem> resolve(Iterable<String> uris) => [
      for (final u in uris) ?library.byUri[u],
    ];
    final favourites = resolve(data.favourites);
    final recent = resolve(data.recentlyPlayed);
    return ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.favorite_rounded),
          title: const Text('Favourites'),
          subtitle: Text('${favourites.length} songs'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SongGroupScreen(
                group: SongGroup('Favourites', favourites),
                icon: Icons.favorite_rounded,
              ),
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.history_rounded),
          title: const Text('Recently played'),
          subtitle: Text('${recent.length} songs'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SongGroupScreen(
                group: SongGroup('Recently played', recent),
                icon: Icons.history_rounded,
              ),
            ),
          ),
        ),
        const Divider(),
        for (final p in data.playlists)
          ListTile(
            leading: const Icon(Icons.queue_music_rounded),
            title: Text(p.name),
            subtitle: Text('${p.uris.length} songs'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PlaylistScreen(playlistId: p.id),
              ),
            ),
          ),
        ListTile(
          leading: const Icon(Icons.add_rounded),
          title: const Text('New playlist'),
          onTap: () async {
            final name = await askName(context, title: 'New playlist');
            if (name != null) {
              ref.read(userDataProvider.notifier).createPlaylist(name);
            }
          },
        ),
      ],
    );
  }
}

/// One user playlist: play, reorder (drag), remove, rename, delete.
class PlaylistScreen extends ConsumerWidget {
  const PlaylistScreen({super.key, required this.playlistId});

  final String playlistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlist = ref.watch(
      userDataProvider.select(
        (d) => d.playlists.where((p) => p.id == playlistId).firstOrNull,
      ),
    );
    final library = ref.watch(visibleLibraryProvider).value;
    if (playlist == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This playlist was deleted.')),
      );
    }
    final user = ref.read(userDataProvider.notifier);
    final entries = [
      for (final (i, u) in playlist.uris.indexed) (i, library?.byUri[u]),
    ];
    final playable = [for (final e in entries) ?e.$2];
    final current = ref.watch(audioControllerProvider.select((s) => s.current));

    return Scaffold(
      appBar: AppBar(
        title: Text(playlist.name),
        actions: [
          IconButton(
            tooltip: 'Rename playlist',
            onPressed: () async {
              final name = await askName(
                context,
                title: 'Rename playlist',
                initial: playlist.name,
              );
              if (name != null) user.renamePlaylist(playlist.id, name);
            },
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: 'Delete playlist',
            onPressed: () async {
              final ok = await showConfirmDialog(
                context,
                title: 'Delete "${playlist.name}"?',
                message: 'The songs stay on your phone.',
                confirmLabel: 'Delete',
                destructive: true,
              );
              if (ok) {
                user.deletePlaylist(playlist.id);
                if (context.mounted) Navigator.of(context).pop();
              }
            },
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          _PlayHeader(songs: playable),
          Expanded(
            child: entries.isEmpty
                ? const StateMessage(
                    icon: Icons.queue_music_rounded,
                    title: 'This playlist is empty',
                    message: 'Long-press a song and choose "Add to playlist".',
                  )
                : ReorderableListView.builder(
                    itemCount: entries.length,
                    onReorderItem: (from, to) =>
                        user.reorderPlaylist(playlist.id, from, to),
                    itemBuilder: (context, i) {
                      final (index, song) = entries[i];
                      final remove = IconButton(
                        tooltip: 'Remove from playlist',
                        onPressed: () =>
                            user.removeFromPlaylist(playlist.id, index),
                        icon: const Icon(Icons.remove_circle_outline_rounded),
                      );
                      if (song == null) {
                        return ListTile(
                          key: ValueKey('missing-$index'),
                          leading: const Icon(Icons.music_off_rounded),
                          title: const Text('Song not found'),
                          subtitle: const Text(
                            'It was moved or deleted from the phone.',
                          ),
                          trailing: remove,
                        );
                      }
                      return ListTile(
                        key: ValueKey('${song.uri}-$index'),
                        selected: song == current,
                        leading: ThumbBox(item: song, width: 44, height: 44),
                        title: Text(
                          song.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(song.artist ?? 'Unknown artist'),
                        trailing: remove,
                        onTap: () => playAll(
                          ref,
                          playable,
                          index: playable.indexOf(song),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
