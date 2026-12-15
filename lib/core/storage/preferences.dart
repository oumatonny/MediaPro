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

  /// Removed in schema 2: fingerprint state now lives with the vault key.
  static const vaultBiometric = 'vault.biometricEnabled';
  static const schema = 'app.prefsSchema';
  static const resumeVideos = 'playback.resumeVideos';
  static const defaultSpeed = 'playback.defaultSpeed';
  static const seekSeconds = 'playback.seekSeconds';
  static const gestures = 'playback.gestures';
  static const subtitleSize = 'playback.subtitleSize';
  static const keepHistory = 'playback.keepHistory';
  static const showHidden = 'files.showHidden';
  static const minAudioSeconds = 'library.minAudioSeconds';
  static const vaultAutoLock = 'vault.autoLockSeconds';

  static const all = <String>{
    schema,
    resumeVideos,
    defaultSpeed,
    seekSeconds,
    gestures,
    subtitleSize,
    keepHistory,
    showHidden,
    minAudioSeconds,
    vaultAutoLock,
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

/// Current preferences layout; see [migratePreferences].
const prefsSchemaVersion = 2;

Future<SharedPreferencesWithCache> loadPreferences() async {
  final prefs = await SharedPreferencesWithCache.create(
    cacheOptions: const SharedPreferencesWithCacheOptions(
      allowList: PrefKeys.all,
    ),
  );
  await migratePreferences(prefs);
  return prefs;
}

/// Upgrades preferences written by older versions.
///
/// * 1 -> 2: the fingerprint flag moved into the vault's key storage (it is
///   only valid together with a biometric-bound key), so the old flag is
///   removed and fingerprint unlock must be turned on again.
Future<void> migratePreferences(SharedPreferencesWithCache prefs) async {
  final version = prefs.getInt(PrefKeys.schema) ?? 1;
  if (version >= prefsSchemaVersion) return;
  if (version < 2) await prefs.remove(PrefKeys.vaultBiometric);
  await prefs.setInt(PrefKeys.schema, prefsSchemaVersion);
}
