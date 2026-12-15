import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/platform/platform_service.dart';
import '../../../core/storage/user_data.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_dialogs.dart';
import '../../library/application/media_library.dart';
import '../../library/data/media_source.dart';
import '../../library/domain/media_item.dart';
import '../application/app_settings.dart';

String _seconds(int s) =>
    s < 60 ? '$s seconds' : '${s ~/ 60} minute${s >= 120 ? 's' : ''}';

Future<T?> _choose<T>(
  BuildContext context, {
  required String title,
  required List<T> values,
  required T current,
  required String Function(T) label,
}) => showOptionsSheet<T>(
  context,
  title: title,
  options: [
    for (final v in values)
      SheetOption(
        value: v,
        label: label(v),
        icon: v == current
            ? Icons.radio_button_checked_rounded
            : Icons.radio_button_unchecked_rounded,
      ),
  ],
);

/// Video and music playback preferences.
class PlaybackSettingsCard extends ConsumerWidget {
  const PlaybackSettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appSettingsProvider);
    final c = ref.read(appSettingsProvider.notifier);
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.history_rounded),
            title: const Text('Continue where I left off'),
            subtitle: const Text('Offer to resume videos'),
            value: s.resumeVideos,
            onChanged: (v) => c.update(s.copyWith(resumeVideos: v)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.swipe_rounded),
            title: const Text('Gestures'),
            subtitle: const Text(
              'Swipe to seek; left side brightness, right side volume',
            ),
            value: s.gestures,
            onChanged: (v) => c.update(s.copyWith(gestures: v)),
          ),
          ListTile(
            leading: const Icon(Icons.speed_rounded),
            title: const Text('Default speed'),
            subtitle: Text('${s.defaultSpeed}x'),
            onTap: () async {
              final v = await _choose<double>(
                context,
                title: 'Default playback speed',
                values: AppSettings.speeds,
                current: s.defaultSpeed,
                label: (v) => '${v}x',
              );
              if (v != null) await c.update(s.copyWith(defaultSpeed: v));
            },
          ),
          ListTile(
            leading: const Icon(Icons.fast_forward_rounded),
            title: const Text('Skip step'),
            subtitle: Text('${s.seekSeconds} seconds'),
            onTap: () async {
              final v = await _choose<int>(
                context,
                title: 'Skip forward and back by',
                values: AppSettings.seekSteps,
                current: s.seekSeconds,
                label: (v) => '$v seconds',
              );
              if (v != null) await c.update(s.copyWith(seekSeconds: v));
            },
          ),
          ListTile(
            leading: const Icon(Icons.subtitles_outlined),
            title: const Text('Subtitle size'),
            subtitle: Slider(
              value: s.subtitleSize,
              min: 12,
              max: 32,
              divisions: 10,
              label: s.subtitleSize.round().toString(),
              onChanged: (v) => c.update(s.copyWith(subtitleSize: v)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Library and file manager preferences.
class LibrarySettingsCard extends ConsumerWidget {
  const LibrarySettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appSettingsProvider);
    final c = ref.read(appSettingsProvider.notifier);
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.music_off_outlined),
            title: const Text('Hide short audio'),
            subtitle: Text(
              s.minAudioSeconds == 0
                  ? 'Show all audio files'
                  : 'Hide audio shorter than ${_seconds(s.minAudioSeconds)}',
            ),
            onTap: () async {
              final v = await _choose<int>(
                context,
                title: 'Hide audio shorter than',
                values: AppSettings.minAudioChoices,
                current: s.minAudioSeconds,
                label: (v) => v == 0 ? 'Show everything' : _seconds(v),
              );
              if (v != null) await c.update(s.copyWith(minAudioSeconds: v));
            },
          ),
          SwitchListTile(
            secondary: const Icon(Icons.visibility_outlined),
            title: const Text('Show hidden files'),
            subtitle: const Text('Files and folders starting with "."'),
            value: s.showHidden,
            onChanged: (v) => c.update(s.copyWith(showHidden: v)),
          ),
        ],
      ),
    );
  }
}

/// History and Private Vault preferences.
class PrivacySettingsCard extends ConsumerWidget {
  const PrivacySettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appSettingsProvider);
    final c = ref.read(appSettingsProvider.notifier);
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.manage_history_rounded),
            title: const Text('Keep history'),
            subtitle: const Text('Recently played songs and video positions'),
            value: s.keepHistory,
            onChanged: (v) => c.update(s.copyWith(keepHistory: v)),
          ),
          ListTile(
            leading: const Icon(Icons.delete_sweep_outlined),
            title: const Text('Clear history'),
            onTap: () async {
              final ok = await showConfirmDialog(
                context,
                title: 'Clear history?',
                message:
                    'Forgets recently played songs and where you stopped '
                    'in videos. Playlists and favourites stay.',
                confirmLabel: 'Clear',
              );
              if (!ok) return;
              ref.read(userDataProvider.notifier).clearHistory();
              if (context.mounted) showAppSnackBar(context, 'History cleared.');
            },
          ),
          ListTile(
            leading: const Icon(Icons.lock_clock_outlined),
            title: const Text('Lock Private Vault after'),
            subtitle: Text(
              '${_seconds(s.vaultAutoLockSeconds)} without activity',
            ),
            onTap: () async {
              final v = await _choose<int>(
                context,
                title: 'Lock the vault after',
                values: AppSettings.autoLockChoices,
                current: s.vaultAutoLockSeconds,
                label: _seconds,
              );
              if (v != null) {
                await c.update(s.copyWith(vaultAutoLockSeconds: v));
              }
            },
          ),
        ],
      ),
    );
  }
}

/// Cache sizes with clear buttons.
class StorageSettingsCard extends ConsumerStatefulWidget {
  const StorageSettingsCard({super.key});

  @override
  ConsumerState<StorageSettingsCard> createState() =>
      _StorageSettingsCardState();
}

class _StorageSettingsCardState extends ConsumerState<StorageSettingsCard> {
  int? _appCache;

  @override
  void initState() {
    super.initState();
    unawaited(_measure());
  }

  Future<void> _measure() async {
    final size = await ref.read(platformServiceProvider).cacheSize();
    if (mounted) setState(() => _appCache = size);
  }

  @override
  Widget build(BuildContext context) {
    final cache = ref.watch(libraryCacheProvider);
    final palette = AppPalette.of(context);
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.storage_rounded),
            title: const Text('Library index'),
            subtitle: Text(
              '${formatBytes(cache.sizeBytes)} · lets the library open '
              'instantly',
              style: TextStyle(color: palette.textSecondary),
            ),
            trailing: TextButton(
              onPressed: () async {
                await cache.clear();
                ref.invalidate(mediaLibraryProvider);
                if (context.mounted) {
                  setState(() {});
                  showAppSnackBar(
                    context,
                    'Library index cleared; rescanning.',
                  );
                }
              },
              child: const Text('Clear'),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.image_outlined),
            title: const Text('Thumbnails in memory'),
            trailing: TextButton(
              onPressed: () {
                ref.read(thumbnailCacheProvider).clear();
                PaintingBinding.instance.imageCache.clear();
                showAppSnackBar(context, 'Thumbnails cleared.');
              },
              child: const Text('Clear'),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.cleaning_services_outlined),
            title: const Text('Temporary files'),
            subtitle: Text(
              _appCache == null ? 'Measuring…' : formatBytes(_appCache!),
              style: TextStyle(color: palette.textSecondary),
            ),
            trailing: TextButton(
              onPressed: _appCache == null || _appCache == 0
                  ? null
                  : () async {
                      await ref.read(platformServiceProvider).clearCache();
                      await _measure();
                    },
              child: const Text('Clear'),
            ),
          ),
        ],
      ),
    );
  }
}

/// App name and version from the installed package.
class VersionTile extends ConsumerWidget {
  const VersionTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder(
      future: ref.read(platformServiceProvider).appVersion(),
      builder: (context, snap) {
        final v = snap.data;
        return ListTile(
          leading: const Icon(Icons.info_outline_rounded),
          title: const Text('MediaPro'),
          subtitle: Text(
            v == null ? 'Version' : 'Version ${v.name} (${v.code})',
          ),
        );
      },
    );
  }
}
