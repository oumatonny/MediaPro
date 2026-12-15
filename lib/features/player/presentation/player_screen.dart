import 'package:flutter/material.dart';

import '../../../core/widgets/state_message.dart';

/// Media library hub: videos, music, playlists and queue (design.md §3).
///
/// The library is populated by media discovery (Phase 3); playback arrives in
/// Phases 4 and 5.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

enum _LibraryTab { videos, music }

class _PlayerScreenState extends State<PlayerScreen> {
  _LibraryTab _tab = _LibraryTab.videos;

  @override
  Widget build(BuildContext context) {
    final isVideos = _tab == _LibraryTab.videos;
    return Scaffold(
      appBar: AppBar(title: const Text('Player')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SegmentedButton<_LibraryTab>(
              segments: const [
                ButtonSegment(
                  value: _LibraryTab.videos,
                  label: Text('Videos'),
                  icon: Icon(Icons.movie_outlined),
                ),
                ButtonSegment(
                  value: _LibraryTab.music,
                  label: Text('Music'),
                  icon: Icon(Icons.music_note_outlined),
                ),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
          ),
          Expanded(
            child: StateMessage(
              icon: isVideos
                  ? Icons.video_library_outlined
                  : Icons.library_music_outlined,
              title: isVideos ? 'No videos found' : 'No music found',
              message: isVideos
                  ? 'Videos on this phone will be listed here once you allow '
                        'MediaPro to access your media.'
                  : 'Songs, albums and artists will be listed here once you '
                        'allow MediaPro to access your audio files.',
            ),
          ),
        ],
      ),
    );
  }
}
