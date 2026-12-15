import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediapro/app/theme/theme_presets.dart';
import 'package:mediapro/core/storage/preferences.dart';
import 'package:mediapro/features/settings/data/theme_repository.dart';
import 'package:mediapro/features/settings/presentation/theme_controller.dart';

import 'helpers.dart';

void main() {
  group('theme presets (widget)', () {
    testWidgets('mode choice is applied and persisted', (tester) async {
      final app = await pumpApp(tester);
      await tester.tap(inNavBar('Settings'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();

      final material = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(material.themeMode, ThemeMode.light);
      expect(app.prefs.getString(PrefKeys.themeMode), 'light');
    });

    testWidgets('choosing a preset recolours the app and is saved', (
      tester,
    ) async {
      final app = await pumpApp(tester);
      await tester.tap(inNavBar('Settings'));
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('Emerald theme'));
      await tester.pumpAndSettle();

      final material = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(
        material.darkTheme!.colorScheme.primary,
        ThemePresets.emerald.primary,
      );
      expect(app.prefs.getString(PrefKeys.themePreset), 'emerald');
    });
  });

  group('image theme (controller)', () {
    late Directory temp;
    late ProviderContainer container;
    late String sourceImage;
    String? pickResult;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('mediapro_theme_test');
      sourceImage = '${temp.path}/photo.png';
      await File(sourceImage).writeAsBytes([1, 2, 3]);
      pickResult = sourceImage;
      final prefs = await freshPreferences();
      container = ProviderContainer(
        overrides: [
          preferencesProvider.overrideWithValue(prefs),
          themeRepositoryProvider.overrideWithValue(
            ThemeRepository(
              prefs,
              storageDir: () async => Directory('${temp.path}/support'),
            ),
          ),
          pickImageProvider.overrideWithValue(() async => pickResult),
          extractColorsProvider.overrideWithValue(
            (path) async => (
              primary: const Color(0xFFE11D48),
              secondary: const Color(0xFF14B8A6),
            ),
          ),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await temp.delete(recursive: true);
    });

    test('picking an image stores a private copy and applies it', () async {
      final controller = container.read(themeControllerProvider.notifier);
      expect(await controller.pickImage(), ImageThemeResult.applied);

      final s = container.read(themeControllerProvider);
      expect(s.usesImage, isTrue);
      expect(s.presetId, ThemePresets.customId);
      expect(s.spec.primary, const Color(0xFFE11D48));
      expect(s.image!.path, startsWith('${temp.path}/support/theme/'));
      expect(File(s.image!.path).existsSync(), isTrue);
    });

    test('the image theme survives a restart', () async {
      await container.read(themeControllerProvider.notifier).pickImage();
      container.read(themeControllerProvider.notifier).previewDim(0.7);
      await container.read(themeControllerProvider.notifier).saveDim();

      final restored = container.read(themeRepositoryProvider).read();
      expect(restored.usesImage, isTrue);
      expect(restored.image!.dim, closeTo(0.7, 1e-9));
    });

    test('removing the image deletes it and returns to the default', () async {
      final controller = container.read(themeControllerProvider.notifier);
      await controller.pickImage();
      final path = container.read(themeControllerProvider).image!.path;

      await controller.removeImage();

      final s = container.read(themeControllerProvider);
      expect(s.image, isNull);
      expect(s.presetId, ThemePresets.defaultId);
      expect(File(path).existsSync(), isFalse);
    });

    test('cancelling the picker changes nothing', () async {
      pickResult = null;
      expect(
        await container.read(themeControllerProvider.notifier).pickImage(),
        ImageThemeResult.cancelled,
      );
      expect(container.read(themeControllerProvider).usesImage, isFalse);
    });
  });
}
