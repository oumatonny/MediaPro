import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'core/errors/error_handling.dart';
import 'core/storage/preferences.dart';

void main() {
  runGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    installErrorHandlers();

    final prefs = await loadPreferences();

    runApp(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(prefs)],
        child: const MediaProApp(),
      ),
    );
  });
}
