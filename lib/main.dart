import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'core/errors/error_handling.dart';
import 'core/storage/preferences.dart';
import 'core/storage/user_data.dart';
import 'features/library/application/media_library.dart';
import 'features/player/application/audio_engine.dart';

void main() {
  runGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    installErrorHandlers();

    final support = await getApplicationSupportDirectory();
    final userStore = UserDataStore(File('${support.path}/user_data.json'));
    final cache = LibraryCache(File('${support.path}/library_cache.json'));
    final (prefs, userData, audio, _) = await (
      loadPreferences(),
      userStore.load(),
      MediaProAudioHandler.start(),
      cache.load(),
    ).wait;

    runApp(
      ProviderScope(
        overrides: [
          preferencesProvider.overrideWithValue(prefs),
          userDataStoreProvider.overrideWithValue(userStore),
          initialUserDataProvider.overrideWithValue(userData),
          libraryCacheProvider.overrideWithValue(cache),
          audioEngineProvider.overrideWithValue(audio),
        ],
        child: const MediaProApp(),
      ),
    );
  });
}
