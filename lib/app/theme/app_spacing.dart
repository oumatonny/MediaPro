/// 8 dp spacing system and shape tokens (design.md §2).
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  /// Minimum touch target height for interactive controls.
  static const double minTouchTarget = 48;
}

abstract final class AppRadius {
  static const double card = 16;
  static const double button = 12;
  static const double sheet = 20;
  static const double chip = 10;
  static const double thumb = 8;
}

abstract final class AppDurations {
  static const fast = Duration(milliseconds: 150);
  static const medium = Duration(milliseconds: 220);
}
