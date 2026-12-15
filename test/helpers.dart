import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show AndroidEqualizer;
import 'package:mediapro/app/app.dart';
import 'package:mediapro/core/permissions/permission_service.dart';
import 'package:mediapro/core/storage/preferences.dart';

import 'package:mediapro/features/library/data/media_source.dart';
import 'package:mediapro/features/library/domain/media_item.dart';
import 'package:mediapro/features/player/application/audio_engine.dart';
import 'package:mediapro/features/vault/data/vault_lock_service.dart';
import 'package:mediapro/features/vault/data/vault_repository.dart';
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
  Future<List<MediaItem>> query(MediaKind kind, {String? scanId}) async =>
      items.where((i) => i.kind == kind).toList();

  @override
  Future<void> cancelScan(String scanId) async {}

  @override
  Future<bool> exists(MediaItem item) async => items.contains(item);

  final deleted = <MediaItem>[];

  @override
  Future<bool> delete(List<MediaItem> list) async {
    deleted.addAll(list);
    items = items.where((i) => !list.contains(i)).toList();
    return true;
  }

  /// Items with the same name content are "identical" in tests.
  @override
  Future<String?> fingerprint(MediaItem item) async =>
      '${item.size}:${item.name.replaceAll(RegExp(r' \(\d+\)'), '')}';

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

  // Fingerprint
  bool bioAvailable = false;
  bool bioEnabled = false;
  bool bioSucceeds = true;
  int locks = 0;

  @override
  Future<void> lock() async => locks++;

  @override
  Future<bool> biometricAvailable() async => bioAvailable;

  @override
  Future<bool> biometricEnabled() async => bioEnabled;

  @override
  Future<BiometricOutcome> enableBiometric() async {
    if (!bioSucceeds) return BiometricOutcome.failed;
    bioEnabled = true;
    return BiometricOutcome.success;
  }

  @override
  Future<BiometricOutcome> unlockWithBiometric() async {
    if (!bioEnabled) return BiometricOutcome.notEnabled;
    return bioSucceeds ? BiometricOutcome.success : BiometricOutcome.failed;
  }

  @override
  Future<void> disableBiometric() async => bioEnabled = false;
}

/// In-memory vault contents (no encryption; the real store is native).
class FakeVaultRepository implements VaultRepository {
  final items = <VaultItem>[];
  final folders = <VaultFolder>[];
  // ignore: close_sinks, lives as long as the test
  final _progress = StreamController<ImportProgress>.broadcast();
  var _ids = 0;

  @override
  Future<VaultContents> list() async =>
      VaultContents(folders: List.of(folders), items: List.of(items));

  @override
  Future<int> usage() async => items.fold<int>(0, (a, i) => a + i.size);

  @override
  Future<String> createFolder(String name) async {
    final id = 'f${_ids++}';
    folders.add(VaultFolder(id: id, name: name));
    return id;
  }

  @override
  Future<void> renameFolder(String id, String name) async {
    final i = folders.indexWhere((f) => f.id == id);
    folders[i] = VaultFolder(id: id, name: name);
  }

  @override
  Future<void> deleteFolder(String id) async =>
      folders.removeWhere((f) => f.id == id);

  @override
  Future<void> moveItems(List<String> ids, String? folder) async {}

  @override
  Future<void> renameItem(String id, String name) async {}

  @override
  Future<void> delete(List<String> ids) async =>
      items.removeWhere((i) => ids.contains(i.id));

  @override
  Future<ImportResult?> pickAndImport({
    String? folder,
    required String opId,
  }) async => null;

  @override
  Future<ImportResult> importUris(
    List<String> uris, {
    String? folder,
    required String opId,
  }) async {
    final added = [
      for (final u in uris)
        VaultItem(
          id: 'i${_ids++}',
          name: u.split('/').last,
          mime: 'video/mp4',
          size: 1024,
          added: DateTime(2026),
          folder: folder,
        ),
    ];
    items.addAll(added);
    return ImportResult(imported: added, sources: uris);
  }

  @override
  Future<void> cancelImport(String opId) async {}

  @override
  Stream<ImportProgress> get progress => _progress.stream;

  @override
  Future<({int deleted, List<String> needsConfirmation})> deleteSources(
    List<String> uris,
  ) async => (deleted: 0, needsConfirmation: uris);

  @override
  Future<({int exported, int failed})?> export(List<String> ids) async => null;

  @override
  Future<Uint8List?> read(String id) async => null;

  @override
  Future<Uint8List?> thumbnail(VaultItem item, int size) async => null;

  @override
  Future<String> playbackUri(VaultItem item) async =>
      'content://test/${item.id}';
}

/// Records commands instead of playing audio.
class FakeAudioEngine implements AudioEngine {
  final _states = StreamController<EngineState>.broadcast();
  List<MediaItem> queue = const [];
  int index = 0;
  bool playing = false;
  RepeatSetting repeat = RepeatSetting.off;
  bool shuffle = false;

  void _emit() => _states.add(
    EngineState(
      index: queue.isEmpty ? null : index,
      playing: playing,
      duration: queue.isEmpty ? null : queue[index].duration,
      hasNext: index < queue.length - 1,
      hasPrevious: index > 0,
    ),
  );

  @override
  Stream<EngineState> get states => _states.stream;

  @override
  Future<void> setQueue(
    List<MediaItem> items,
    int index, {
    bool autoplay = true,
  }) async {
    queue = items;
    this.index = index;
    playing = autoplay;
    _emit();
  }

  @override
  Future<void> play() async {
    playing = true;
    _emit();
  }

  @override
  Future<void> pause() async {
    playing = false;
    _emit();
  }

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> skipToIndex(int i) async {
    index = i;
    _emit();
  }

  @override
  Future<void> next() async {
    if (index < queue.length - 1) index++;
    _emit();
  }

  @override
  Future<void> previous() async {
    if (index > 0) index--;
    _emit();
  }

  @override
  Future<void> setRepeat(RepeatSetting mode) async => repeat = mode;

  @override
  Future<void> setShuffle(bool enabled) async => shuffle = enabled;

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> stopPlayback() async {
    queue = const [];
    playing = false;
    _emit();
  }

  @override
  AndroidEqualizer? get equalizer => null;
}

class TestApp {
  TestApp(this.prefs, this.permissions, this.vault, this.media);

  final SharedPreferencesWithCache prefs;
  final FakePermissionService permissions;
  final FakeVaultLockService vault;
  final FakeMediaSource media;
  final audio = FakeAudioEngine();
  final vaultFiles = FakeVaultRepository();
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
  AccessStatus mediaAccess = AccessStatus.denied,
  List<MediaItem> media = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  mockPlatformChannels();
  final app = TestApp(
    await freshPreferences(onboardingComplete: onboardingComplete),
    FakePermissionService(),
    vault ?? FakeVaultLockService(),
    FakeMediaSource(media),
  );
  app.permissions.media = mediaAccess;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        preferencesProvider.overrideWithValue(app.prefs),
        permissionServiceProvider.overrideWithValue(app.permissions),
        vaultLockServiceProvider.overrideWithValue(app.vault),
        mediaSourceProvider.overrideWithValue(app.media),
        audioEngineProvider.overrideWithValue(app.audio),
        vaultRepositoryProvider.overrideWithValue(app.vaultFiles),
      ],
      child: const MediaProApp(),
    ),
  );
  await tester.pumpAndSettle();
  return app;
}

/// Answers the app's own platform channels like an empty phone would.
void mockPlatformChannels() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger
    ..setMockMethodCallHandler(const MethodChannel('mediapro/platform'), (
      call,
    ) async {
      return switch (call.method) {
        'storage' => [
          {
            'name': 'Internal storage',
            'primary': true,
            'removable': false,
            'total': 64 * 1024 * 1024 * 1024,
            'free': 20 * 1024 * 1024 * 1024,
          },
        ],
        'appVersion' => {'name': '1.0.0', 'code': 1},
        'cacheSize' => 0,
        'getBrightness' => 0.5,
        'getVolume' => {'current': 5, 'max': 15},
        _ => null,
      };
    })
    ..setMockMethodCallHandler(const MethodChannel('mediapro/files'), (
      call,
    ) async {
      return switch (call.method) {
        'roots' || 'list' || 'search' => <Object?>[],
        _ => null,
      };
    });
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
