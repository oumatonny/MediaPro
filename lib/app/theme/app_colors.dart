import 'package:flutter/material.dart';

/// Brand colour tokens from `design.md` §2 (the default "Midnight Blue"
/// theme). Other themes are defined in `theme_presets.dart`.
///
/// Widgets should read colours through `Theme.of(context)` or
/// [AppPalette.of] so that every theme and light mode keep working.
abstract final class AppColors {
  static const background = Color(0xFF080D1A);
  static const surface = Color(0xFF101A2B);
  static const surfaceElevated = Color(0xFF17243A);
  static const primary = Color(0xFF168BFF);
  static const primaryBright = Color(0xFF24B5FF);
  static const secondary = Color(0xFF8B5CF6);
  static const success = Color(0xFF22C55E);
  static const warning = Color(0xFFF59E0B);
  static const danger = Color(0xFFEF4444);
  static const textPrimary = Color(0xFFF5F7FB);
  static const textSecondary = Color(0xFFA8B3C7);
  static const divider = Color(0xFF26344B);

  // Status colours with AA contrast on light surfaces.
  static const lightSuccess = Color(0xFF15803D);
  static const lightWarning = Color(0xFFB45309);
  static const lightDanger = Color(0xFFC81E1E);
}

/// Tokens that Material's [ColorScheme] has no slot for.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.surfaceElevated,
    required this.primaryBright,
    required this.success,
    required this.warning,
    required this.textSecondary,
    required this.divider,
  });

  final Color surfaceElevated;
  final Color primaryBright;
  final Color success;
  final Color warning;
  final Color textSecondary;
  final Color divider;

  static const fallback = AppPalette(
    surfaceElevated: AppColors.surfaceElevated,
    primaryBright: AppColors.primaryBright,
    success: AppColors.success,
    warning: AppColors.warning,
    textSecondary: AppColors.textSecondary,
    divider: AppColors.divider,
  );

  static AppPalette of(BuildContext context) =>
      Theme.of(context).extension<AppPalette>() ?? fallback;

  @override
  AppPalette copyWith({
    Color? surfaceElevated,
    Color? primaryBright,
    Color? success,
    Color? warning,
    Color? textSecondary,
    Color? divider,
  }) {
    return AppPalette(
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      primaryBright: primaryBright ?? this.primaryBright,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      textSecondary: textSecondary ?? this.textSecondary,
      divider: divider ?? this.divider,
    );
  }

  @override
  AppPalette lerp(AppPalette? other, double t) {
    if (other == null) return this;
    return AppPalette(
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      primaryBright: Color.lerp(primaryBright, other.primaryBright, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
    );
  }
}
