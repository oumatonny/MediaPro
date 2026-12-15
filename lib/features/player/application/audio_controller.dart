import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../../core/logging/app_logger.dart';
import '../../library/domain/media_item.dart';

enum LoopMode { off, all, one }

@immutable
class AudioState {
  const AudioState({
    this.queue = const [],
    this.index = 0,
    this.playing = false,
    this.buffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.repeat = LoopMode.off,
    this.error,
  });

  final List<MediaItem> queue;
  final int index;
  final bool playing;
  final bool buffering;
  final Duration position;
  final Duration duration;
  final LoopMode repeat;

  /// User-facing message when the current track can't be played.
  final String? error;

  MediaItem? get current =>
      index >= 0 && index < queue.length ? queue[index] : null;

  bool get hasNext => index < queue.length - 1 || repeat == LoopMode.all;

  AudioState copyWith({
    List<MediaItem>? queue,
    int? index,
    bool? playing,
    bool? buffering,
    Duration? position,
    Duration? duration,
    LoopMode? repeat,
    String? Function()? error,
  }) => AudioState(
    queue: queue ?? this.queue,
    index: index ?? this.index,
    playing: playing ?? this.playing,
    buffering: buffering ?? this.buffering,
    position: position ?? this.position,
    duration: duration ?? this.duration,
    repeat: repeat ?? this.repeat,
    error: error != null ? error() : this.error,
  );
}

/// Creates the platform player; replaceable in tests.
typedef PlayerFactory = VideoPlayerController Function(MediaItem item);

final playerFactoryProvider = Provider<PlayerFactory>(
  (ref) => (item) => VideoPlayerController.contentUri(
    Uri.parse(item.uri),
    // Music keeps playing while the app is in the background.
    videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true),
  ),
);

/// Music playback with a queue. Uses Android's Media3 player through
/// `video_player`, so no extra audio engine is bundled.
class AudioController extends Notifier<AudioState> {
  VideoPlayerController? _player;
  bool _advancing = false;

  @override
  AudioState build() {
    ref.onDispose(() => unawaited(_release()));
    return const AudioState();
  }

  Future<void> playQueue(List<MediaItem> items, int index) async {
    if (items.isEmpty) return;
    state = state.copyWith(queue: List.unmodifiable(items));
    await _load(index.clamp(0, items.length - 1));
  }

  Future<void> togglePlay() async {
    final player = _player;
    if (player == null) {
      if (state.current != null) await _load(state.index);
      return;
    }
    if (player.value.isPlaying) {
      await player.pause();
    } else {
      if (player.value.isCompleted) await player.seekTo(Duration.zero);
      await player.play();
    }
  }

  Future<void> pause() async => _player?.pause();

  Future<void> seek(Duration position) async {
    await _player?.seekTo(position);
    state = state.copyWith(position: position);
  }

  Future<void> next() async {
    if (state.queue.isEmpty) return;
    final last = state.index >= state.queue.length - 1;
    if (last && state.repeat != LoopMode.all) return;
    await _load(last ? 0 : state.index + 1);
  }

  /// Restarts the track if it has played a few seconds, else goes back.
  Future<void> previous() async {
    if (state.position > const Duration(seconds: 3) || state.index == 0) {
      await seek(Duration.zero);
      return;
    }
    await _load(state.index - 1);
  }

  Future<void> jumpTo(int index) => _load(index);

  void cycleRepeat() => state = state.copyWith(
    repeat: LoopMode.values[(state.repeat.index + 1) %
        LoopMode.values.length],
  );

  /// Stops playback and clears the queue (hides the mini player).
  Future<void> stop() async {
    await _release();
    state = AudioState(repeat: state.repeat);
  }

  Future<void> _load(int index) async {
    await _release();
    final item = state.queue[index];
    final player = ref.read(playerFactoryProvider)(item);
    _player = player;
    _advancing = false;
    state = state.copyWith(
      index: index,
      position: Duration.zero,
      duration: item.duration,
      playing: false,
      buffering: true,
      error: () => null,
    );
    try {
      await player.initialize();
    } on Object catch (e) {
      AppLogger.warning('Audio', 'initialize failed: ${e.runtimeType}');
      if (_player == player) {
        _player = null;
        state = state.copyWith(
          buffering: false,
          error: () => "This file can't be played.",
        );
      }
      await player.dispose();
      return;
    }
    if (_player != player) {
      // A newer track was requested while this one was loading.
      await player.dispose();
      return;
    }
    player.addListener(_onTick);
    await player.play();
  }

  void _onTick() {
    final player = _player;
    if (player == null) return;
    final v = player.value;
    if (v.hasError) {
      state = state.copyWith(
        playing: false,
        buffering: false,
        error: () => "This file can't be played.",
      );
      return;
    }
    state = state.copyWith(
      playing: v.isPlaying,
      buffering: v.isBuffering,
      position: v.position,
      duration: v.duration > Duration.zero ? v.duration : null,
    );
    if (v.isCompleted && !_advancing) {
      _advancing = true;
      unawaited(_onCompleted());
    }
  }

  Future<void> _onCompleted() async {
    if (state.repeat == LoopMode.one) {
      await _player?.seekTo(Duration.zero);
      await _player?.play();
      _advancing = false;
    } else if (state.hasNext) {
      await next();
    }
  }

  Future<void> _release() async {
    final player = _player;
    _player = null;
    if (player == null) return;
    player.removeListener(_onTick);
    await player.dispose();
  }
}

final audioControllerProvider = NotifierProvider<AudioController, AudioState>(
  AudioController.new,
);
