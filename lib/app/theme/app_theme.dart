import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_spacing.dart';
import 'theme_presets.dart';

/// Builds [ThemeData] for a [ThemeSpec] (a preset or the user's image theme).
///
/// Uses the Android system font (Roboto / OEM default) rather than bundling
/// a font file, to keep the APK small.
abstract final class AppTheme {
  /// [hasBackgroundImage] makes scaffolds and bars translucent so the user's
  /// picture shows through behind the content.
  static ThemeData dark(ThemeSpec spec, {bool hasBackgroundImage = false}) {
    final scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: spec.primary,
      onPrimary: _onColor(spec.primary),
      secondary: spec.secondary,
      onSecondary: _onColor(spec.secondary),
      // Selected segments, chips and tonal buttons: a dark tint of the
      // primary colour so light text on it stays readable (WCAG AA).
      secondaryContainer: Color.alphaBlend(
        spec.primary.withValues(alpha: 0.28),
        spec.surface,
      ),
      onSecondaryContainer: AppColors.textPrimary,
      primaryContainer: Color.alphaBlend(
        spec.primary.withValues(alpha: 0.35),
        spec.surface,
      ),
      onPrimaryContainer: AppColors.textPrimary,
      error: AppColors.danger,
      onError: Colors.white,
      surface: spec.surface,
      onSurface: AppColors.textPrimary,
      onSurfaceVariant: AppColors.textSecondary,
      surfaceContainerHighest: spec.surfaceElevated,
      outline: _divider(spec.surface, Colors.white),
      outlineVariant: _divider(spec.surface, Colors.white),
    );
    return _build(
      scheme: scheme,
      background: spec.background,
      corners: spec.corners,
      hasBackgroundImage: hasBackgroundImage,
      palette: AppPalette(
        surfaceElevated: spec.surfaceElevated,
        primaryBright: Color.lerp(spec.primary, Colors.white, 0.18)!,
        success: AppColors.success,
        warning: AppColors.warning,
        textSecondary: AppColors.textSecondary,
        divider: _divider(spec.surface, Colors.white),
      ),
    );
  }

  static ThemeData light(ThemeSpec spec, {bool hasBackgroundImage = false}) {
    final seeded = ColorScheme.fromSeed(
      seedColor: spec.primary,
      secondary: spec.secondary,
      brightness: Brightness.light,
      dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
    );
    final background = Color.alphaBlend(
      spec.primary.withValues(alpha: 0.04),
      const Color(0xFFF5F6FA),
    );
    final elevated = Color.alphaBlend(
      spec.primary.withValues(alpha: 0.08),
      const Color(0xFFF0F2F7),
    );
    const textSecondary = Color(0xFF4A5568);
    final divider = _divider(Colors.white, Colors.black);
    final scheme = seeded.copyWith(
      surface: Colors.white,
      onSurface: const Color(0xFF0B1220),
      onSurfaceVariant: textSecondary,
      surfaceContainerHighest: elevated,
      error: AppColors.lightDanger,
      outline: divider,
      outlineVariant: divider,
    );
    return _build(
      scheme: scheme,
      background: background,
      corners: spec.corners,
      hasBackgroundImage: hasBackgroundImage,
      palette: AppPalette(
        surfaceElevated: elevated,
        primaryBright: scheme.primary,
        success: AppColors.lightSuccess,
        warning: AppColors.lightWarning,
        textSecondary: textSecondary,
        divider: divider,
      ),
    );
  }

  /// White or black, whichever contrasts more with [c] (WCAG ratio).
  static Color _onColor(Color c) {
    final l = c.computeLuminance();
    final white = 1.05 / (l + 0.05);
    final black = (l + 0.05) / 0.05;
    return white >= black ? Colors.white : Colors.black;
  }

  static Color _divider(Color surface, Color toward) =>
      Color.lerp(surface, toward, 0.13)!;

  static ThemeData _build({
    required ColorScheme scheme,
    required Color background,
    required AppPalette palette,
    required CornerStyle corners,
    required bool hasBackgroundImage,
  }) {
    // With a background image, surfaces become translucent so the picture
    // shows through while text stays on a solid-enough backdrop.
    final scaffoldColor = hasBackgroundImage ? Colors.transparent : background;
    final cardColor = hasBackgroundImage
        ? scheme.surface.withValues(alpha: 0.78)
        : scheme.surface;
    final barColor = hasBackgroundImage
        ? scheme.surface.withValues(alpha: 0.88)
        : scheme.surface;

    final base = ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      colorScheme: scheme,
    );
    final text = base.textTheme.apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );
    final textTheme = text.copyWith(
      headlineSmall: text.headlineSmall?.copyWith(
        fontSize: 24,
        fontWeight: FontWeight.w600,
      ),
      titleLarge: text.titleLarge?.copyWith(
        fontSize: 22,
        fontWeight: FontWeight.w600,
      ),
      titleMedium: text.titleMedium?.copyWith(
        fontSize: 17,
        fontWeight: FontWeight.w600,
      ),
      bodyLarge: text.bodyLarge?.copyWith(fontSize: 16),
      bodyMedium: text.bodyMedium?.copyWith(fontSize: 14),
      bodySmall: text.bodySmall?.copyWith(
        fontSize: 12.5,
        color: palette.textSecondary,
      ),
      labelLarge: text.labelLarge?.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
    );

    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(corners.button),
    );
    const buttonMinSize = Size(64, AppSpacing.minTouchTarget);

    return base.copyWith(
      scaffoldBackgroundColor: scaffoldColor,
      canvasColor: background,
      textTheme: textTheme,
      extensions: [palette],
      dividerTheme: DividerThemeData(color: palette.divider, thickness: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldColor,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: cardColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(corners.card),
          side: BorderSide(color: palette.divider.withValues(alpha: 0.6)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: buttonMinSize,
          shape: buttonShape,
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonMinSize,
          shape: buttonShape,
          side: BorderSide(color: palette.divider),
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: buttonMinSize,
          shape: buttonShape,
          textStyle: textTheme.labelLarge,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: barColor,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primary.withValues(alpha: 0.18),
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelMedium?.copyWith(
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? scheme.primary : palette.textSecondary,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? scheme.primary : palette.textSecondary,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: barColor,
        indicatorColor: scheme.primary.withValues(alpha: 0.18),
        selectedIconTheme: IconThemeData(color: scheme.primary),
        unselectedIconTheme: IconThemeData(color: palette.textSecondary),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(corners.sheet),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(corners.sheet),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: palette.surfaceElevated,
        contentTextStyle: textTheme.bodyMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(corners.button),
        ),
      ),
      listTileTheme: ListTileThemeData(
        minTileHeight: AppSpacing.minTouchTarget + 8,
        iconColor: palette.textSecondary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(corners.button),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          minimumSize: buttonMinSize,
          side: BorderSide(color: palette.divider),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: scheme.primary,
        thumbColor: scheme.primary,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        },
      ),
    );
  }
}
