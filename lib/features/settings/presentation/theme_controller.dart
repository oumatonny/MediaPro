import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme_presets.dart';
import '../../../core/logging/app_logger.dart';
import '../data/theme_repository.dart';
import '../domain/theme_settings.dart';

/// Result of trying to apply a picture as the theme.
enum ImageThemeResult { applied, cancelled, failed }

class ThemeController extends Notifier<ThemeSettings> {
  ThemeRepository get _repo => ref.read(themeRepositoryProvider);

  @override
  ThemeSettings build() => ref.watch(themeRepositoryProvider).read();

  Future<void> setMode(ThemeMode mode) async {
    if (mode == state.mode) return;
    state = state.copyWith(mode: mode);
    await _repo.writeMode(mode);
  }

  /// Selects a built-in preset, or the saved image theme for
  /// [ThemePresets.customId].
  Future<void> setPreset(String id) async {
    if (id == state.presetId) return;
    if (id == ThemePresets.customId && state.image == null) return;
    state = state.copyWith(presetId: id);
    await _repo.writePreset(id);
  }

  /// Lets the user pick a picture, stores a private copy, derives theme
  /// colours from it and applies it.
  Future<ImageThemeResult> pickImage() async {
    try {
      final picked = await ref.read(pickImageProvider)();
      if (picked == null) return ImageThemeResult.cancelled;

      final stored = await _repo.storeImage(picked);
      final colors = await ref.read(extractColorsProvider)(stored);
      final image = ImageTheme(
        path: stored,
        primary: colors.primary,
        secondary: colors.secondary,
        dim: state.image?.dim ?? ImageTheme.defaultDim,
      );
      await _repo.writeImage(image);
      await _repo.writePreset(ThemePresets.customId);
      await _repo.deleteImages(keep: stored);
      state = state.copyWith(presetId: ThemePresets.customId, image: image);
      return ImageThemeResult.applied;
    } catch (e, st) {
      AppLogger.error('Theme', 'Could not apply image theme', e, st);
      return ImageThemeResult.failed;
    }
  }

  /// Updates the dim level live; call [saveDim] when the slider is released.
  void previewDim(double dim) {
    final image = state.image;
    if (image == null) return;
    state = state.copyWith(image: image.copyWith(dim: dim));
  }

  Future<void> saveDim() async {
    final image = state.image;
    if (image != null) await _repo.writeDim(image.dim);
  }

  Future<void> removeImage() async {
    final wasActive = state.usesImage;
    state = state.copyWith(
      clearImage: true,
      presetId: wasActive ? ThemePresets.defaultId : null,
    );
    await _repo.clearImage();
    if (wasActive) await _repo.writePreset(ThemePresets.defaultId);
  }
}

final themeControllerProvider =
    NotifierProvider<ThemeController, ThemeSettings>(ThemeController.new);
