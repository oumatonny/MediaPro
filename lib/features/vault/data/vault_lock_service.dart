import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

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

/// PIN lock for the Private Vault. Implemented natively (see
/// `VaultLock.kt`): the PIN is never stored, only a Keystore-bound verifier.
abstract class VaultLockService {
  static const minPinLength = 4;
  static const maxPinLength = 12;

  Future<bool> hasPin();
  Future<void> setPin(String pin);
  Future<PinCheck> verifyPin(String pin);
  Future<Duration> lockoutRemaining();

  /// Erases the PIN and its device key.
  Future<void> reset();

  /// Blocks screenshots and the Recents preview while vault content shows.
  Future<void> setSecureWindow(bool secure);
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
  Future<void> reset() => _channel.invokeMethod<bool>('reset');

  @override
  Future<void> setSecureWindow(bool secure) async {
    try {
      await _channel.invokeMethod<void>('setSecure', {'secure': secure});
    } on PlatformException catch (e) {
      AppLogger.warning('Vault', 'setSecure failed: ${e.code}');
    }
  }
}

final vaultLockServiceProvider = Provider<VaultLockService>(
  (ref) => ChannelVaultLockService(),
);

/// Fingerprint / face unlock through Android's BiometricPrompt.
abstract class BiometricService {
  /// True when the phone has biometric hardware with something enrolled.
  Future<bool> isAvailable();

  /// Shows the system biometric prompt. Returns true on success.
  Future<bool> authenticate(String reason);
}

class LocalBiometricService implements BiometricService {
  final _auth = LocalAuthentication();

  @override
  Future<bool> isAvailable() async {
    try {
      if (!await _auth.canCheckBiometrics) return false;
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } on Exception catch (e) {
      AppLogger.warning('Vault', 'Biometric check failed: ${e.runtimeType}');
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        // MediaPro's own PIN is the fallback, not the device lock screen.
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } on LocalAuthException catch (e) {
      AppLogger.warning('Vault', 'Biometric auth error: ${e.code.name}');
      return false;
    }
  }
}

final biometricServiceProvider = Provider<BiometricService>(
  (ref) => LocalBiometricService(),
);
