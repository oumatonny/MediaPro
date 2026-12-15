import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/theme/theme_presets.dart';
import '../../../core/storage/preferences.dart';
import '../domain/theme_settings.dart';

/// Persists theme preferences and stores the user's background picture.
///
/// The picture is copied into app-private storage (not shared storage), so it
/// does not appear in the gallery and stays available if the original is
/// deleted.
class ThemeRepository {
  ThemeRepository(this._prefs, {Future<Directory> Function()? storageDir})
    : _storageDir = storageDir ?? getApplicationSupportDirectory;

  final SharedPreferencesWithCache _prefs;
  final Future<Directory> Function() _storageDir;

  ThemeSettings read() {
    final mode = ThemeMode.values.firstWhere(
      (m) => m.name == _prefs.getString(PrefKeys.themeMode),
      // Dark is the primary MediaPro look (design.md §2).
      orElse: () => ThemeMode.dark,
    );

    ImageTheme? image;
    final path = _prefs.getString(PrefKeys.themeImagePath);
    final primary = _prefs.getInt(PrefKeys.themeImagePrimary);
    final secondary = _prefs.getInt(PrefKeys.themeImageSecondary);
    if (path != null &&
        primary != null &&
        secondary != null &&
        File(path).existsSync()) {
      image = ImageTheme(
        path: path,
        primary: Color(primary),
        secondary: Color(secondary),
        dim: _prefs.getDouble(PrefKeys.themeImageDim) ?? ImageTheme.defaultDim,
      );
    }

    var presetId = _prefs.getString(PrefKeys.themePreset);
    final known = ThemePresets.all.any((p) => p.id == presetId);
    if (presetId == ThemePresets.customId ? image == null : !known) {
      presetId = ThemePresets.defaultId;
    }
    return ThemeSettings(mode: mode, presetId: presetId!, image: image);
  }

  Future<void> writeMode(ThemeMode mode) =>
      _prefs.setString(PrefKeys.themeMode, mode.name);

  Future<void> writePreset(String id) =>
      _prefs.setString(PrefKeys.themePreset, id);

  Future<void> writeDim(double dim) =>
      _prefs.setDouble(PrefKeys.themeImageDim, dim);

  Future<void> writeImage(ImageTheme image) async {
    await _prefs.setString(PrefKeys.themeImagePath, image.path);
    await _prefs.setInt(PrefKeys.themeImagePrimary, image.primary.toARGB32());
    await _prefs.setInt(
      PrefKeys.themeImageSecondary,
      image.secondary.toARGB32(),
    );
    await _prefs.setDouble(PrefKeys.themeImageDim, image.dim);
  }

  /// Copies [source] into private storage and returns the new path. A new
  /// file name each time makes Flutter's image cache show the new picture.
  Future<String> storeImage(String source) async {
    final dir = Directory('${(await _storageDir()).path}/theme');
    await dir.create(recursive: true);
    final dot = source.lastIndexOf('.');
    final ext = dot == -1 ? '.jpg' : source.substring(dot).toLowerCase();
    final target =
        '${dir.path}/background_'
        '${DateTime.now().millisecondsSinceEpoch}$ext';
    await File(source).copy(target);
    return target;
  }

  /// Deletes stored pictures other than [keep] (all of them when null).
  Future<void> deleteImages({String? keep}) async {
    final dir = Directory('${(await _storageDir()).path}/theme');
    if (!dir.existsSync()) return;
    // Compare file names, not full paths: separators can differ.
    final keepName = keep == null ? null : File(keep).uri.pathSegments.last;
    await for (final entity in dir.list()) {
      if (entity is File && entity.uri.pathSegments.last != keepName) {
        await entity.delete();
      }
    }
  }

  Future<void> clearImage() async {
    await _prefs.remove(PrefKeys.themeImagePath);
    await _prefs.remove(PrefKeys.themeImagePrimary);
    await _prefs.remove(PrefKeys.themeImageSecondary);
    await _prefs.remove(PrefKeys.themeImageDim);
    await deleteImages();
  }
}

final themeRepositoryProvider = Provider<ThemeRepository>(
  (ref) => ThemeRepository(ref.watch(preferencesProvider)),
);

/// Opens Android's photo picker and returns the chosen file's path, or null
/// if the user cancelled. The system photo picker needs no storage
/// permission. Overridable in tests.
typedef PickImage = Future<String?> Function();

final pickImageProvider = Provider<PickImage>((ref) {
  return () async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      // Large enough for a sharp full-screen background, small enough to keep
      // memory and storage use low.
      maxWidth: 2160,
      maxHeight: 2160,
      imageQuality: 88,
    );
    return file?.path;
  };
});

/// Extracts a primary and secondary colour from an image. Overridable in
/// tests, where image decoding is not available.
typedef ExtractColors = Future<({Color primary, Color secondary})> Function(
  String path,
);

final extractColorsProvider = Provider<ExtractColors>((ref) {
  return (path) async {
    final scheme = await ColorScheme.fromImageProvider(
      provider: ResizeImage(FileImage(File(path)), width: 112, height: 112),
      brightness: Brightness.dark,
    );
    return (primary: scheme.primary, secondary: scheme.tertiary);
  };
});
