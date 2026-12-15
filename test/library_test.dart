import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediapro/core/permissions/permission_service.dart';
import 'package:mediapro/core/storage/preferences.dart';
import 'package:mediapro/features/library/application/media_library.dart';
import 'package:mediapro/features/library/domain/media_item.dart';

import 'helpers.dart';

final _media = [
  testItem('Holiday.mp4', MediaKind.video, folder: 'DCIM/Camera', day: 3),
  testItem('Lecture.mkv', MediaKind.video, folder: 'Download', day: 1),
  testItem('Song A.mp3', MediaKind.audio, folder: 'Music', artist: 'Ana'),
  testItem('Beach.jpg', MediaKind.image, folder: 'DCIM/Camera', day: 2),
];

void main() {
  group('library model', () {
    test('sorts and searches by name, tags and date', () {
      expect(sortAndFilter(_media).map((i) => i.name).first, 'Holiday.mp4');
      expect(
        sortAndFilter(_media, sort: MediaSort.name).map((i) => i.name).first,
        'Beach.jpg',
      );
      expect(sortAndFilter(_media, query: 'ana').map((i) => i.name), [
        'Song A.mp3',
      ]);
    });

    test('groups media into folders, newest first', () {
      final library = MediaLibrary(
        access: AccessStatus.granted,
        videos: _media.where((i) => i.kind == MediaKind.video).toList(),
        audio: _media.where((i) => i.kind == MediaKind.audio).toList(),
        images: _media.where((i) => i.kind == MediaKind.image).toList(),
      );
      final camera = library.folders.first;
      expect(camera.name, 'Camera');
      expect(camera.count(MediaKind.video), 1);
      expect(camera.count(MediaKind.image), 1);
      expect(library.folders.map((f) => f.name), contains('Music'));
    });

    test('parses MediaStore rows and hides "<unknown>" tags', () {
      final item = MediaItem.fromMap(MediaKind.audio, {
        'uri': 'content://media/external/audio/media/7',
        'name': 'track.mp3',
        'title': 'Track',
        'artist': '<unknown>',
        'dateAdded': 1700000000,
        'duration': 61000,
        'folder': 'Music/Albums',
      });
      expect(item.artist, isNull);
      expect(item.displayTitle, 'Track');
      expect(item.folderName, 'Albums');
      expect(formatDuration(item.duration), '1:01');
    });
  });

  group('library screens', () {
    testWidgets('without access, Player offers to allow it', (tester) async {
      final app = await pumpApp(tester, media: _media);
      await tester.tap(inNavBar('Player'));
      await tester.pumpAndSettle();

      expect(find.text('Allow access to see your videos'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Allow access'));
      await tester.pumpAndSettle();

      expect(app.permissions.mediaRequests, 1);
      expect(find.text('Holiday'), findsOneWidget);
      expect(find.text('Lecture'), findsOneWidget);
    });

    testWidgets('Player lists videos and music', (tester) async {
      await pumpApp(tester, mediaAccess: AccessStatus.granted, media: _media);
      await tester.tap(inNavBar('Player'));
      await tester.pumpAndSettle();
      expect(find.text('Holiday'), findsOneWidget);

      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      expect(find.text('Song A'), findsOneWidget);
      expect(find.textContaining('Ana'), findsOneWidget);
    });

    testWidgets('search filters the list', (tester) async {
      await pumpApp(tester, mediaAccess: AccessStatus.granted, media: _media);
      await tester.tap(inNavBar('Player'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'lect');
      await tester.pumpAndSettle();
      expect(find.text('Lecture'), findsOneWidget);
      expect(find.text('Holiday'), findsNothing);
    });

    testWidgets('Files shows folders and opens one', (tester) async {
      await pumpApp(tester, mediaAccess: AccessStatus.granted, media: _media);
      await tester.tap(inNavBar('Files'));
      await tester.pumpAndSettle();

      expect(find.text('Camera'), findsOneWidget);
      expect(find.text('1 videos · 1 photos'), findsOneWidget);
      await tester.tap(find.text('Camera'));
      await tester.pumpAndSettle();
      expect(find.text('DCIM/Camera'), findsOneWidget);
      expect(find.text('Holiday'), findsOneWidget);
      expect(find.text('Beach.jpg'), findsOneWidget);
    });

    testWidgets('Home shows real counts and recent items', (tester) async {
      await pumpApp(tester, mediaAccess: AccessStatus.granted, media: _media);
      expect(find.text('2 videos · 1 songs · 1 photos'), findsOneWidget);
      expect(find.text('Recently added'), findsOneWidget);
    });

    testWidgets('empty library says so honestly', (tester) async {
      await pumpApp(tester, mediaAccess: AccessStatus.granted);
      await tester.tap(inNavBar('Player'));
      await tester.pumpAndSettle();
      expect(find.text('No videos found'), findsOneWidget);
    });
  });

  test('library provider reports no access without querying', () async {
    final prefs = await freshPreferences();
    final container = ProviderContainer(
      overrides: [
        preferencesProvider.overrideWithValue(prefs),
        permissionServiceProvider.overrideWithValue(FakePermissionService()),
      ],
    );
    addTearDown(container.dispose);
    final lib = await container.read(mediaLibraryProvider.future);
    expect(lib.hasAccess, isFalse);
    expect(lib.isEmpty, isTrue);
  });
}
