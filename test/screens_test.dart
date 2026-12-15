import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediapro/core/permissions/permission_service.dart';
import 'package:mediapro/features/library/domain/media_item.dart';
import 'package:mediapro/features/search/presentation/search_screen.dart';

import 'helpers.dart';

final _media = [
  testItem('Holiday.mp4', MediaKind.video, folder: 'DCIM/Camera'),
  testItem('Lecture.mp4', MediaKind.video, folder: 'Download', day: 2),
  testItem('Song A.mp3', MediaKind.audio, artist: 'Band', folder: 'Music'),
  testItem('Song B.mp3', MediaKind.audio, artist: 'Band', folder: 'Music'),
  testItem('Beach.jpg', MediaKind.image, folder: 'DCIM/Camera'),
];

Future<void> _tab(WidgetTester tester, String label) async {
  await tester.tap(inNavBar(label));
  await tester.pumpAndSettle();
}

void main() {
  group('accessibility', () {
    for (final tab in ['Home', 'Files', 'Player', 'Private', 'Settings']) {
      testWidgets('$tab meets tap target, label and contrast guidelines', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await pumpApp(tester, mediaAccess: AccessStatus.granted, media: _media);
        if (tab != 'Home') await _tab(tester, tab);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }

    testWidgets('screens lay out at 200% text size without overflow', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(tester, mediaAccess: AccessStatus.granted, media: _media);
      for (final tab in ['Files', 'Player', 'Private', 'Settings', 'Home']) {
        await _tab(tester, tab);
        expect(tester.takeException(), isNull, reason: tab);
      }
    });
  });

  group('player', () {
    testWidgets('music library has songs, albums, artists and playlists', (
      tester,
    ) async {
      final app = await pumpApp(
        tester,
        mediaAccess: AccessStatus.granted,
        media: _media,
      );
      await _tab(tester, 'Player');
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      expect(find.text('Songs'), findsOneWidget);
      expect(find.text('Song A'), findsOneWidget);

      await tester.tap(find.text('Song B'));
      await tester.pumpAndSettle();
      expect(app.audio.playing, isTrue);
      expect(app.audio.queue[app.audio.index].name, 'Song B.mp3');

      await tester.tap(find.text('Artists'));
      await tester.pumpAndSettle();
      // The artist group (the mini player shows the artist too).
      expect(find.text('Band'), findsWidgets);
      expect(find.text('2 songs'), findsOneWidget);

      await tester.ensureVisible(find.text('Playlists'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Playlists'));
      await tester.pumpAndSettle();
      expect(find.text('Favourites'), findsOneWidget);
    });

    testWidgets('network stream accepts only https', (tester) async {
      await pumpApp(tester, mediaAccess: AccessStatus.granted, media: _media);
      await _tab(tester, 'Player');
      await tester.tap(find.byTooltip('Open network stream'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).last,
        'http://x.test/a.mp4',
      );
      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Plain http is not supported'),
        findsOneWidget,
      );
    });

    testWidgets('long press shows actions for a video', (tester) async {
      await pumpApp(tester, mediaAccess: AccessStatus.granted, media: _media);
      await _tab(tester, 'Player');
      await tester.longPress(find.text('Holiday'));
      await tester.pumpAndSettle();
      expect(find.text('Move to Private Vault'), findsOneWidget);
      expect(find.text('Details'), findsOneWidget);
    });
  });

  group('search', () {
    testWidgets('finds media by artist and filters by type', (tester) async {
      await pumpApp(tester, mediaAccess: AccessStatus.granted, media: _media);
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'band');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      Finder inSearch(String text) => find.descendant(
        of: find.byType(SearchScreen),
        matching: find.text(text),
      );
      expect(inSearch('Song A'), findsOneWidget);
      expect(inSearch('Holiday'), findsNothing);

      await tester.enterText(find.byType(TextField).first, 'camera');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Photos'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Photos'));
      await tester.pumpAndSettle();
      expect(inSearch('Beach.jpg'), findsOneWidget);
      expect(inSearch('Holiday'), findsNothing);
    });
  });

  group('files and settings', () {
    testWidgets('Device shows storage tools and folder access', (tester) async {
      await pumpApp(tester, mediaAccess: AccessStatus.granted, media: _media);
      await _tab(tester, 'Files');
      await tester.tap(find.text('Device'));
      await tester.pumpAndSettle();
      expect(find.text('Open a folder'), findsOneWidget);
      expect(find.text('Storage analyzer'), findsOneWidget);

      await tester.tap(find.text('Storage analyzer'));
      await tester.pumpAndSettle();
      expect(find.text('Largest files'), findsOneWidget);
    });

    testWidgets('duplicate finder groups identical files', (tester) async {
      await pumpApp(
        tester,
        mediaAccess: AccessStatus.granted,
        media: [
          ..._media,
          testItem('Holiday (1).mp4', MediaKind.video, folder: 'Backup'),
        ],
      );
      await _tab(tester, 'Files');
      await tester.tap(find.text('Device'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find duplicates'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Find duplicates'));
      await tester.pumpAndSettle();
      expect(find.text('2 copies · 1.0 MB each'), findsOneWidget);
    });

    testWidgets('settings change and persist playback preferences', (
      tester,
    ) async {
      final app = await pumpApp(tester);
      await _tab(tester, 'Settings');
      await tester.ensureVisible(find.text('Gestures'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gestures'));
      await tester.pumpAndSettle();
      expect(app.prefs.getBool('playback.gestures'), isFalse);
    });
  });
}
