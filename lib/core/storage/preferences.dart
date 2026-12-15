import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Synchronous access to app preferences.
///
/// Overridden in `main.dart` with a cache loaded before `runApp`, so screens
/// can read preferences without an async gap. Preferences hold UI settings
/// only, never vault data or file listings.
final preferencesProvider = Provider<SharedPreferencesWithCache>(
  (ref) => throw UnimplementedError('preferencesProvider must be overridden'),
);

/// All preference keys in one place to avoid collisions.
abstract final class PrefKeys {
  static const themeMode = 'appearance.themeMode';
  static const themePreset = 'appearance.themePreset';
  static const themeImagePath = 'appearance.imagePath';
  static const themeImagePrimary = 'appearance.imagePrimary';
  static const themeImageSecondary = 'appearance.imageSecondary';
  static const themeImageDim = 'appearance.imageDim';
  static const onboardingComplete = 'app.onboardingComplete';
  static const vaultBiometric = 'vault.biometricEnabled';

  static const all = <String>{
    themeMode,
    themePreset,
    themeImagePath,
    themeImagePrimary,
    themeImageSecondary,
    themeImageDim,
    onboardingComplete,
    vaultBiometric,
  };
}

Future<SharedPreferencesWithCache> loadPreferences() {
  return SharedPreferencesWithCache.create(
    cacheOptions: const SharedPreferencesWithCacheOptions(
      allowList: PrefKeys.all,
    ),
  );
}
