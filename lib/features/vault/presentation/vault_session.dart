import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/storage/preferences.dart';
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
/// the user leaves the Private tab and after [idleTimeout] without
/// interaction.
class VaultSessionController extends Notifier<VaultSession> {
  static const idleTimeout = Duration(minutes: 2);

  Timer? _idle;
  AppLifecycleListener? _lifecycle;

  VaultLockService get _lock => ref.read(vaultLockServiceProvider);

  @override
  VaultSession build() {
    _lifecycle = AppLifecycleListener(onHide: lock);
    ref.onDispose(() {
      _idle?.cancel();
      _lifecycle?.dispose();
    });
    final prefs = ref.read(preferencesProvider);
    unawaited(_load());
    return VaultSession(
      biometricEnabled: prefs.getBool(PrefKeys.vaultBiometric) ?? false,
    );
  }

  Future<void> _load() async {
    bool hasPin;
    try {
      hasPin = await _lock.hasPin();
    } catch (e) {
      // Fail closed: never offer "create a PIN" when the state is unknown,
      // or an existing PIN could be replaced.
      AppLogger.error('Vault', 'Could not read lock state', e);
      hasPin = true;
    }
    final bio = await ref.read(biometricServiceProvider).isAvailable();
    state = state.copyWith(
      state: hasPin ? VaultLockState.locked : VaultLockState.setupRequired,
      biometricAvailable: bio,
    );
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

  Future<bool> unlockWithBiometric() async {
    if (!state.canUseBiometric) return false;
    final ok = await ref
        .read(biometricServiceProvider)
        .authenticate('Unlock your MediaPro Private Vault');
    if (ok) _unlock();
    return ok;
  }

  /// Verifies [current] and replaces it with [next].
  Future<PinCheck> changePin(String current, String next) async {
    final check = await _lock.verifyPin(current);
    if (check.ok) await _lock.setPin(next);
    return check;
  }

  /// Turning fingerprint unlock on requires a successful scan first.
  Future<bool> setBiometricEnabled(bool enabled) async {
    if (enabled) {
      final ok = await ref
          .read(biometricServiceProvider)
          .authenticate('Confirm your fingerprint to use it for the vault');
      if (!ok) return false;
    }
    await ref
        .read(preferencesProvider)
        .setBool(PrefKeys.vaultBiometric, enabled);
    state = state.copyWith(biometricEnabled: enabled);
    return true;
  }

  /// Erases the PIN and fingerprint setting. The vault returns to setup.
  Future<void> resetVault() async {
    await _lock.reset();
    await ref.read(preferencesProvider).setBool(PrefKeys.vaultBiometric, false);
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
    unawaited(_lock.setSecureWindow(false));
  }

  /// Call on user interaction inside the vault to postpone the idle lock.
  void touch() {
    if (state.state != VaultLockState.unlocked) return;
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
