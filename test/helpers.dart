import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediapro/app/app.dart';
import 'package:mediapro/core/permissions/permission_service.dart';
import 'package:mediapro/core/storage/preferences.dart';
import 'package:mediapro/features/library/data/media_source.dart';
import 'package:mediapro/features/library/domain/media_item.dart';
import 'package:mediapro/features/vault/data/vault_lock_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class FakePermissionService implements PermissionService {
  AccessStatus media = AccessStatus.denied;
  AccessStatus notifications = AccessStatus.denied;
  int mediaRequests = 0;
  int notificationRequests = 0;

  @override
  Future<AccessStatus> mediaStatus() async => media;

  @override
  Future<AccessStatus> notificationStatus() async => notifications;

  @override
  Future<AccessStatus> requestMedia() async {
    mediaRequests++;
    return media = AccessStatus.granted;
  }

  @override
  Future<AccessStatus> requestNotifications() async {
    notificationRequests++;
    return notifications = AccessStatus.granted;
  }

  @override
  Future<bool> openSystemSettings() async => true;
}

/// Fixed media index for tests; no thumbnails.
class FakeMediaSource implements MediaSource {
  FakeMediaSource([this.items = const []]);

  List<MediaItem> items;

  @override
  Future<List<MediaItem>> query(MediaKind kind) async =>
      items.where((i) => i.kind == kind).toList();

  @override
  Future<Uint8List?> thumbnail(MediaItem item, int size) async => null;

  @override
  Future<Uint8List?> image(MediaItem item, int maxSide) async => null;
}

MediaItem testItem(
  String name,
  MediaKind kind, {
  String folder = 'Download',
  int day = 1,
  String? artist,
}) => MediaItem(
  uri: 'content://media/external/${kind.name}/$name',
  kind: kind,
  name: name,
  dateAdded: DateTime(2026, 1, day),
  folder: folder,
  size: 1024 * 1024,
  duration: kind == MediaKind.image
      ? Duration.zero
      : const Duration(minutes: 3, seconds: 5),
  artist: artist,
);

/// In-memory stand-in for the native PIN lock (no hashing, test only).
class FakeVaultLockService implements VaultLockService {
  String? pin;
  bool secure = false;

  @override
  Future<bool> hasPin() async => pin != null;

  @override
  Future<void> setPin(String value) async => pin = value;

  @override
  Future<PinCheck> verifyPin(String value) async =>
      PinCheck(ok: value == pin, failedAttempts: value == pin ? 0 : 1);

  @override
  Future<Duration> lockoutRemaining() async => Duration.zero;

  @override
  Future<void> reset() async => pin = null;

  @override
  Future<void> setSecureWindow(bool value) async => secure = value;
}

class FakeBiometricService implements BiometricService {
  FakeBiometricService({this.available = false, this.succeeds = true});

  bool available;
  bool succeeds;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> authenticate(String reason) async => succeeds;
}

class TestApp {
  TestApp(this.prefs, this.permissions, this.vault, this.biometrics, this.media);

  final SharedPreferencesWithCache prefs;
  final FakePermissionService permissions;
  final FakeVaultLockService vault;
  final FakeBiometricService biometrics;
  final FakeMediaSource media;
}

Future<SharedPreferencesWithCache> freshPreferences({
  bool onboardingComplete = true,
}) async {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();
  final prefs = await loadPreferences();
  if (onboardingComplete) {
    await prefs.setBool(PrefKeys.onboardingComplete, true);
  }
  return prefs;
}

Future<TestApp> pumpApp(
  WidgetTester tester, {
  Size size = const Size(400, 860),
  bool onboardingComplete = true,
  FakeVaultLockService? vault,
  FakeBiometricService? biometrics,
  AccessStatus mediaAccess = AccessStatus.denied,
  List<MediaItem> media = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final app = TestApp(
    await freshPreferences(onboardingComplete: onboardingComplete),
    FakePermissionService(),
    vault ?? FakeVaultLockService(),
    biometrics ?? FakeBiometricService(),
    FakeMediaSource(media),
  );
  app.permissions.media = mediaAccess;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        preferencesProvider.overrideWithValue(app.prefs),
        permissionServiceProvider.overrideWithValue(app.permissions),
        vaultLockServiceProvider.overrideWithValue(app.vault),
        biometricServiceProvider.overrideWithValue(app.biometrics),
        mediaSourceProvider.overrideWithValue(app.media),
      ],
      child: const MediaProApp(),
    ),
  );
  await tester.pumpAndSettle();
  return app;
}

Finder inNavBar(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

Future<void> enterPin(WidgetTester tester, String pin) async {
  for (final digit in pin.split('')) {
    await tester.tap(find.bySemanticsLabel(digit));
    await tester.pump();
  }
  await tester.tap(find.bySemanticsLabel('Confirm PIN'));
  await tester.pumpAndSettle();
}
