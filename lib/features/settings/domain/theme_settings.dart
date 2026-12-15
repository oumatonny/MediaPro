import 'package:flutter/material.dart';

import '../../../app/theme/theme_presets.dart';

/// A theme built from a picture the user chose.
@immutable
class ImageTheme {
  const ImageTheme({
    required this.path,
    required this.primary,
    required this.secondary,
    this.dim = defaultDim,
  });

  static const defaultDim = 0.55;

  /// Copy of the picture in MediaPro's private app storage.
  final String path;

  /// Colours extracted from the picture.
  final Color primary;
  final Color secondary;

  /// How strongly the picture is darkened (or lightened in light mode)
  /// behind content, from 0.2 to 0.85, so text stays readable.
  final double dim;

  ImageTheme copyWith({double? dim}) => ImageTheme(
    path: path,
    primary: primary,
    secondary: secondary,
    dim: dim ?? this.dim,
  );
}

@immutable
class ThemeSettings {
  const ThemeSettings({
    this.mode = ThemeMode.dark,
    this.presetId = ThemePresets.defaultId,
    this.image,
  });

  final ThemeMode mode;

  /// A [ThemePresets] id, or [ThemePresets.customId] for the image theme.
  final String presetId;

  /// The saved image theme. Kept while another preset is selected, so the
  /// user can switch back without picking the image again.
  final ImageTheme? image;

  bool get usesImage => presetId == ThemePresets.customId && image != null;

  ThemeSpec get spec => usesImage
      ? ThemeSpec.fromImageColors(
          primary: image!.primary,
          secondary: image!.secondary,
        )
      : ThemePresets.byId(presetId);

  ThemeSettings copyWith({
    ThemeMode? mode,
    String? presetId,
    ImageTheme? image,
    bool clearImage = false,
  }) {
    return ThemeSettings(
      mode: mode ?? this.mode,
      presetId: presetId ?? this.presetId,
      image: clearImage ? null : (image ?? this.image),
    );
  }
}
