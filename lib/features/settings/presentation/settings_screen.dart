import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/theme_presets.dart';
import '../../../core/permissions/permission_service.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_dialogs.dart';
import '../../../core/widgets/brand_mark.dart';
import '../../library/application/media_library.dart';
import '../domain/theme_settings.dart';
import 'preference_sections.dart';
import 'theme_controller.dart';

/// Settings (design.md §4.11). Only working controls are shown.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.xl,
        ),
        children: [
          const SectionHeader(title: 'Appearance'),
          const _ModeCard(),
          const SectionHeader(title: 'Theme'),
          const _PresetGrid(),
          const SizedBox(height: AppSpacing.sm + 4),
          const _ImageThemeCard(),
          const SectionHeader(title: 'Playback'),
          const PlaybackSettingsCard(),
          const SectionHeader(title: 'Library and files'),
          const LibrarySettingsCard(),
          const SectionHeader(title: 'Access'),
          const _AccessCard(),
          const SectionHeader(title: 'Privacy'),
          const PrivacySettingsCard(),
          const SizedBox(height: AppSpacing.sm),
          AppCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconBadge(
                  icon: Icons.cloud_off_outlined,
                  color: palette.success,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    'MediaPro works offline. It has no account, no ads and '
                    'no analytics, and it never uploads your files.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SectionHeader(title: 'Storage'),
          const StorageSettingsCard(),
          const SectionHeader(title: 'About'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                const VersionTile(),
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('Open-source licences'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: 'MediaPro',
                    applicationIcon: const Padding(
                      padding: EdgeInsets.all(AppSpacing.md),
                      child: BrandMark(size: 56),
                    ),
                  ),
                ),
                const ListTile(
                  leading: Icon(Icons.help_outline_rounded),
                  title: Text('Help and feedback'),
                  subtitle: Text(
                    'Report problems at github.com/oumatonny/MediaPro/issues',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeCard extends ConsumerWidget {
  const _ModeCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeControllerProvider.select((s) => s.mode));
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Mode', style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: AppSpacing.sm),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(
                value: ThemeMode.system,
                label: Text('System'),
                icon: Icon(Icons.brightness_auto_outlined),
              ),
              ButtonSegment(
                value: ThemeMode.light,
                label: Text('Light'),
                icon: Icon(Icons.light_mode_outlined),
              ),
              ButtonSegment(
                value: ThemeMode.dark,
                label: Text('Dark'),
                icon: Icon(Icons.dark_mode_outlined),
              ),
            ],
            selected: {mode},
            showSelectedIcon: false,
            onSelectionChanged: (s) =>
                ref.read(themeControllerProvider.notifier).setMode(s.first),
          ),
        ],
      ),
    );
  }
}

/// Grid of built-in themes, each previewed with its own colours and corners.
class _PresetGrid extends ConsumerWidget {
  const _PresetGrid();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(
      themeControllerProvider.select((s) => s.presetId),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 560 ? 5 : 3;
        const gap = AppSpacing.sm;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final preset in ThemePresets.all)
              SizedBox(
                width: width,
                child: _PresetSwatch(
                  preset: preset,
                  selected: preset.id == selected,
                  onTap: () => ref
                      .read(themeControllerProvider.notifier)
                      .setPreset(preset.id),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PresetSwatch extends StatelessWidget {
  const _PresetSwatch({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final ThemeSpec preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(preset.corners.card * 0.75);
    return Semantics(
      button: true,
      selected: selected,
      label: '${preset.name} theme',
      excludeSemantics: true,
      child: Material(
        color: preset.background,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? scheme.primary : preset.surfaceElevated,
            width: selected ? 2.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm + 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Miniature: a surface card with the accent colours.
                Container(
                  height: 38,
                  decoration: BoxDecoration(
                    color: preset.surface,
                    borderRadius: BorderRadius.circular(
                      preset.corners.button * 0.5,
                    ),
                  ),
                  padding: const EdgeInsets.all(6),
                  child: Row(
                    children: [
                      _Dot(preset.primary),
                      const SizedBox(width: 4),
                      _Dot(preset.secondary),
                      const Spacer(),
                      if (selected)
                        Icon(
                          Icons.check_circle,
                          size: 18,
                          color: scheme.primary,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  preset.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 16,
    height: 16,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// The user's own picture as a theme: choose, switch to, dim, remove.
class _ImageThemeCard extends ConsumerStatefulWidget {
  const _ImageThemeCard();

  @override
  ConsumerState<_ImageThemeCard> createState() => _ImageThemeCardState();
}

class _ImageThemeCardState extends ConsumerState<_ImageThemeCard> {
  bool _busy = false;

  Future<void> _choose() async {
    setState(() => _busy = true);
    final result = await ref.read(themeControllerProvider.notifier).pickImage();
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case ImageThemeResult.applied:
        showAppSnackBar(context, 'Theme created from your image.');
      case ImageThemeResult.failed:
        showAppSnackBar(
          context,
          "That image couldn't be used. Try a JPEG or PNG photo.",
        );
      case ImageThemeResult.cancelled:
        break;
    }
  }

  Future<void> _remove() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove image theme?',
      message:
          'Your picture will be removed from MediaPro. The original in your '
          'gallery is not affected.',
      confirmLabel: 'Remove',
    );
    if (confirmed) {
      await ref.read(themeControllerProvider.notifier).removeImage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final settings = ref.watch(themeControllerProvider);
    final image = settings.image;
    final controller = ref.read(themeControllerProvider.notifier);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (image == null)
                IconBadge(
                  icon: Icons.wallpaper_outlined,
                  color: theme.colorScheme.secondary,
                )
              else
                _ImageThumb(image: image, selected: settings.usesImage),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Your image', style: theme.textTheme.titleMedium),
                    Text(
                      image == null
                          ? 'Pick a photo. MediaPro uses it as the background '
                                'and matches the colours to it.'
                          : settings.usesImage
                          ? 'In use. Colours are taken from your picture.'
                          : 'Saved. Tap “Use image” to switch back to it.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (image != null && settings.usesImage) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                const Icon(Icons.brightness_6_outlined, size: 20),
                const SizedBox(width: AppSpacing.sm),
                Text('Dim', style: theme.textTheme.bodyMedium),
                Expanded(
                  child: Slider(
                    value: image.dim,
                    min: 0.2,
                    max: 0.85,
                    label: '${(image.dim * 100).round()}%',
                    semanticFormatterCallback: (v) =>
                        'Background dim ${(v * 100).round()} percent',
                    onChanged: controller.previewDim,
                    onChangeEnd: (_) => controller.saveDim(),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.sm + 4),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              FilledButton.icon(
                onPressed: _busy ? null : _choose,
                icon: _busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_photo_alternate_outlined),
                label: Text(image == null ? 'Choose image' : 'Change image'),
              ),
              if (image != null && !settings.usesImage)
                OutlinedButton(
                  onPressed: () => controller.setPreset(ThemePresets.customId),
                  child: const Text('Use image'),
                ),
              if (image != null)
                TextButton(onPressed: _remove, child: const Text('Remove')),
            ],
          ),
        ],
      ),
    );
  }
}

class _ImageThumb extends StatelessWidget {
  const _ImageThumb({required this.image, required this.selected});

  final ImageTheme image;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.chip),
        border: Border.all(
          color: selected
              ? Theme.of(context).colorScheme.primary
              : AppPalette.of(context).divider,
          width: selected ? 2.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.file(
        File(image.path),
        fit: BoxFit.cover,
        cacheWidth: 168,
        semanticLabel: 'Theme image',
        errorBuilder: (context, error, stack) =>
            const Icon(Icons.broken_image_outlined),
      ),
    );
  }
}

/// Current permission state with a way to grant or open Android settings.
class _AccessCard extends ConsumerStatefulWidget {
  const _AccessCard();

  @override
  ConsumerState<_AccessCard> createState() => _AccessCardState();
}

class _AccessCardState extends ConsumerState<_AccessCard> {
  // Refresh after the user returns from Android's settings screen.
  late final _lifecycle = AppLifecycleListener(
    onResume: () => ref.invalidate(accessStatusProvider),
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _handle(
    AccessStatus status,
    Future<AccessStatus> Function() request,
  ) async {
    final service = ref.read(permissionServiceProvider);
    if (status == AccessStatus.permanentlyDenied) {
      await service.openSystemSettings();
    } else {
      await request();
    }
    ref
      ..invalidate(accessStatusProvider)
      ..invalidate(mediaLibraryProvider);
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.read(permissionServiceProvider);
    final status = ref.watch(accessStatusProvider);

    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: status.when(
        loading: () => const Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: LinearProgressIndicator(),
        ),
        error: (e, st) => ListTile(
          leading: const Icon(Icons.error_outline),
          title: const Text('Could not read permission status'),
          trailing: TextButton(
            onPressed: service.openSystemSettings,
            child: const Text('Open settings'),
          ),
        ),
        data: (s) => Column(
          children: [
            _AccessRow(
              icon: Icons.perm_media_outlined,
              title: 'Photos, videos and music',
              status: s.media,
              onAction: () => _handle(s.media, service.requestMedia),
            ),
            _AccessRow(
              icon: Icons.notifications_none_rounded,
              title: 'Notifications',
              status: s.notifications,
              onAction: () =>
                  _handle(s.notifications, service.requestNotifications),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccessRow extends StatelessWidget {
  const _AccessRow({
    required this.icon,
    required this.title,
    required this.status,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final AccessStatus status;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final (label, color) = switch (status) {
      AccessStatus.granted => ('Allowed', palette.success),
      AccessStatus.partial => ('Partly allowed', palette.warning),
      AccessStatus.denied => ('Not allowed', palette.textSecondary),
      AccessStatus.permanentlyDenied => (
        'Blocked: change in Android settings',
        palette.warning,
      ),
    };
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(label, style: TextStyle(color: color)),
      trailing: status.isGranted
          ? Icon(Icons.check_circle, color: palette.success)
          : TextButton(
              onPressed: onAction,
              child: Text(
                status == AccessStatus.permanentlyDenied ? 'Settings' : 'Allow',
              ),
            ),
    );
  }
}
