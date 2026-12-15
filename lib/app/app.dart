import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/settings/domain/theme_settings.dart';
import '../features/settings/presentation/theme_controller.dart';
import 'router.dart';
import 'theme/app_theme.dart';

class MediaProApp extends ConsumerWidget {
  const MediaProApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(themeControllerProvider);
    final spec = settings.spec;
    final hasImage = settings.usesImage;

    return MaterialApp.router(
      title: 'MediaPro',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(spec, hasBackgroundImage: hasImage),
      darkTheme: AppTheme.dark(spec, hasBackgroundImage: hasImage),
      themeMode: settings.mode,
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => hasImage
          ? _ImageBackdrop(image: settings.image!, child: child!)
          : child!,
    );
  }
}

/// Paints the user's picture behind every screen, with a dim layer so text
/// stays readable. Scaffolds are transparent while an image theme is active.
class _ImageBackdrop extends StatelessWidget {
  const _ImageBackdrop({required this.image, required this.child});

  final ImageTheme image;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final media = MediaQuery.of(context);
    final dark = theme.brightness == Brightness.dark;
    // Decode at screen resolution only, to keep memory use low.
    final cacheWidth = (media.size.shortestSide * media.devicePixelRatio)
        .round()
        .clamp(480, 1440);

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: theme.canvasColor),
        ExcludeSemantics(
          child: Image.file(
            File(image.path),
            fit: BoxFit.cover,
            cacheWidth: cacheWidth,
            gaplessPlayback: true,
            errorBuilder: (context, error, stack) => const SizedBox.shrink(),
          ),
        ),
        ColoredBox(
          color: (dark ? Colors.black : Colors.white).withValues(
            alpha: image.dim,
          ),
        ),
        child,
      ],
    );
  }
}
