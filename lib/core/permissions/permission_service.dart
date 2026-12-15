import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../logging/app_logger.dart';

/// Simplified permission state shown in the UI.
enum AccessStatus {
  granted,

  /// Some but not all of a group was granted (for example only photos, or
  /// Android 14 "selected photos" access).
  partial,
  denied,

  /// The user chose "Don't allow" repeatedly; only Android settings can
  /// change it now.
  permanentlyDenied;

  bool get isGranted => this == granted;
}

/// Wraps runtime permission requests so UI code never calls the plugin
/// directly and tests can provide a fake.
abstract class PermissionService {
  /// Videos, music and photos (Android 13+) or storage (Android 12 and older).
  Future<AccessStatus> mediaStatus();
  Future<AccessStatus> requestMedia();

  /// Notification permission for playback controls (Android 13+; always
  /// granted on older versions).
  Future<AccessStatus> notificationStatus();
  Future<AccessStatus> requestNotifications();

  Future<bool> openSystemSettings();
}

class PlatformPermissionService implements PermissionService {
  PlatformPermissionService();

  static const _channel = MethodChannel('mediapro/platform');
  int? _sdkInt;

  Future<int> _sdk() async {
    if (_sdkInt != null) return _sdkInt!;
    try {
      _sdkInt = await _channel.invokeMethod<int>('sdkInt') ?? 33;
    } on PlatformException catch (e) {
      AppLogger.warning('Permissions', 'sdkInt unavailable: ${e.code}');
      _sdkInt = 33;
    }
    return _sdkInt!;
  }

  /// Android 13 split storage into per-type media permissions.
  Future<List<Permission>> _mediaPermissions() async => await _sdk() >= 33
      ? [Permission.videos, Permission.audio, Permission.photos]
      : [Permission.storage];

  @override
  Future<AccessStatus> mediaStatus() async {
    final perms = await _mediaPermissions();
    final statuses = [for (final p in perms) await p.status];
    return _combine(statuses);
  }

  @override
  Future<AccessStatus> requestMedia() async {
    final result = await (await _mediaPermissions()).request();
    return _combine(result.values.toList());
  }

  @override
  Future<AccessStatus> notificationStatus() async =>
      _combine([await Permission.notification.status]);

  @override
  Future<AccessStatus> requestNotifications() async =>
      _combine([await Permission.notification.request()]);

  @override
  Future<bool> openSystemSettings() => openAppSettings();

  static AccessStatus _combine(List<PermissionStatus> statuses) {
    final granted = statuses.where((s) => s.isGranted || s.isLimited).length;
    if (granted == statuses.length) {
      return statuses.any((s) => s.isLimited)
          ? AccessStatus.partial
          : AccessStatus.granted;
    }
    if (granted > 0) return AccessStatus.partial;
    if (statuses.any((s) => s.isPermanentlyDenied || s.isRestricted)) {
      return AccessStatus.permanentlyDenied;
    }
    return AccessStatus.denied;
  }
}

final permissionServiceProvider = Provider<PermissionService>(
  (ref) => PlatformPermissionService(),
);

/// Current access state for the Settings screen; invalidate to refresh (for
/// example after returning from Android settings).
final accessStatusProvider =
    FutureProvider<({AccessStatus media, AccessStatus notifications})>((
      ref,
    ) async {
      final service = ref.watch(permissionServiceProvider);
      return (
        media: await service.mediaStatus(),
        notifications: await service.notificationStatus(),
      );
    });
