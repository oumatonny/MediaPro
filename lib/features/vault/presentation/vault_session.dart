import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../library/domain/media_item.dart';
import '../../settings/application/app_settings.dart';
import '../data/vault_lock_service.dart';

enum VaultLockState { loading, setupRequired, locked, unlocked }

@immutable
class VaultSession {
  const VaultSession({
    this.state = VaultLockState.loading,
    this.biometricEnabled = false,
    this.biometricAvailable = false,
  });

  final VaultLockState state;
  final bool biometricEnabled;
  final bool biometricAvailable;

  bool get canUseBiometric => biometricEnabled && biometricAvailable;

  VaultSession copyWith({
    VaultLockState? state,
    bool? biometricEnabled,
    bool? biometricAvailable,
  }) => VaultSession(
    state: state ?? this.state,
    biometricEnabled: biometricEnabled ?? this.biometricEnabled,
    biometricAvailable: biometricAvailable ?? this.biometricAvailable,
  );
}

/// Controls whether the vault is locked.
///
/// The vault locks automatically when the app goes to the background, when
/// the user leaves the Private tab and after the idle timeout (Settings).
/// Locking wipes the data key from memory, so locked content cannot be
/// decrypted, even by code already running.
class VaultSessionController extends Notifier<VaultSession> {
  Timer? _idle;
  AppLifecycleListener? _lifecycle;
  int _external = 0;

  VaultLockService get _lock => ref.read(vaultLockServiceProvider);

  Duration get idleTimeout =>
      Duration(seconds: ref.read(appSettingsProvider).vaultAutoLockSeconds);

  @override
  VaultSession build() {
    _lifecycle = AppLifecycleListener(
      onHide: () {
        // A system picker we opened (import/export) hides the app too.
        if (_external == 0) lock();
      },
    );
    ref.onDispose(() {
      _idle?.cancel();
      _lifecycle?.dispose();
    });
    unawaited(_load());
    return const VaultSession();
  }

  Future<void> _load() async {
    bool hasPin;
    try {
      hasPin = await _lock.hasPin();
      // A fresh UI never starts unlocked.
      await _lock.lock();
    } catch (e) {
      // Fail closed: never offer "create a PIN" when the state is unknown,
      // or an existing vault could be replaced.
      AppLogger.error('Vault', 'Could not read lock state', e);
      hasPin = true;
    }
    var bioAvailable = false;
    var bioEnabled = false;
    try {
      bioAvailable = await _lock.biometricAvailable();
      bioEnabled = await _lock.biometricEnabled();
    } catch (e) {
      AppLogger.warning('Vault', 'Biometric state unavailable');
    }
    state = state.copyWith(
      state: hasPin ? VaultLockState.locked : VaultLockState.setupRequired,
      biometricAvailable: bioAvailable,
      biometricEnabled: bioEnabled,
    );
  }

  /// Runs [action] (which opens a system picker) without the background
  /// auto-lock firing.
  Future<T> whileExternal<T>(Future<T> Function() action) async {
    _external++;
    _idle?.cancel();
    try {
      return await action();
    } finally {
      _external--;
      touch();
    }
  }

  /// Creates the vault PIN and opens the vault.
  Future<void> createPin(String pin) async {
    await _lock.setPin(pin);
    _unlock();
  }

  Future<PinCheck> unlockWithPin(String pin) async {
    final check = await _lock.verifyPin(pin);
    if (check.ok) _unlock();
    return check;
  }

  Future<BiometricOutcome> unlockWithBiometric() async {
    if (!state.canUseBiometric) return BiometricOutcome.notEnabled;
    final outcome = await _lock.unlockWithBiometric();
    switch (outcome) {
      case BiometricOutcome.success:
        _unlock();
      case BiometricOutcome.invalidated || BiometricOutcome.notEnabled:
        state = state.copyWith(biometricEnabled: false);
      case _:
        break;
    }
    return outcome;
  }

  /// Changes the PIN. The vault must be unlocked; the files keep their key.
  Future<PinCheck> changePin(String current, String next) async {
    final check = await _lock.verifyPin(current);
    if (check.ok) await _lock.setPin(next);
    return check;
  }

  /// Turning fingerprint on needs a scan, and the vault must be unlocked.
  Future<BiometricOutcome> setBiometricEnabled(bool enabled) async {
    if (!enabled) {
      await _lock.disableBiometric();
      state = state.copyWith(biometricEnabled: false);
      return BiometricOutcome.success;
    }
    final outcome = await _lock.enableBiometric();
    if (outcome == BiometricOutcome.success) {
      state = state.copyWith(biometricEnabled: true);
    }
    return outcome;
  }

  /// Deletes the PIN, keys and all vault files. Returns to setup.
  Future<void> resetVault() async {
    await _lock.reset();
    _idle?.cancel();
    await _lock.setSecureWindow(false);
    state = state.copyWith(
      state: VaultLockState.setupRequired,
      biometricEnabled: false,
    );
  }

  void lock() {
    _idle?.cancel();
    if (state.state != VaultLockState.unlocked) return;
    state = state.copyWith(state: VaultLockState.locked);
    unawaited(_lock.lock());
    unawaited(_lock.setSecureWindow(false));
  }

  /// Call on user interaction inside the vault to postpone the idle lock.
  void touch() {
    if (state.state != VaultLockState.unlocked || _external > 0) return;
    _idle?.cancel();
    _idle = Timer(idleTimeout, lock);
  }

  void _unlock() {
    state = state.copyWith(state: VaultLockState.unlocked);
    unawaited(_lock.setSecureWindow(true));
    touch();
  }
}

final vaultSessionProvider =
    NotifierProvider<VaultSessionController, VaultSession>(
      VaultSessionController.new,
    );

/// Library items waiting to be moved into the vault after it is unlocked.
class PendingVaultImport extends Notifier<List<MediaItem>> {
  @override
  List<MediaItem> build() => const [];

  void set(List<MediaItem> items) => state = items;

  void clear() => state = const [];
}

final pendingVaultImportProvider =
    NotifierProvider<PendingVaultImport, List<MediaItem>>(
      PendingVaultImport.new,
    );
