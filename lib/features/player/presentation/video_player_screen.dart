import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../../core/logging/app_logger.dart';
import '../../library/domain/media_item.dart';
import '../application/audio_controller.dart';

const _platform = MethodChannel('mediapro/platform');

Future<void> _keepScreenOn(bool on) async {
  try {
    await _platform.invokeMethod<void>('keepScreenOn', {'on': on});
  } on Object {
    // Not fatal: the screen may just dim during playback.
  }
}

class VideoPlayerScreen extends ConsumerStatefulWidget {
  const VideoPlayerScreen({super.key, required this.request});

  final PlaybackRequest request;

  @override
  ConsumerState<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends ConsumerState<VideoPlayerScreen> {
  static const _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
  static const _seekStep = Duration(seconds: 10);

  VideoPlayerController? _controller;
  late int _index = widget.request.index;
  bool _controlsVisible = true;
  bool _fill = false;
  bool _failed = false;
  bool _advanced = false;
  double? _dragValue;
  Timer? _hideTimer;

  MediaItem get _item => widget.request.items[_index];

  @override
  void initState() {
    super.initState();
    // One thing plays at a time.
    unawaited(ref.read(audioControllerProvider.notifier).pause());
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    unawaited(_keepScreenOn(true));
    unawaited(_open(_index));
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    unawaited(_controller?.dispose());
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    unawaited(SystemChrome.setPreferredOrientations(const []));
    unawaited(_keepScreenOn(false));
    super.dispose();
  }

  Future<void> _open(int index) async {
    final old = _controller;
    old?.removeListener(_onTick);
    setState(() {
      _controller = null;
      _index = index;
      _failed = false;
      _advanced = false;
    });
    await old?.dispose();

    final item = widget.request.items[index];
    final controller = VideoPlayerController.contentUri(Uri.parse(item.uri));
    try {
      await controller.initialize();
    } on Object catch (e) {
      AppLogger.warning('Video', 'initialize failed: ${e.runtimeType}');
      await controller.dispose();
      if (mounted && _index == index) setState(() => _failed = true);
      return;
    }
    if (!mounted || _index != index) {
      await controller.dispose();
      return;
    }
    final size = controller.value.size;
    await SystemChrome.setPreferredOrientations(
      size.width > size.height
          ? const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]
          : const [DeviceOrientation.portraitUp],
    );
    controller.addListener(_onTick);
    setState(() => _controller = controller);
    await controller.play();
    _scheduleHide();
  }

  void _onTick() {
    final v = _controller?.value;
    if (v == null || !mounted) return;
    if (v.hasError && !_failed) {
      setState(() => _failed = true);
      return;
    }
    if (v.isCompleted && !_advanced) {
      _advanced = true;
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
    final target = c.value.position + delta;
    final end = c.value.duration;
    await c.seekTo(
      target < Duration.zero ? Duration.zero : (target > end ? end : target),
    );
    _scheduleHide();
  }

  Future<void> _pickSpeed() async {
    final c = _controller;
    if (c == null) return;
    final speed = await showModalBottomSheet<double>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final s in _speeds)
              ListTile(
                title: Text(s == 1.0 ? 'Normal' : '${s}x'),
                trailing: c.value.playbackSpeed == s
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.pop(context, s),
              ),
          ],
        ),
      ),
    );
    if (speed != null) await c.setPlaybackSpeed(speed);
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final hasPrev = _index > 0;
    final hasNext = _index < widget.request.items.length - 1;

    Widget video;
    if (_failed) {
      video = _Failure(
        name: _item.name,
        onNext: hasNext ? () => _open(_index + 1) : null,
      );
    } else if (c == null || !c.value.isInitialized) {
      video = const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    } else {
      final player = VideoPlayer(c);
      final ratio = c.value.aspectRatio;
      video = _fill
          ? SizedBox.expand(
              child: FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: c.value.size.width,
                  height: c.value.size.height,
                  child: player,
                ),
              ),
            )
          : Center(
              child: AspectRatio(aspectRatio: ratio, child: player),
            );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleControls,
        onDoubleTapDown: (d) {
          final half = MediaQuery.sizeOf(context).width / 2;
          unawaited(
            _seekBy(d.localPosition.dx < half ? -_seekStep : _seekStep),
          );
        },
        onDoubleTap: () {},
        child: Stack(
          fit: StackFit.expand,
          children: [
            video,
            AnimatedOpacity(
              opacity: _controlsVisible || _failed ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: IgnorePointer(
                ignoring: !_controlsVisible && !_failed,
                child: _Controls(
                  title: _item.displayTitle,
                  controller: _failed ? null : c,
                  fill: _fill,
                  dragValue: _dragValue,
                  onBack: () => Navigator.of(context).maybePop(),
                  onTogglePlay: _togglePlay,
                  onPrevious: hasPrev ? () => _open(_index - 1) : null,
                  onNext: hasNext ? () => _open(_index + 1) : null,
                  onRewind: () => _seekBy(-_seekStep),
                  onForward: () => _seekBy(_seekStep),
                  onSpeed: _pickSpeed,
                  onToggleFill: () => setState(() => _fill = !_fill),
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

class _Controls extends StatelessWidget {
  const _Controls({
    required this.title,
    required this.controller,
    required this.fill,
    required this.dragValue,
    required this.onBack,
    required this.onTogglePlay,
    required this.onPrevious,
    required this.onNext,
    required this.onRewind,
    required this.onForward,
    required this.onSpeed,
    required this.onToggleFill,
    required this.onDrag,
    required this.onDragEnd,
  });

  final String title;
  final VideoPlayerController? controller;
  final bool fill;
  final double? dragValue;
  final VoidCallback onBack;
  final VoidCallback onTogglePlay;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback onRewind;
  final VoidCallback onForward;
  final VoidCallback onSpeed;
  final VoidCallback onToggleFill;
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
                      style: Theme.of(
                        context,
                      ).textTheme.titleMedium?.copyWith(color: white),
                    ),
                  ),
                  if (ready) ...[
                    TextButton(
                      onPressed: onSpeed,
                      style: TextButton.styleFrom(foregroundColor: white),
                      child: Text('${value!.playbackSpeed}x'),
                    ),
                    IconButton(
                      tooltip: fill ? 'Fit to screen' : 'Fill screen',
                      onPressed: onToggleFill,
                      icon: Icon(
                        fill
                            ? Icons.fit_screen_rounded
                            : Icons.aspect_ratio_rounded,
                      ),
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
                      tooltip: 'Back 10 seconds',
                      iconSize: 32,
                      onPressed: onRewind,
                      icon: const Icon(Icons.replay_10_rounded),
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
                      tooltip: 'Forward 10 seconds',
                      iconSize: 32,
                      onPressed: onForward,
                      icon: const Icon(Icons.forward_10_rounded),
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
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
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
                          semanticFormatterCallback: (v) => formatDuration(
                            Duration(milliseconds: v.round()),
                          ),
                        ),
                      ),
                      Text(
                        formatDuration(value!.duration),
                        style: const TextStyle(color: white),
                      ),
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
  const _Failure({required this.name, required this.onNext});

  final String name;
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
              '$name may use a format this phone does not support, or the '
              'file is damaged or was moved.',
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
