import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/preferences.dart';

/// Playback, library and privacy preferences.
@immutable
class AppSettings {
  const AppSettings({
    this.resumeVideos = true,
    this.defaultSpeed = 1.0,
    this.seekSeconds = 10,
    this.gestures = true,
    this.subtitleSize = 18,
    this.keepHistory = true,
    this.showHidden = false,
    this.minAudioSeconds = 0,
    this.vaultAutoLockSeconds = 120,
  });

  /// Offer to continue videos where they were left.
  final bool resumeVideos;
  final double defaultSpeed;

  /// Step for the skip buttons, double-tap and arrow keys.
  final int seekSeconds;

  /// Swipe to seek, and to change brightness (left) or volume (right).
  final bool gestures;
  final double subtitleSize;

  /// Remember played music and video positions.
  final bool keepHistory;

  /// Show files whose names start with "." in the file manager.
  final bool showHidden;

  /// Hide audio shorter than this (voice notes, sound effects). 0 = all.
  final int minAudioSeconds;
  final int vaultAutoLockSeconds;

  static const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  static const seekSteps = [5, 10, 15, 30];
  static const autoLockChoices = [30, 60, 120, 300, 600];
  static const minAudioChoices = [0, 10, 30, 60];

  AppSettings copyWith({
    bool? resumeVideos,
    double? defaultSpeed,
    int? seekSeconds,
    bool? gestures,
    double? subtitleSize,
    bool? keepHistory,
    bool? showHidden,
    int? minAudioSeconds,
    int? vaultAutoLockSeconds,
  }) => AppSettings(
    resumeVideos: resumeVideos ?? this.resumeVideos,
    defaultSpeed: defaultSpeed ?? this.defaultSpeed,
    seekSeconds: seekSeconds ?? this.seekSeconds,
    gestures: gestures ?? this.gestures,
    subtitleSize: subtitleSize ?? this.subtitleSize,
    keepHistory: keepHistory ?? this.keepHistory,
    showHidden: showHidden ?? this.showHidden,
    minAudioSeconds: minAudioSeconds ?? this.minAudioSeconds,
    vaultAutoLockSeconds: vaultAutoLockSeconds ?? this.vaultAutoLockSeconds,
  );
}

class AppSettingsController extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    final p = ref.read(preferencesProvider);
    const d = AppSettings();
    return AppSettings(
      resumeVideos: p.getBool(PrefKeys.resumeVideos) ?? d.resumeVideos,
      defaultSpeed: p.getDouble(PrefKeys.defaultSpeed) ?? d.defaultSpeed,
      seekSeconds: p.getInt(PrefKeys.seekSeconds) ?? d.seekSeconds,
      gestures: p.getBool(PrefKeys.gestures) ?? d.gestures,
      subtitleSize: p.getDouble(PrefKeys.subtitleSize) ?? d.subtitleSize,
      keepHistory: p.getBool(PrefKeys.keepHistory) ?? d.keepHistory,
      showHidden: p.getBool(PrefKeys.showHidden) ?? d.showHidden,
      minAudioSeconds: p.getInt(PrefKeys.minAudioSeconds) ?? d.minAudioSeconds,
      vaultAutoLockSeconds:
          p.getInt(PrefKeys.vaultAutoLock) ?? d.vaultAutoLockSeconds,
    );
  }

  Future<void> update(AppSettings next) async {
    state = next;
    final p = ref.read(preferencesProvider);
    await Future.wait([
      p.setBool(PrefKeys.resumeVideos, next.resumeVideos),
      p.setDouble(PrefKeys.defaultSpeed, next.defaultSpeed),
      p.setInt(PrefKeys.seekSeconds, next.seekSeconds),
      p.setBool(PrefKeys.gestures, next.gestures),
      p.setDouble(PrefKeys.subtitleSize, next.subtitleSize),
      p.setBool(PrefKeys.keepHistory, next.keepHistory),
      p.setBool(PrefKeys.showHidden, next.showHidden),
      p.setInt(PrefKeys.minAudioSeconds, next.minAudioSeconds),
      p.setInt(PrefKeys.vaultAutoLock, next.vaultAutoLockSeconds),
    ]);
  }
}

final appSettingsProvider =
    NotifierProvider<AppSettingsController, AppSettings>(
      AppSettingsController.new,
    );
