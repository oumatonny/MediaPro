import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediapro/core/permissions/permission_service.dart';
import 'package:mediapro/core/storage/preferences.dart';
import 'package:mediapro/core/storage/user_data.dart';
import 'package:mediapro/features/audio/presentation/music_library.dart';
import 'package:mediapro/features/library/application/media_library.dart';
import 'package:mediapro/features/library/data/media_source.dart';
import 'package:mediapro/features/library/domain/media_item.dart';
import 'package:mediapro/features/player/application/audio_controller.dart';
import 'package:mediapro/features/player/application/audio_engine.dart';
import 'package:mediapro/features/search/presentation/search_screen.dart';

import 'helpers.dart';

void main() {
  group('user data', () {
    test('migrates schema 1 favourites map to a list', () {
      final data = UserData.fromJson({
        'schema': 1,
        'favourites': {'content://a': true, 'content://b': false},
        'recentlyPlayed': ['content://a'],
      });
      expect(data.favourites, {'content://a'});
      expect(data.recentlyPlayed, ['content://a']);
      expect(data.watchHistory, isEmpty);
    });

    test('refuses data written by a newer version', () {
      expect(
        () => UserData.fromJson({'schema': UserData.schemaVersion + 1}),
        throwsFormatException,
      );
    });

    test('round-trips through JSON', () {
      final original = UserData(
        playlists: const [
          Playlist(id: 'p', name: 'Road trip', uris: ['u1', 'u2']),
        ],
        favourites: const {'u1'},
        watchHistory: [
          WatchEntry(
            uri: 'v1',
            position: const Duration(minutes: 3),
            duration: const Duration(minutes: 40),
            at: DateTime(2026, 5),
          ),
        ],
        queue: const SavedQueue(uris: ['u2'], index: 0),
      );
      final copy = UserData.fromJson(original.toJson());
      expect(copy.playlists.single.uris, ['u1', 'u2']);
      expect(copy.favourites, {'u1'});
      expect(copy.watchOf('v1')!.resumable, isTrue);
      expect(copy.queue.uris, ['u2']);
    });

    test('store keeps a damaged file aside instead of crashing', () async {
      final dir = await Directory.systemTemp.createTemp('mediapro');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/user_data.json')..writeAsStringSync('{');
      final data = await UserDataStore(file).load();
      expect(data.playlists, isEmpty);
      expect(File('${file.path}.unreadable').existsSync(), isTrue);
    });

    test('playlists: create, add without duplicates, reorder, remove', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final c = container.read(userDataProvider.notifier);
      final id = c.createPlaylist('Mix');
      c
        ..addToPlaylist(id, ['a', 'b', 'c'])
        ..addToPlaylist(id, ['b', 'd'])
        ..reorderPlaylist(id, 0, 2);
      var p = container.read(userDataProvider).playlists.single;
      expect(p.uris, ['b', 'c', 'a', 'd']);
      c.removeFromPlaylist(id, 1);
      p = container.read(userDataProvider).playlists.single;
      expect(p.uris, ['b', 'a', 'd']);
      c.renamePlaylist(id, 'Evening');
      expect(container.read(userDataProvider).playlists.single.name, 'Evening');
      c.deletePlaylist(id);
      expect(container.read(userDataProvider).playlists, isEmpty);
    });

    test('favourites toggle and history is capped', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final c = container.read(userDataProvider.notifier)..toggleFavourite('x');
      expect(c.isFavourite('x'), isTrue);
      c.toggleFavourite('x');
      expect(c.isFavourite('x'), isFalse);
      for (var i = 0; i < UserData.maxRecent + 20; i++) {
        c.markPlayed('song$i');
      }
      final recent = container.read(userDataProvider).recentlyPlayed;
      expect(recent.length, UserData.maxRecent);
      expect(recent.first, 'song${UserData.maxRecent + 19}');
      c.clearHistory();
      expect(container.read(userDataProvider).recentlyPlayed, isEmpty);
    });
  });

  test('preferences migration removes the old fingerprint flag', () async {
    final prefs = await freshPreferences();
    await prefs.setBool(PrefKeys.vaultBiometric, true);
    await prefs.remove(PrefKeys.schema);
    await migratePreferences(prefs);
    expect(prefs.getBool(PrefKeys.vaultBiometric), isNull);
    expect(prefs.getInt(PrefKeys.schema), prefsSchemaVersion);
  });

  group('search and grouping', () {
    final song = testItem('track.mp3', MediaKind.audio, artist: 'Nina Simone');

    test('every word must match name, artist, album or folder', () {
      expect(matchesQuery(song, 'nina'), isTrue);
      expect(matchesQuery(song, 'simone track'), isTrue);
      expect(matchesQuery(song, 'simone jazz'), isFalse);
      expect(matchesQuery(song, 'download'), isTrue, reason: 'folder');
    });

    test('songs group by artist, sorted by name', () {
      final groups = groupSongs([
        testItem('b.mp3', MediaKind.audio, artist: 'Zed'),
        testItem('a.mp3', MediaKind.audio, artist: 'Abba'),
        testItem('c.mp3', MediaKind.audio, artist: 'Abba'),
      ], (s) => s.artist ?? 'Unknown');
      expect([for (final g in groups) g.name], ['Abba', 'Zed']);
      expect(groups.first.songs.length, 2);
    });
  });

  group('music player', () {
    late FakeAudioEngine engine;
    late ProviderContainer container;
    final songs = [
      testItem('one.mp3', MediaKind.audio),
      testItem('two.mp3', MediaKind.audio),
      testItem('three.mp3', MediaKind.audio),
    ];

    setUp(() async {
      engine = FakeAudioEngine();
      final prefs = await freshPreferences();
      container = ProviderContainer(
        overrides: [
          preferencesProvider.overrideWithValue(prefs),
          audioEngineProvider.overrideWithValue(engine),
          mediaSourceProvider.overrideWithValue(FakeMediaSource(songs)),
          permissionServiceProvider.overrideWithValue(FakePermissionService()),
        ],
      );
      addTearDown(container.dispose);
    });

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test('plays a queue, skips, and records history', () async {
      final c = container.read(audioControllerProvider.notifier);
      await c.playQueue(songs, 1);
      await settle();
      var s = container.read(audioControllerProvider);
      expect(s.current, songs[1]);
      expect(s.playing, isTrue);
      expect(s.hasNext, isTrue);

      await c.next();
      await settle();
      s = container.read(audioControllerProvider);
      expect(s.current, songs[2]);
      expect(s.hasNext, isFalse);
      final user = container.read(userDataProvider);
      expect(user.recentlyPlayed.first, songs[2].uri);
      expect(user.queue.uris, [for (final s in songs) s.uri]);
    });

    test('repeat cycles off → all → one and shuffle toggles', () async {
      final c = container.read(audioControllerProvider.notifier)..cycleRepeat();
      expect(engine.repeat, RepeatSetting.all);
      c.cycleRepeat();
      expect(engine.repeat, RepeatSetting.one);
      c.cycleRepeat();
      expect(engine.repeat, RepeatSetting.off);
      c.toggleShuffle();
      expect(engine.shuffle, isTrue);
    });

    test(
      'sleep timer can be set and cancelled; stop clears the queue',
      () async {
        final c = container.read(audioControllerProvider.notifier);
        await c.playQueue(songs, 0);
        c.setSleepTimer(const Duration(minutes: 15));
        expect(container.read(audioControllerProvider).sleep, isNotNull);
        c.setSleepTimer(null, cancel: true);
        expect(container.read(audioControllerProvider).sleep, isNull);
        await c.stop();
        await settle();
        expect(container.read(audioControllerProvider).current, isNull);
        expect(container.read(userDataProvider).queue.uris, isEmpty);
      },
    );
  });

  test('library cache survives a restart', () async {
    final dir = await Directory.systemTemp.createTemp('mediapro');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/library_cache.json');
    final library = MediaLibrary(
      access: AccessStatus.granted,
      videos: [testItem('clip.mp4', MediaKind.video)],
    );
    await LibraryCache(file).write(library);
    final reloaded = LibraryCache(file);
    await reloaded.load();
    final read = reloaded.read(AccessStatus.granted)!;
    expect(read.videos.single.name, 'clip.mp4');
    expect(reloaded.sizeBytes, greaterThan(0));
  });
}
