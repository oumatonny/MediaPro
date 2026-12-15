import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../library/domain/media_item.dart';
import '../../library/presentation/media_widgets.dart';
import '../application/audio_controller.dart';

/// Full Now Playing screen for music.
class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  static const path = '/now-playing';

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final audio = ref.watch(audioControllerProvider);
    final controller = ref.read(audioControllerProvider.notifier);
    final item = audio.current;
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);

    if (item == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Nothing is playing.')),
      );
    }

    final durationMs = audio.duration.inMilliseconds.toDouble();
    final positionMs =
        _drag ??
        audio.position.inMilliseconds.toDouble().clamp(
          0.0,
          durationMs > 0 ? durationMs : 0.0,
        );

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          onPressed: () => context.pop(),
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
        ),
        title: const Text('Now playing'),
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final art = (constraints.maxWidth - AppSpacing.xl * 2).clamp(
              120.0,
              constraints.maxHeight * 0.42,
            );
            return ListView(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              children: [
                const SizedBox(height: AppSpacing.md),
                Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.card),
                    child: SizedBox.square(
                      dimension: art,
                      child: MediaThumbnail(
                        item: item,
                        size: 720,
                        iconSize: 72,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  item.displayTitle,
                  style: theme.textTheme.titleLarge,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  [
                    item.artist ?? 'Unknown artist',
                    ?item.album,
                  ].join(' · '),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: palette.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (audio.error != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    audio.error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                Slider(
                  value: positionMs,
                  max: durationMs > 0 ? durationMs : 1,
                  onChanged: durationMs > 0
                      ? (v) => setState(() => _drag = v)
                      : null,
                  onChangeEnd: (v) {
                    setState(() => _drag = null);
                    unawaited(
                      controller.seek(Duration(milliseconds: v.round())),
                    );
                  },
                  semanticFormatterCallback: (v) =>
                      formatDuration(Duration(milliseconds: v.round())),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      formatDuration(
                        Duration(milliseconds: positionMs.round()),
                      ),
                    ),
                    Text(formatDuration(audio.duration)),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      tooltip: switch (audio.repeat) {
                        LoopMode.off => 'Repeat: off',
                        LoopMode.all => 'Repeat: all',
                        LoopMode.one => 'Repeat: one',
                      },
                      onPressed: controller.cycleRepeat,
                      color: audio.repeat == LoopMode.off
                          ? null
                          : theme.colorScheme.primary,
                      icon: Icon(
                        audio.repeat == LoopMode.one
                            ? Icons.repeat_one_rounded
                            : Icons.repeat_rounded,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Previous',
                      iconSize: 36,
                      onPressed: controller.previous,
                      icon: const Icon(Icons.skip_previous_rounded),
                    ),
                    IconButton.filled(
                      tooltip: audio.playing ? 'Pause' : 'Play',
                      iconSize: 40,
                      onPressed: controller.togglePlay,
                      icon: Icon(
                        audio.playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next',
                      iconSize: 36,
                      onPressed: audio.hasNext ? controller.next : null,
                      icon: const Icon(Icons.skip_next_rounded),
                    ),
                    IconButton(
                      tooltip: 'Stop',
                      onPressed: () {
                        unawaited(controller.stop());
                        context.pop();
                      },
                      icon: const Icon(Icons.stop_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                Text('Up next', style: theme.textTheme.titleMedium),
                const SizedBox(height: AppSpacing.sm),
                for (var i = audio.index + 1;
                    i < audio.queue.length && i <= audio.index + 30;
                    i++)
                  AudioTile(
                    item: audio.queue[i],
                    onTap: () => controller.jumpTo(i),
                  ),
                if (audio.index >= audio.queue.length - 1)
                  Text(
                    'This is the last song in the queue.',
                    style: TextStyle(color: palette.textSecondary),
                  ),
                const SizedBox(height: AppSpacing.xl),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Compact player shown above the navigation bar while music is loaded.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audio = ref.watch(audioControllerProvider);
    final item = audio.current;
    if (item == null) return const SizedBox.shrink();
    final controller = ref.read(audioControllerProvider.notifier);
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final ms = audio.duration.inMilliseconds;
    final progress = ms > 0 ? audio.position.inMilliseconds / ms : 0.0;

    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: InkWell(
        onTap: () => context.push(NowPlayingScreen.path),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(
              value: progress.clamp(0.0, 1.0),
              minHeight: 2,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.sm,
                AppSpacing.xs,
                AppSpacing.xs,
                AppSpacing.xs,
              ),
              child: Row(
                children: [
                  ThumbBox(item: item, width: 44, height: 44),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall,
                        ),
                        Text(
                          audio.error ?? item.artist ?? 'Unknown artist',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: audio.error != null
                                ? theme.colorScheme.error
                                : palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: audio.playing ? 'Pause' : 'Play',
                    onPressed: controller.togglePlay,
                    icon: Icon(
                      audio.playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next',
                    onPressed: audio.hasNext ? controller.next : null,
                    icon: const Icon(Icons.skip_next_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
