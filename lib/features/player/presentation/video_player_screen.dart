import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/platform/platform_service.dart';
import '../../../core/storage/user_data.dart';
import '../../library/application/media_library.dart';
import '../../library/data/media_source.dart';
import '../../library/domain/media_item.dart';
import '../../settings/application/app_settings.dart';
import '../../vault/presentation/vault_session.dart';
import '../application/audio_controller.dart';

export '../../library/domain/media_item.dart' show PlaybackRequest;

enum _Aspect {
  fit('Fit'),
  fill('Fill'),
  stretch('Stretch'),
  wide('16:9'),
  classic('4:3');

  const _Aspect(this.label);
  final String label;
}

enum _Orientation {
  auto('Auto (match video)'),
  landscape('Landscape'),
  portrait('Portrait'),
  sensor('Rotate freely');

  const _Orientation(this.label);
  final String label;
}

enum _Gesture { none, seek, brightness, volume }

class VideoPlayerScreen extends ConsumerStatefulWidget {
  const VideoPlayerScreen({super.key, required this.request});

  final PlaybackRequest request;

  @override
  ConsumerState<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends ConsumerState<VideoPlayerScreen>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  late int _index = widget.request.index;
  bool _controlsVisible = true;
  bool _locked = false;
  bool _inPip = false;
  _Aspect _aspect = _Aspect.fit;
  _Orientation _orientation = _Orientation.auto;
  String? _failure;
  bool _advanced = false;
  double? _dragValue;
  Timer? _hideTimer;
  Timer? _saveTimer;
  String? _subtitleName;
  Duration? _resumedAt;

  // Swipe gestures.
  _Gesture _gesture = _Gesture.none;
  double _gestureStartX = 0;
  double _gestureStartY = 0;
  Duration _seekBase = Duration.zero;
  Duration _seekTarget = Duration.zero;
  double _level = 0;
  int _maxVolume = 15;

  final _subs = <StreamSubscription<Object?>>[];

  MediaItem get _item => widget.request.items[_index];
  bool get _secure => widget.request.secure;
  AppSettings get _settings => ref.read(appSettingsProvider);
  PlatformService get _platform => ref.read(platformServiceProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // One thing plays at a time.
    unawaited(ref.read(audioControllerProvider.notifier).pause());
    unawaited(
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
    );
    unawaited(_platform.keepScreenOn(true));
    _subs.add(
      _platform.pictureInPicture.listen((v) {
        if (mounted) setState(() => _inPip = v);
      }),
    );
    unawaited(_listenInterruptions());
    unawaited(_open(_index));
  }

  Future<void> _listenInterruptions() async {
    try {
      final session = await AudioSession.instance;
      // Headphones unplugged / Bluetooth disconnected: pause.
      _subs.add(
        session.becomingNoisyEventStream.listen((_) => _controller?.pause()),
      );
      // Phone calls and other apps taking audio focus.
      _subs.add(
        session.interruptionEventStream.listen((e) {
          if (e.begin) unawaited(_controller?.pause());
        }),
      );
    } on Object {
      // Not fatal: playback works without these events.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _savePosition();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _savePosition();
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_controller?.dispose());
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    unawaited(SystemChrome.setPreferredOrientations(const []));
    unawaited(_platform.keepScreenOn(false));
    unawaited(_platform.setBrightness(-1));
    super.dispose();
  }

  void _savePosition() {
    final c = _controller;
    if (c == null || _secure || _item.isNetwork || !c.value.isInitialized) {
      return;
    }
    if (!_settings.keepHistory) return;
    ref
        .read(userDataProvider.notifier)
        .saveWatch(_item.uri, c.value.position, c.value.duration);
  }

  Future<void> _open(int index) async {
    _savePosition();
    final old = _controller;
    old?.removeListener(_onTick);
    setState(() {
      _controller = null;
      _index = index;
      _failure = null;
      _advanced = false;
      _subtitleName = null;
      _resumedAt = null;
    });
    await old?.dispose();

    final item = widget.request.items[index];
    if (!_secure &&
        !item.isNetwork &&
        !await ref.read(mediaSourceProvider).exists(item)) {
      if (!mounted || _index != index) return;
      setState(
        () => _failure =
            '${item.name} was moved or deleted since the library was '
            'last updated.',
      );
      ref.invalidate(mediaLibraryProvider);
      return;
    }

    final controller = item.isNetwork
        ? VideoPlayerController.networkUrl(Uri.parse(item.uri))
        : VideoPlayerController.contentUri(Uri.parse(item.uri));
    try {
      await controller.initialize().timeout(const Duration(seconds: 30));
    } on Object catch (e) {
      AppLogger.warning('Video', 'initialize failed: ${e.runtimeType}');
      await controller.dispose();
      if (mounted && _index == index) {
        setState(
          () => _failure = item.isNetwork
              ? "The stream couldn't be opened. Check the address and your "
                    'connection, and that it is a direct video link.'
              : '${item.name} may use a format this phone does not support, '
                    'or the file is damaged.',
        );
      }
      return;
    }
    if (!mounted || _index != index) {
      await controller.dispose();
      return;
    }
    await _applyOrientation(controller.value.size);
    final speed = _settings.defaultSpeed;
    if (speed != 1.0) await controller.setPlaybackSpeed(speed);

    // Continue where the user left off.
    if (!_secure && !item.isNetwork && _settings.resumeVideos) {
      final saved = ref.read(userDataProvider).watchOf(item.uri);
      if (saved != null && saved.resumable) {
        await controller.seekTo(saved.position);
        _resumedAt = saved.position;
        Timer(const Duration(seconds: 6), () {
          if (mounted) setState(() => _resumedAt = null);
        });
      }
    }
    controller.addListener(_onTick);
    setState(() => _controller = controller);
    await controller.play();
    _scheduleHide();
    _saveTimer?.cancel();
    _saveTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _savePosition();
      if (_secure) ref.read(vaultSessionProvider.notifier).touch();
    });
  }

  Future<void> _applyOrientation(Size size) {
    const landscape = [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ];
    const portrait = [DeviceOrientation.portraitUp];
    return SystemChrome.setPreferredOrientations(switch (_orientation) {
      _Orientation.auto => size.width > size.height ? landscape : portrait,
      _Orientation.landscape => landscape,
      _Orientation.portrait => portrait,
      _Orientation.sensor => const [],
    });
  }

  void _onTick() {
    final c = _controller;
    final v = c?.value;
    if (v == null || !mounted) return;
    if (v.hasError && _failure == null) {
      setState(
        () => _failure = _secure
            ? 'Playback stopped.'
            : '${_item.name} could not be played.',
      );
      return;
    }
    if (v.isCompleted && !_advanced) {
      _advanced = true;
      if (!_secure && !_item.isNetwork && _settings.keepHistory) {
        // Finished: don't offer to resume at the end.
        ref
            .read(userDataProvider.notifier)
            .saveWatch(_item.uri, Duration.zero, v.duration);
      }
      if (_index < widget.request.items.length - 1) {
        unawaited(_open(_index + 1));
        return;
      }
      setState(() => _controlsVisible = true);
    }
    setState(() {});
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && (_controller?.value.isPlaying ?? false)) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHide();
  }

  Future<void> _togglePlay() async {
    final c = _controller;
    if (c == null) return;
    if (c.value.isPlaying) {
      await c.pause();
      _hideTimer?.cancel();
      _savePosition();
    } else {
      if (c.value.isCompleted) await c.seekTo(Duration.zero);
      _advanced = false;
      await c.play();
      _scheduleHide();
    }
  }

  Future<void> _seekBy(Duration delta) async {
    final c = _controller;
    if (c == null) return;
    await c.seekTo(_clamp(c.value.position + delta, c.value.duration));
    _scheduleHide();
  }

  Duration _clamp(Duration d, Duration end) =>
      d < Duration.zero ? Duration.zero : (d > end ? end : d);

  // ---- gestures --------------------------------------------------------

  void _onPanStart(DragStartDetails d) {
    if (!_settings.gestures || _locked || _controller == null) return;
    _gestureStartX = d.localPosition.dx;
    _gestureStartY = d.localPosition.dy;
    _gesture = _Gesture.none;
  }

  Future<void> _onPanUpdate(DragUpdateDetails d) async {
    final c = _controller;
    if (!_settings.gestures || _locked || c == null) return;
    final size = MediaQuery.sizeOf(context);
    final dx = d.localPosition.dx - _gestureStartX;
    final dy = d.localPosition.dy - _gestureStartY;
    if (_gesture == _Gesture.none) {
      if (dx.abs() < 12 && dy.abs() < 12) return;
      if (dx.abs() > dy.abs()) {
        _gesture = _Gesture.seek;
        _seekBase = c.value.position;
      } else if (_gestureStartX < size.width / 2) {
        _gesture = _Gesture.brightness;
        _level = await _platform.brightness();
      } else {
        _gesture = _Gesture.volume;
        final v = await _platform.volume();
        _maxVolume = v.max;
        _level = v.max == 0 ? 0 : v.current / v.max;
      }
    }
    switch (_gesture) {
      case _Gesture.seek:
        // A full-width swipe moves 90 seconds.
        final delta = Duration(milliseconds: (dx / size.width * 90000).round());
        setState(
          () => _seekTarget = _clamp(_seekBase + delta, c.value.duration),
        );
      case _Gesture.brightness || _Gesture.volume:
        final next = (_level - d.delta.dy / (size.height * 0.6)).clamp(
          0.0,
          1.0,
        );
        setState(() => _level = next);
        if (_gesture == _Gesture.brightness) {
          await _platform.setBrightness(next);
        } else {
          await _platform.setVolume((next * _maxVolume).round());
        }
      case _Gesture.none:
        break;
    }
  }

  Future<void> _onPanEnd(DragEndDetails _) async {
    if (_gesture == _Gesture.seek) await _controller?.seekTo(_seekTarget);
    setState(() => _gesture = _Gesture.none);
  }

  // ---- menus -----------------------------------------------------------

  Future<T?> _sheet<T>(List<Widget> Function(BuildContext) children) {
    _hideTimer?.cancel();
    return showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: children(context),
          ),
        ),
      ),
    );
  }

  Future<void> _pickSpeed() async {
    final c = _controller;
    if (c == null) return;
    final speed = await _sheet<double>(
      (context) => [
        for (final s in AppSettings.speeds)
          ListTile(
            title: Text(s == 1.0 ? 'Normal' : '${s}x'),
            trailing: c.value.playbackSpeed == s
                ? const Icon(Icons.check_rounded)
                : null,
            onTap: () => Navigator.pop(context, s),
          ),
      ],
    );
    if (speed != null) await c.setPlaybackSpeed(speed);
  }

  Future<void> _pickAudioTrack() async {
    final c = _controller;
    if (c == null) return;
    List<VideoAudioTrack> tracks;
    try {
      tracks = await c.getAudioTracks();
    } on Object {
      tracks = const [];
    }
    if (!mounted) return;
    if (tracks.length < 2) {
      _snack('This video has only one audio track.');
      return;
    }
    final id = await _sheet<String>(
      (context) => [
        for (final (i, t) in tracks.indexed)
          ListTile(
            title: Text(
              t.label ?? t.language?.toUpperCase() ?? 'Track ${i + 1}',
            ),
            subtitle: Text(
              [
                ?t.language,
                if (t.channelCount != null) '${t.channelCount} ch',
                ?t.codec,
              ].join(' · '),
            ),
            trailing: t.isSelected ? const Icon(Icons.check_rounded) : null,
            onTap: () => Navigator.pop(context, t.id),
          ),
      ],
    );
    if (id != null) await c.selectAudioTrack(id);
  }

  Future<void> _subtitles() async {
    final c = _controller;
    if (c == null) return;
    final action = await _sheet<String>(
      (context) => [
        ListTile(
          leading: const Icon(Icons.subtitles_outlined),
          title: Text(
            _subtitleName == null ? 'Load subtitles…' : 'Change subtitles…',
          ),
          subtitle: const Text('SRT or WebVTT file'),
          onTap: () => Navigator.pop(context, 'load'),
        ),
        if (_subtitleName != null) ...[
          ListTile(
            leading: const Icon(Icons.fast_rewind_rounded),
            title: const Text('Show subtitles earlier (−0.5 s)'),
            subtitle: Text('Offset ${_offsetLabel(c.value.captionOffset)}'),
            onTap: () => Navigator.pop(context, 'earlier'),
          ),
          ListTile(
            leading: const Icon(Icons.fast_forward_rounded),
            title: const Text('Show subtitles later (+0.5 s)'),
            onTap: () => Navigator.pop(context, 'later'),
          ),
          ListTile(
            leading: const Icon(Icons.subtitles_off_outlined),
            title: const Text('Turn subtitles off'),
            onTap: () => Navigator.pop(context, 'off'),
          ),
        ],
      ],
    );
    switch (action) {
      case 'load':
        await _loadSubtitles();
      case 'earlier':
        c.setCaptionOffset(
          c.value.captionOffset - const Duration(milliseconds: 500),
        );
      case 'later':
        c.setCaptionOffset(
          c.value.captionOffset + const Duration(milliseconds: 500),
        );
      case 'off':
        await c.setClosedCaptionFile(null);
        setState(() => _subtitleName = null);
    }
  }

  String _offsetLabel(Duration d) {
    final s = d.inMilliseconds / 1000;
    return '${s >= 0 ? '+' : ''}${s.toStringAsFixed(1)} s';
  }

  Future<void> _loadSubtitles() async {
    final c = _controller;
    if (c == null) return;
    final vault = ref.read(vaultSessionProvider.notifier);
    final picked = _secure
        ? await vault.whileExternal(MediaStoreSource.pickFile)
        : await MediaStoreSource.pickFile();
    if (picked == null) return;
    try {
      final text = await MediaStoreSource.readText(picked.uri);
      final lower = picked.name.toLowerCase();
      final ClosedCaptionFile file =
          lower.endsWith('.vtt') || text.trimLeft().startsWith('WEBVTT')
          ? WebVTTCaptionFile(text)
          : SubRipCaptionFile(text);
      if (file.captions.isEmpty) {
        _snack("That file doesn't contain subtitles MediaPro can read.");
        return;
      }
      await c.setClosedCaptionFile(Future.value(file));
      setState(() => _subtitleName = picked.name);
    } on Object {
      _snack("Couldn't read that subtitle file.");
    }
  }

  Future<void> _pickOrientation() async {
    final choice = await _sheet<_Orientation>(
      (context) => [
        for (final o in _Orientation.values)
          ListTile(
            title: Text(o.label),
            trailing: o == _orientation
                ? const Icon(Icons.check_rounded)
                : null,
            onTap: () => Navigator.pop(context, o),
          ),
      ],
    );
    if (choice == null) return;
    setState(() => _orientation = choice);
    await _applyOrientation(_controller?.value.size ?? Size.zero);
  }

  Future<void> _enterPip() async {
    final c = _controller;
    if (c == null) return;
    if (!await _platform.pipSupported()) {
      _snack('Picture-in-picture is not available on this phone.');
      return;
    }
    final size = c.value.size;
    final ok = await _platform.enterPip(
      size.width.round().clamp(1, 10000),
      size.height.round().clamp(1, 10000),
    );
    if (!ok) {
      _snack(
        'Picture-in-picture is turned off for MediaPro in Android settings.',
      );
    }
  }

  Future<void> _more() async {
    final action = await _sheet<String>(
      (context) => [
        ListTile(
          leading: const Icon(Icons.subtitles_outlined),
          title: const Text('Subtitles'),
          subtitle: Text(_subtitleName ?? 'Off'),
          onTap: () => Navigator.pop(context, 'subs'),
        ),
        ListTile(
          leading: const Icon(Icons.audiotrack_outlined),
          title: const Text('Audio track'),
          onTap: () => Navigator.pop(context, 'audio'),
        ),
        ListTile(
          leading: const Icon(Icons.screen_rotation_outlined),
          title: const Text('Orientation'),
          subtitle: Text(_orientation.label),
          onTap: () => Navigator.pop(context, 'orientation'),
        ),
        ListTile(
          leading: const Icon(Icons.speed_rounded),
          title: const Text('Playback speed'),
          subtitle: Text('${_controller?.value.playbackSpeed ?? 1}x'),
          onTap: () => Navigator.pop(context, 'speed'),
        ),
        if (!_secure)
          ListTile(
            leading: const Icon(Icons.picture_in_picture_alt_outlined),
            title: const Text('Picture-in-picture'),
            onTap: () => Navigator.pop(context, 'pip'),
          ),
      ],
    );
    switch (action) {
      case 'subs':
        await _subtitles();
      case 'audio':
        await _pickAudioTrack();
      case 'orientation':
        await _pickOrientation();
      case 'speed':
        await _pickSpeed();
      case 'pip':
        await _enterPip();
    }
    _scheduleHide();
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  // ---- build -----------------------------------------------------------

  Widget _video(VideoPlayerController c) {
    final size = c.value.size;
    if (size.width <= 0 || size.height <= 0) {
      // Audio-only file.
      return const Center(
        child: Icon(Icons.music_note_rounded, color: Colors.white54, size: 96),
      );
    }
    final player = VideoPlayer(c);
    Widget box(double ratio) => Center(
      child: AspectRatio(aspectRatio: ratio, child: player),
    );
    return switch (_aspect) {
      _Aspect.fit => box(c.value.aspectRatio),
      _Aspect.wide => box(16 / 9),
      _Aspect.classic => box(4 / 3),
      _Aspect.stretch => SizedBox.expand(child: player),
      _Aspect.fill => SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: player,
          ),
        ),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    if (_secure) {
      // Close the moment the vault locks.
      ref.listen(vaultSessionProvider.select((s) => s.state), (_, s) {
        if (s != VaultLockState.unlocked && mounted) {
          Navigator.of(context).pop();
        }
      });
    }
    final c = _controller;
    final hasPrev = _index > 0;
    final hasNext = _index < widget.request.items.length - 1;
    final ready = c != null && c.value.isInitialized && _failure == null;
    final seek = Duration(seconds: _settings.seekSeconds);
    final captionSize = ref.watch(
      appSettingsProvider.select((s) => s.subtitleSize),
    );

    Widget body;
    if (_failure != null) {
      body = _Failure(
        message: _failure!,
        onNext: hasNext ? () => _open(_index + 1) : null,
      );
    } else if (!ready) {
      body = const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    } else {
      body = _video(c);
    }

    final caption = ready ? c.value.caption.text : '';
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _locked
            ? () => setState(() => _controlsVisible = true)
            : _toggleControls,
        onDoubleTapDown: _locked
            ? null
            : (d) {
                final half = MediaQuery.sizeOf(context).width / 2;
                unawaited(_seekBy(d.localPosition.dx < half ? -seek : seek));
              },
        onDoubleTap: _locked ? null : () {},
        onPanStart: _onPanStart,
        onPanUpdate: (d) => unawaited(_onPanUpdate(d)),
        onPanEnd: (d) => unawaited(_onPanEnd(d)),
        child: Stack(
          fit: StackFit.expand,
          children: [
            body,
            if (caption.isNotEmpty)
              Positioned(
                left: 24,
                right: 24,
                bottom: _controlsVisible ? 96 : 32,
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(
                        caption,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: captionSize,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (_gesture != _Gesture.none)
              Center(
                child: _GestureHud(
                  gesture: _gesture,
                  level: _level,
                  seekTarget: _seekTarget,
                ),
              ),
            if (_resumedAt != null && ready && !_inPip)
              Positioned(
                left: 16,
                bottom: 96,
                child: Material(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Resumed at ${formatDuration(_resumedAt!)}',
                          style: const TextStyle(color: Colors.white),
                        ),
                        TextButton(
                          onPressed: () {
                            unawaited(c.seekTo(Duration.zero));
                            setState(() => _resumedAt = null);
                          },
                          child: const Text('Start over'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (!_inPip)
              AnimatedOpacity(
                opacity: _controlsVisible || _failure != null ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: IgnorePointer(
                  ignoring: !_controlsVisible && _failure == null,
                  child: _locked
                      ? _LockedOverlay(
                          onUnlock: () {
                            setState(() => _locked = false);
                            _scheduleHide();
                          },
                        )
                      : _Controls(
                          title: _item.displayTitle,
                          controller: ready ? c : null,
                          aspect: _aspect,
                          dragValue: _dragValue,
                          seek: seek,
                          onBack: () => Navigator.of(context).maybePop(),
                          onTogglePlay: _togglePlay,
                          onPrevious: hasPrev ? () => _open(_index - 1) : null,
                          onNext: hasNext ? () => _open(_index + 1) : null,
                          onRewind: () => _seekBy(-seek),
                          onForward: () => _seekBy(seek),
                          onSpeed: _pickSpeed,
                          onAspect: () => setState(
                            () => _aspect =
                                _Aspect.values[(_aspect.index + 1) %
                                    _Aspect.values.length],
                          ),
                          onLock: () => setState(() => _locked = true),
                          onMore: _more,
                          onDrag: (v) {
                            _hideTimer?.cancel();
                            setState(() => _dragValue = v);
                          },
                          onDragEnd: (v) async {
                            setState(() => _dragValue = null);
                            await c?.seekTo(Duration(milliseconds: v.round()));
                            _scheduleHide();
                          },
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _GestureHud extends StatelessWidget {
  const _GestureHud({
    required this.gesture,
    required this.level,
    required this.seekTarget,
  });

  final _Gesture gesture;
  final double level;
  final Duration seekTarget;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, String text) = switch (gesture) {
      _Gesture.seek => (Icons.swap_horiz_rounded, formatDuration(seekTarget)),
      _Gesture.brightness => (
        Icons.brightness_6_rounded,
        '${(level * 100).round()}%',
      ),
      _Gesture.volume => (Icons.volume_up_rounded, '${(level * 100).round()}%'),
      _Gesture.none => (Icons.circle, ''),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white),
            const SizedBox(width: 8),
            Text(
              text,
              style: const TextStyle(color: Colors.white, fontSize: 18),
            ),
          ],
        ),
      ),
    );
  }
}

class _LockedOverlay extends StatelessWidget {
  const _LockedOverlay({required this.onUnlock});

  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: IconButton.filledTonal(
            tooltip: 'Unlock controls',
            iconSize: 28,
            onPressed: onUnlock,
            icon: const Icon(Icons.lock_rounded),
          ),
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.title,
    required this.controller,
    required this.aspect,
    required this.dragValue,
    required this.seek,
    required this.onBack,
    required this.onTogglePlay,
    required this.onPrevious,
    required this.onNext,
    required this.onRewind,
    required this.onForward,
    required this.onSpeed,
    required this.onAspect,
    required this.onLock,
    required this.onMore,
    required this.onDrag,
    required this.onDragEnd,
  });

  final String title;
  final VideoPlayerController? controller;
  final _Aspect aspect;
  final double? dragValue;
  final Duration seek;
  final VoidCallback onBack;
  final VoidCallback onTogglePlay;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback onRewind;
  final VoidCallback onForward;
  final VoidCallback onSpeed;
  final VoidCallback onAspect;
  final VoidCallback onLock;
  final VoidCallback onMore;
  final ValueChanged<double> onDrag;
  final ValueChanged<double> onDragEnd;

  @override
  Widget build(BuildContext context) {
    final value = controller?.value;
    final ready = value?.isInitialized ?? false;
    final durationMs = ready ? value!.duration.inMilliseconds.toDouble() : 0.0;
    final positionMs =
        dragValue ??
        (ready
            ? value!.position.inMilliseconds.toDouble().clamp(0.0, durationMs)
            : 0.0);
    const white = Colors.white;
    final rewindIcon = switch (seek.inSeconds) {
      5 => Icons.replay_5_rounded,
      30 => Icons.replay_30_rounded,
      _ => Icons.replay_10_rounded,
    };
    final forwardIcon = switch (seek.inSeconds) {
      5 => Icons.forward_5_rounded,
      30 => Icons.forward_30_rounded,
      _ => Icons.forward_10_rounded,
    };

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xB3000000), Color(0x00000000), Color(0xB3000000)],
          stops: [0, 0.5, 1],
        ),
      ),
      child: SafeArea(
        child: IconTheme(
          data: const IconThemeData(color: white),
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Back',
                    onPressed: onBack,
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(color: white),
                    ),
                  ),
                  if (ready) ...[
                    TextButton(
                      onPressed: onSpeed,
                      style: TextButton.styleFrom(foregroundColor: white),
                      child: Text('${value!.playbackSpeed}x'),
                    ),
                    IconButton(
                      tooltip: 'Aspect: ${aspect.label}',
                      onPressed: onAspect,
                      icon: const Icon(Icons.aspect_ratio_rounded),
                    ),
                    IconButton(
                      tooltip: 'More options',
                      onPressed: onMore,
                      icon: const Icon(Icons.more_vert_rounded),
                    ),
                  ],
                ],
              ),
              const Spacer(),
              if (ready)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Previous video',
                      iconSize: 32,
                      onPressed: onPrevious,
                      icon: const Icon(Icons.skip_previous_rounded),
                    ),
                    IconButton(
                      tooltip: 'Back ${seek.inSeconds} seconds',
                      iconSize: 32,
                      onPressed: onRewind,
                      icon: Icon(rewindIcon),
                    ),
                    IconButton(
                      tooltip: value!.isPlaying ? 'Pause' : 'Play',
                      iconSize: 56,
                      onPressed: onTogglePlay,
                      icon: Icon(
                        value.isPlaying
                            ? Icons.pause_circle_filled_rounded
                            : Icons.play_circle_fill_rounded,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Forward ${seek.inSeconds} seconds',
                      iconSize: 32,
                      onPressed: onForward,
                      icon: Icon(forwardIcon),
                    ),
                    IconButton(
                      tooltip: 'Next video',
                      iconSize: 32,
                      onPressed: onNext,
                      icon: const Icon(Icons.skip_next_rounded),
                    ),
                  ],
                ),
              const Spacer(),
              if (ready)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Lock controls',
                        onPressed: onLock,
                        icon: const Icon(Icons.lock_open_rounded),
                      ),
                      Text(
                        formatDuration(
                          Duration(milliseconds: positionMs.round()),
                        ),
                        style: const TextStyle(color: white),
                      ),
                      Expanded(
                        child: Slider(
                          value: positionMs,
                          max: durationMs > 0 ? durationMs : 1,
                          onChanged: durationMs > 0 ? onDrag : null,
                          onChangeEnd: durationMs > 0 ? onDragEnd : null,
                          semanticFormatterCallback: (v) =>
                              formatDuration(Duration(milliseconds: v.round())),
                        ),
                      ),
                      Text(
                        formatDuration(value!.duration),
                        style: const TextStyle(color: white),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _Failure extends StatelessWidget {
  const _Failure({required this.message, required this.onNext});

  final String message;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: Colors.white70,
              size: 48,
            ),
            const SizedBox(height: 16),
            const Text(
              "This video can't be played",
              style: TextStyle(color: Colors.white, fontSize: 18),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
            if (onNext != null) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: onNext, child: const Text('Next video')),
            ],
          ],
        ),
      ),
    );
  }
}
