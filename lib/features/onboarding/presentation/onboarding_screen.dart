import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/permissions/permission_service.dart';
import '../../../core/storage/preferences.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/brand_mark.dart';

/// First launch (design.md §4.1): welcome, then a permission explanation
/// that triggers Android's own permission prompts. Android has no
/// install-time permission prompt, so this is where access is asked for.
/// Everything here can be skipped and granted later in Settings.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pages = PageController();
  bool _requesting = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _next() => _pages.nextPage(
    duration: AppDurations.medium,
    curve: Curves.easeOutCubic,
  );

  Future<void> _finish() async {
    await ref
        .read(preferencesProvider)
        .setBool(PrefKeys.onboardingComplete, true);
    if (mounted) context.go(AppRoutes.home);
  }

  Future<void> _allowAccess() async {
    setState(() => _requesting = true);
    final service = ref.read(permissionServiceProvider);
    try {
      await service.requestMedia();
      await service.requestNotifications();
    } finally {
      ref.invalidate(accessStatusProvider);
      if (mounted) setState(() => _requesting = false);
    }
    await _finish();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: PageView(
          controller: _pages,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            _WelcomePage(onContinue: _next),
            _AccessPage(
              requesting: _requesting,
              onAllow: _allowAccess,
              onSkip: _finish,
            ),
          ],
        ),
      ),
    );
  }
}

class _PageFrame extends StatelessWidget {
  const _PageFrame({required this.body, required this.actions});

  final Widget body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: SingleChildScrollView(child: body)),
              const SizedBox(height: AppSpacing.md),
              ...actions,
            ],
          ),
        ),
      ),
    );
  }
}

class _WelcomePage extends StatelessWidget {
  const _WelcomePage({required this.onContinue});

  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    return _PageFrame(
      body: Column(
        children: [
          const SizedBox(height: AppSpacing.xl),
          const BrandMark(size: 112),
          const SizedBox(height: AppSpacing.lg),
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Media'),
                TextSpan(
                  text: 'Pro',
                  style: TextStyle(color: theme.colorScheme.primary),
                ),
              ],
            ),
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Play. Manage. Secure.',
            style: theme.textTheme.titleMedium?.copyWith(
              color: palette.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          _FeatureRow(
            icon: Icons.play_circle_outline_rounded,
            color: theme.colorScheme.primary,
            title: 'Play',
            text: 'Watch videos and listen to music stored on your phone.',
          ),
          _FeatureRow(
            icon: Icons.folder_outlined,
            color: palette.warning,
            title: 'Manage',
            text: 'Browse, organise and share your files.',
          ),
          _FeatureRow(
            icon: Icons.shield_outlined,
            color: theme.colorScheme.secondary,
            title: 'Secure',
            text: 'Keep private files in an encrypted vault behind your PIN or fingerprint.',
          ),
        ],
      ),
      actions: [
        FilledButton(onPressed: onContinue, child: const Text('Get started')),
      ],
    );
  }
}

class _AccessPage extends StatelessWidget {
  const _AccessPage({
    required this.requesting,
    required this.onAllow,
    required this.onSkip,
  });

  final bool requesting;
  final VoidCallback onAllow;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    return _PageFrame(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: AppSpacing.lg),
          Semantics(
            header: true,
            child: Text('Allow access', style: theme.textTheme.headlineSmall),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'MediaPro needs your permission to show the media on this phone. '
            'Android will ask you to confirm each one.',
            style: theme.textTheme.bodyLarge?.copyWith(
              color: palette.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          _AccessCard(
            icon: Icons.perm_media_outlined,
            color: theme.colorScheme.primary,
            title: 'Photos, videos and music',
            text: 'To list and play the media stored on your phone.',
          ),
          const SizedBox(height: AppSpacing.sm + 4),
          _AccessCard(
            icon: Icons.notifications_none_rounded,
            color: palette.primaryBright,
            title: 'Notifications',
            text:
                'To show playback controls while music plays in the '
                'background.',
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'MediaPro works offline and never uploads your files. You can '
            'change these choices at any time in Settings.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: requesting ? null : onAllow,
          child: requesting
              ? const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : const Text('Allow access'),
        ),
        const SizedBox(height: AppSpacing.sm),
        TextButton(
          onPressed: requesting ? null : onSkip,
          child: const Text('Not now'),
        ),
      ],
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.text,
    this.bottomGap = AppSpacing.md,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String text;
  final double bottomGap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: bottomGap),
      child: Row(
        children: [
          IconBadge(icon: icon, color: color),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleMedium),
                Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppPalette.of(context).textSecondary,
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

class _AccessCard extends StatelessWidget {
  const _AccessCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: _FeatureRow(
        icon: icon,
        color: color,
        title: title,
        text: text,
        bottomGap: 0,
      ),
    );
  }
}
