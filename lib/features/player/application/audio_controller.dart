import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/user_data.dart';
import '../../library/application/media_library.dart';
import '../../library/domain/media_item.dart';
import '../../settings/application/app_settings.dart';
import 'audio_engine.dart';

export 'audio_engine.dart' show RepeatSetting;

/// When the sleep timer stops playback.
@immutable
class SleepTimer {
  const SleepTimer.at(DateTime this.at) : endOfTrack = false;
  const SleepTimer.endOfTrack() : at = null, endOfTrack = true;

  final DateTime? at;
  final bool endOfTrack;
}

@immutable
class AudioState {
  const AudioState({
    this.queue = const [],
    this.index = 0,
    this.playing = false,
    this.buffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.repeat = RepeatSetting.off,
    this.shuffle = false,
    this.hasNext = false,
    this.sleep,
    this.error,
  });

  final List<MediaItem> queue;
  final int index;
  final bool playing;
  final bool buffering;
  final Duration position;
  final Duration duration;
  final RepeatSetting repeat;
  final bool shuffle;
  final bool hasNext;
  final SleepTimer? sleep;

  /// User-facing message when the current track can't be played.
  final String? error;

  MediaItem? get current =>
      index >= 0 && index < queue.length ? queue[index] : null;

  AudioState copyWith({
    List<MediaItem>? queue,
    int? index,
    bool? playing,
    bool? buffering,
    Duration? position,
    Duration? duration,
    RepeatSetting? repeat,
    bool? shuffle,
    bool? hasNext,
    SleepTimer? Function()? sleep,
    String? Function()? error,
  }) => AudioState(
    queue: queue ?? this.queue,
    index: index ?? this.index,
    playing: playing ?? this.playing,
    buffering: buffering ?? this.buffering,
    position: position ?? this.position,
    duration: duration ?? this.duration,
    repeat: repeat ?? this.repeat,
    shuffle: shuffle ?? this.shuffle,
    hasNext: hasNext ?? this.hasNext,
    sleep: sleep != null ? sleep() : this.sleep,
    error: error != null ? error() : this.error,
  );
}

/// Music playback state for the UI: queue, favourites/history updates,
/// sleep timer. Playback itself runs in [AudioEngine].
class AudioController extends Notifier<AudioState> {
  StreamSubscription<EngineState>? _sub;
  Timer? _sleepTimer;
  bool _restored = false;

  AudioEngine get _engine => ref.read(audioEngineProvider);

  @override
  AudioState build() {
    _sub = _engine.states.listen(_onEngine);
    ref.onDispose(() {
      unawaited(_sub?.cancel());
      _sleepTimer?.cancel();
    });
    // Restore the last queue (paused) once the library is known.
    ref.listen(mediaLibraryProvider, (_, next) {
      final lib = next.value;
      if (lib != null) _restore(lib);
    });
    return const AudioState();
  }

  void _restore(MediaLibrary library) {
    if (_restored || state.queue.isNotEmpty) return;
    _restored = true;
    final saved = ref.read(userDataProvider).queue;
    final items = [for (final uri in saved.uris) ?library.byUri[uri]];
    if (items.isEmpty) return;
    final index = saved.index.clamp(0, items.length - 1);
    state = state.copyWith(queue: items, index: index);
    unawaited(_engine.setQueue(items, index, autoplay: false));
  }

  void _onEngine(EngineState e) {
    final previousIndex = state.index;
    final index = e.index ?? state.index;
    state = state.copyWith(
      index: index,
      playing: e.playing,
      buffering: e.buffering,
      position: e.position,
      duration: e.duration ?? state.current?.duration ?? Duration.zero,
      hasNext: e.hasNext,
      error: () => e.error,
    );
    if (index != previousIndex) {
      _trackChanged();
      if (state.sleep?.endOfTrack ?? false) {
        // The previous track ended: honour "stop at end of track".
        unawaited(_engine.pause());
        state = state.copyWith(sleep: () => null);
      }
    }
    if (e.completed && (state.sleep?.endOfTrack ?? false)) {
      state = state.copyWith(sleep: () => null);
    }
  }

  void _trackChanged() {
    final item = state.current;
    if (item == null) return;
    final user = ref.read(userDataProvider.notifier);
    if (ref.read(appSettingsProvider).keepHistory) user.markPlayed(item.uri);
    user.saveQueue([for (final i in state.queue) i.uri], state.index);
  }

  Future<void> playQueue(List<MediaItem> items, int index) async {
    if (items.isEmpty) return;
    _restored = true;
    final i = index.clamp(0, items.length - 1);
    state = state.copyWith(
      queue: List.unmodifiable(items),
      index: i,
      position: Duration.zero,
      duration: items[i].duration,
      error: () => null,
    );
    _trackChanged();
    await _engine.setQueue(items, i);
  }

  Future<void> togglePlay() async {
    if (state.current == null) return;
    if (state.playing) {
      await _engine.pause();
    } else {
      await _engine.play();
    }
  }

  Future<void> pause() => _engine.pause();

  Future<void> seek(Duration position) async {
    state = state.copyWith(position: position);
    await _engine.seek(position);
  }

  Future<void> next() => _engine.next();

  /// Restarts the track if it has played a few seconds, else goes back.
  Future<void> previous() async {
    if (state.position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
    } else {
      await _engine.previous();
    }
  }

  Future<void> jumpTo(int index) => _engine.skipToIndex(index);

  void cycleRepeat() {
    final next = RepeatSetting
        .values[(state.repeat.index + 1) % RepeatSetting.values.length];
    state = state.copyWith(repeat: next);
    unawaited(_engine.setRepeat(next));
  }

  void toggleShuffle() {
    state = state.copyWith(shuffle: !state.shuffle);
    unawaited(_engine.setShuffle(state.shuffle));
  }

  /// Stops playback after [after], or at the end of the current track when
  /// [after] is null. Pass `cancel: true` to turn the timer off.
  void setSleepTimer(Duration? after, {bool cancel = false}) {
    _sleepTimer?.cancel();
    if (cancel) {
      state = state.copyWith(sleep: () => null);
      return;
    }
    if (after == null) {
      state = state.copyWith(sleep: () => const SleepTimer.endOfTrack());
      return;
    }
    state = state.copyWith(
      sleep: () => SleepTimer.at(DateTime.now().add(after)),
    );
    _sleepTimer = Timer(after, () {
      unawaited(_engine.pause());
      state = state.copyWith(sleep: () => null);
    });
  }

  /// Stops playback and clears the queue (hides the mini player).
  Future<void> stop() async {
    _sleepTimer?.cancel();
    await _engine.stopPlayback();
    ref.read(userDataProvider.notifier).saveQueue(const [], 0);
    state = AudioState(repeat: state.repeat, shuffle: state.shuffle);
  }
}

final audioControllerProvider = NotifierProvider<AudioController, AudioState>(
  AudioController.new,
);
