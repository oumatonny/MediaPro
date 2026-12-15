import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediapro/core/storage/preferences.dart';

import 'helpers.dart';

void main() {
  testWidgets('launches on Home with five destinations', (tester) async {
    await pumpApp(tester);

    expect(find.byType(NavigationBar), findsOneWidget);
    for (final label in ['Home', 'Files', 'Player', 'Private', 'Settings']) {
      expect(inNavBar(label), findsOneWidget);
    }
    expect(find.text('Quick access'), findsOneWidget);
  });

  testWidgets('bottom navigation switches destinations', (tester) async {
    await pumpApp(tester);

    await tester.tap(inNavBar('Private'));
    await tester.pumpAndSettle();
    expect(find.text('Protect your Private Vault'), findsOneWidget);

    await tester.tap(inNavBar('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);
  });

  testWidgets('home quick tile navigates to Files', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.bySemanticsLabel('Open Files'));
    await tester.pumpAndSettle();
    expect(find.text('Folder access is not set up yet'), findsOneWidget);
  });

  testWidgets('wide layout uses a navigation rail', (tester) async {
    await pumpApp(tester, size: const Size(900, 420));

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  group('first launch', () {
    testWidgets('asks for access, then opens Home', (tester) async {
      final app = await pumpApp(tester, onboardingComplete: false);

      expect(find.text('Play. Manage. Secure.'), findsOneWidget);
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();

      expect(find.text('Allow access'), findsWidgets);
      await tester.tap(find.widgetWithText(FilledButton, 'Allow access'));
      await tester.pumpAndSettle();

      expect(app.permissions.mediaRequests, 1);
      expect(app.permissions.notificationRequests, 1);
      expect(find.text('Quick access'), findsOneWidget);
      expect(app.prefs.getBool(PrefKeys.onboardingComplete), isTrue);
    });

    testWidgets('"Not now" skips the permission prompts', (tester) async {
      final app = await pumpApp(tester, onboardingComplete: false);

      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      expect(app.permissions.mediaRequests, 0);
      expect(find.text('Quick access'), findsOneWidget);
    });
  });
}
