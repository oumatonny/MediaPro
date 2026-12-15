import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Shape style of a theme: how rounded cards, buttons and sheets are.
enum CornerStyle {
  sharp(card: 6, button: 6, sheet: 10),
  rounded(card: 16, button: 12, sheet: 20),
  soft(card: 26, button: 24, sheet: 30);

  const CornerStyle({
    required this.card,
    required this.button,
    required this.sheet,
  });

  final double card;
  final double button;
  final double sheet;
}

/// Everything needed to build light and dark [ThemeData] for one look.
@immutable
class ThemeSpec {
  const ThemeSpec({
    required this.id,
    required this.name,
    required this.primary,
    required this.secondary,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    this.corners = CornerStyle.rounded,
  });

  /// Builds a spec from colours extracted from the user's image.
  factory ThemeSpec.fromImageColors({
    required Color primary,
    required Color secondary,
  }) {
    // Very dark surfaces tinted with the image's main colour keep text
    // readable over any picture.
    const base = Color(0xFF05070D);
    return ThemeSpec(
      id: ThemePresets.customId,
      name: 'Your image',
      primary: primary,
      secondary: secondary,
      background: Color.alphaBlend(primary.withValues(alpha: 0.06), base),
      surface: Color.alphaBlend(
        primary.withValues(alpha: 0.10),
        const Color(0xFF0C1018),
      ),
      surfaceElevated: Color.alphaBlend(
        primary.withValues(alpha: 0.14),
        const Color(0xFF151A24),
      ),
      corners: CornerStyle.soft,
    );
  }

  final String id;
  final String name;
  final Color primary;
  final Color secondary;
  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final CornerStyle corners;
}

abstract final class ThemePresets {
  static const customId = 'custom';
  static const defaultId = 'midnight';

  static const midnight = ThemeSpec(
    id: 'midnight',
    name: 'Midnight Blue',
    primary: AppColors.primary,
    secondary: AppColors.secondary,
    background: AppColors.background,
    surface: AppColors.surface,
    surfaceElevated: AppColors.surfaceElevated,
  );

  static const amethyst = ThemeSpec(
    id: 'amethyst',
    name: 'Amethyst',
    primary: Color(0xFF8B5CF6),
    secondary: Color(0xFFEC4899),
    background: Color(0xFF0C0816),
    surface: Color(0xFF161027),
    surfaceElevated: Color(0xFF211839),
    corners: CornerStyle.soft,
  );

  static const emerald = ThemeSpec(
    id: 'emerald',
    name: 'Emerald',
    primary: Color(0xFF10B981),
    secondary: Color(0xFF22D3EE),
    background: Color(0xFF05110D),
    surface: Color(0xFF0C1D17),
    surfaceElevated: Color(0xFF132A22),
  );

  static const sunset = ThemeSpec(
    id: 'sunset',
    name: 'Sunset',
    primary: Color(0xFFF97316),
    secondary: Color(0xFFF43F5E),
    background: Color(0xFF120A08),
    surface: Color(0xFF1E1310),
    surfaceElevated: Color(0xFF2A1B16),
    corners: CornerStyle.soft,
  );

  static const amoled = ThemeSpec(
    id: 'amoled',
    name: 'AMOLED Black',
    primary: Color(0xFF24B5FF),
    secondary: Color(0xFFA3E635),
    background: Color(0xFF000000),
    surface: Color(0xFF0A0A0A),
    surfaceElevated: Color(0xFF161616),
    corners: CornerStyle.sharp,
  );

  static const all = [midnight, amethyst, emerald, sunset, amoled];

  static ThemeSpec byId(String? id) =>
      all.firstWhere((p) => p.id == id, orElse: () => midnight);
}
