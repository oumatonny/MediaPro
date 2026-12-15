import 'dart:async';

import 'package:audio_service/audio_service.dart' as svc;
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' as ja;

import '../../../core/logging/app_logger.dart';
import '../../library/domain/media_item.dart';

enum RepeatSetting { off, all, one }

/// Snapshot of the music player.
@immutable
class EngineState {
  const EngineState({
    this.index,
    this.playing = false,
    this.buffering = false,
    this.position = Duration.zero,
    this.duration,
    this.completed = false,
    this.hasNext = false,
    this.hasPrevious = false,
    this.error,
  });

  final int? index;
  final bool playing;
  final bool buffering;
  final Duration position;
  final Duration? duration;
  final bool completed;
  final bool hasNext;
  final bool hasPrevious;
  final String? error;
}

/// Music playback backend. The app uses [MediaProAudioHandler]; tests use
/// a fake.
abstract class AudioEngine {
  Stream<EngineState> get states;

  Future<void> setQueue(
    List<MediaItem> items,
    int index, {
    bool autoplay = true,
  });
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> skipToIndex(int index);
  Future<void> next();
  Future<void> previous();
  Future<void> setRepeat(RepeatSetting mode);
  Future<void> setShuffle(bool enabled);
  Future<void> setSpeed(double speed);
  Future<void> stopPlayback();

  /// Android equalizer, or null if this device has none.
  ja.AndroidEqualizer? get equalizer;
}

/// just_audio for playback + audio_service for the media session,
/// foreground service, notification and lock-screen controls.
///
/// Audio focus: just_audio pauses for calls and other apps and resumes
/// after short interruptions. Unplugging headphones or disconnecting
/// Bluetooth audio ("becoming noisy") pauses playback.
class MediaProAudioHandler extends svc.BaseAudioHandler
    with svc.QueueHandler, svc.SeekHandler
    implements AudioEngine {
  MediaProAudioHandler() {
    _player = ja.AudioPlayer(
      audioPipeline: ja.AudioPipeline(androidAudioEffects: [_equalizer]),
    );
    _player.playbackEventStream.listen(
      (_) => _broadcast(),
      onError: (Object e, StackTrace s) {
        AppLogger.warning('Audio', 'playback error: ${e.runtimeType}');
        _error = "This file can't be played.";
        _broadcast();
      },
    );
    _player.playerStateStream.listen((_) => _broadcast());
    _player.currentIndexStream.listen((i) {
      _error = null;
      if (i != null && i < _items.length) mediaItem.add(_toService(_items[i]));
      _broadcast();
    });
    _positionTicker = _player
        .createPositionStream(
          minPeriod: const Duration(milliseconds: 250),
          maxPeriod: const Duration(milliseconds: 500),
        )
        .listen((_) => _broadcast());
    unawaited(_configureSession());
  }

  late final ja.AudioPlayer _player;
  final _equalizer = ja.AndroidEqualizer();
  final _states = StreamController<EngineState>.broadcast();
  List<MediaItem> _items = const [];
  String? _error;
  StreamSubscription<Duration>? _positionTicker;

  static Future<MediaProAudioHandler> start() => svc.AudioService.init(
    builder: MediaProAudioHandler.new,
    config: const svc.AudioServiceConfig(
      androidNotificationChannelId: 'com.mediapro.app.playback',
      androidNotificationChannelName: 'Music playback',
      androidNotificationChannelDescription: 'Controls for the song playing',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
      androidNotificationIcon: 'drawable/ic_launcher_monochrome',
    ),
  );

  Future<void> _configureSession() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    session.becomingNoisyEventStream.listen((_) => unawaited(pause()));
  }

  @override
  ja.AndroidEqualizer? get equalizer => _equalizer;

  @override
  Stream<EngineState> get states => _states.stream;

  svc.MediaItem _toService(MediaItem item) => svc.MediaItem(
    id: item.uri,
    title: item.displayTitle,
    artist: item.artist,
    album: item.album,
    duration: item.duration > Duration.zero ? item.duration : null,
    // Album art straight from the media store (Android 10+).
    artUri: Uri.parse(item.uri),
    extras: {'loadThumbnailUri': item.uri},
  );

  void _broadcast() {
    final s = _player.playerState;
    final processing = s.processingState;
    final completed = processing == ja.ProcessingState.completed;
    _states.add(
      EngineState(
        index: _player.currentIndex,
        playing: s.playing && !completed,
        buffering:
            processing == ja.ProcessingState.loading ||
            processing == ja.ProcessingState.buffering,
        position: _player.position,
        duration: _player.duration,
        completed: completed,
        hasNext: _player.hasNext,
        hasPrevious: _player.hasPrevious,
        error: _error,
      ),
    );
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          svc.MediaControl.skipToPrevious,
          if (s.playing) svc.MediaControl.pause else svc.MediaControl.play,
          svc.MediaControl.skipToNext,
          svc.MediaControl.stop,
        ],
        systemActions: const {
          svc.MediaAction.seek,
          svc.MediaAction.seekForward,
          svc.MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: switch (processing) {
          ja.ProcessingState.idle => svc.AudioProcessingState.idle,
          ja.ProcessingState.loading => svc.AudioProcessingState.loading,
          ja.ProcessingState.buffering => svc.AudioProcessingState.buffering,
          ja.ProcessingState.ready => svc.AudioProcessingState.ready,
          ja.ProcessingState.completed => svc.AudioProcessingState.completed,
        },
        playing: s.playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: _player.currentIndex,
      ),
    );
  }

  @override
  Future<void> setQueue(
    List<MediaItem> items,
    int index, {
    bool autoplay = true,
  }) async {
    _items = List.unmodifiable(items);
    _error = null;
    queue.add([for (final i in items) _toService(i)]);
    try {
      await _player.setAudioSources(
        [for (final i in items) ja.AudioSource.uri(Uri.parse(i.uri))],
        initialIndex: index,
        initialPosition: Duration.zero,
      );
      if (autoplay) unawaited(_player.play());
    } on Object catch (e) {
      AppLogger.warning('Audio', 'load failed: ${e.runtimeType}');
      _error = "This file can't be played.";
      _broadcast();
    }
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToIndex(int index) async {
    await _player.seek(Duration.zero, index: index);
    if (!_player.playing) unawaited(_player.play());
  }

  @override
  Future<void> skipToQueueItem(int index) => skipToIndex(index);

  @override
  Future<void> next() => _player.seekToNext();

  @override
  Future<void> skipToNext() => next();

  @override
  Future<void> previous() => _player.seekToPrevious();

  @override
  Future<void> skipToPrevious() => previous();

  @override
  Future<void> setRepeat(RepeatSetting mode) =>
      _player.setLoopMode(switch (mode) {
        RepeatSetting.off => ja.LoopMode.off,
        RepeatSetting.all => ja.LoopMode.all,
        RepeatSetting.one => ja.LoopMode.one,
      });

  @override
  Future<void> setShuffle(bool enabled) async {
    if (enabled) await _player.shuffle();
    await _player.setShuffleModeEnabled(enabled);
  }

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> stopPlayback() async {
    await _player.stop();
    _items = const [];
    queue.add(const []);
    mediaItem.add(null);
    _broadcast();
  }

  @override
  Future<void> stop() async {
    await stopPlayback();
    await super.stop();
  }

  Future<void> dispose() async {
    await _positionTicker?.cancel();
    await _player.dispose();
  }
}

/// Overridden in `main.dart` with the started handler.
final audioEngineProvider = Provider<AudioEngine>(
  (ref) => throw UnimplementedError('audioEngineProvider must be overridden'),
);
