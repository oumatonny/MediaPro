import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';

/// Result of a PIN check.
class PinCheck {
  const PinCheck({
    required this.ok,
    this.lockout = Duration.zero,
    this.failedAttempts = 0,
    this.keyLost = false,
  });

  final bool ok;

  /// Time until another attempt is allowed (after repeated failures).
  final Duration lockout;
  final int failedAttempts;

  /// The device key protecting the PIN is gone (for example, app data was
  /// moved to another phone). The PIN cannot be verified; only a reset helps.
  final bool keyLost;
}

/// Outcome of a fingerprint prompt.
enum BiometricOutcome {
  success,
  cancelled,

  /// A new fingerprint was enrolled, so the vault's fingerprint key was
  /// destroyed. Unlock with the PIN and turn fingerprint on again.
  invalidated,

  /// Too many failed attempts; Android blocks the sensor for a while.
  lockout,
  notEnabled,
  failed,
}

/// PIN and fingerprint unlock for the Private Vault, implemented natively
/// (`VaultLock.kt`, `VaultBiometric.kt`). Unlocking derives the key that
/// decrypts the vault; locking wipes it from memory.
abstract class VaultLockService {
  static const minPinLength = 4;
  static const maxPinLength = 12;

  Future<bool> hasPin();

  /// Creates the vault (first time) or changes the PIN (vault unlocked).
  Future<void> setPin(String pin);
  Future<PinCheck> verifyPin(String pin);
  Future<Duration> lockoutRemaining();

  /// Wipes the data key from memory.
  Future<void> lock();

  /// Deletes the PIN, all keys and every vault file.
  Future<void> reset();

  /// Blocks screenshots and the Recents preview while vault content shows.
  Future<void> setSecureWindow(bool secure);

  /// Strong (class 3) biometrics enrolled on this phone.
  Future<bool> biometricAvailable();
  Future<bool> biometricEnabled();

  /// Wraps the vault key with a fingerprint-bound key. Vault must be open.
  Future<BiometricOutcome> enableBiometric();
  Future<BiometricOutcome> unlockWithBiometric();
  Future<void> disableBiometric();
}

class ChannelVaultLockService implements VaultLockService {
  static const _channel = MethodChannel('mediapro/vault_lock');

  @override
  Future<bool> hasPin() async =>
      await _channel.invokeMethod<bool>('hasPin') ?? false;

  @override
  Future<void> setPin(String pin) =>
      _channel.invokeMethod<bool>('setPin', {'pin': pin});

  @override
  Future<PinCheck> verifyPin(String pin) async {
    final r = await _channel.invokeMapMethod<String, Object?>('verifyPin', {
      'pin': pin,
    });
    return PinCheck(
      ok: r?['ok'] == true,
      lockout: Duration(milliseconds: (r?['lockoutMs'] as int?) ?? 0),
      failedAttempts: (r?['failedAttempts'] as int?) ?? 0,
      keyLost: r?['keyLost'] == true,
    );
  }

  @override
  Future<Duration> lockoutRemaining() async => Duration(
    milliseconds: await _channel.invokeMethod<int>('lockoutRemainingMs') ?? 0,
  );

  @override
  Future<void> lock() => _channel.invokeMethod<void>('lock');

  @override
  Future<void> reset() => _channel.invokeMethod<bool>('reset');

  @override
  Future<void> setSecureWindow(bool secure) async {
    try {
      await _channel.invokeMethod<void>('setSecure', {'secure': secure});
    } on PlatformException catch (e) {
      AppLogger.warning('Vault', 'setSecure failed: ${e.code}');
    }
  }

  @override
  Future<bool> biometricAvailable() async =>
      await _channel.invokeMethod<bool>('bioAvailable') ?? false;

  @override
  Future<bool> biometricEnabled() async =>
      await _channel.invokeMethod<bool>('bioEnabled') ?? false;

  Future<BiometricOutcome> _bio(String method) async {
    final r = await _channel.invokeMapMethod<String, Object?>(method);
    if (r?['ok'] == true) return BiometricOutcome.success;
    return switch (r?['error']) {
      'cancelled' => BiometricOutcome.cancelled,
      'invalidated' => BiometricOutcome.invalidated,
      'lockout' => BiometricOutcome.lockout,
      'notEnabled' => BiometricOutcome.notEnabled,
      _ => BiometricOutcome.failed,
    };
  }

  @override
  Future<BiometricOutcome> enableBiometric() => _bio('bioEnable');

  @override
  Future<BiometricOutcome> unlockWithBiometric() => _bio('bioUnlock');

  @override
  Future<void> disableBiometric() => _channel.invokeMethod<void>('bioDisable');
}

final vaultLockServiceProvider = Provider<VaultLockService>(
  (ref) => ChannelVaultLockService(),
);
