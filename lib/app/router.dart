import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/storage/preferences.dart';
import '../features/files/presentation/files_screen.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/onboarding/presentation/onboarding_screen.dart';
import '../features/player/presentation/player_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/vault/presentation/vault_screen.dart';
import 'shell/app_shell.dart';

/// Route paths for the five main destinations (design.md §3).
abstract final class AppRoutes {
  static const welcome = '/welcome';
  static const home = '/home';
  static const files = '/files';
  static const player = '/player';
  static const vault = '/private';
  static const settings = '/settings';
}

GoRouter createRouter({required bool showOnboarding}) {
  return GoRouter(
    initialLocation: showOnboarding ? AppRoutes.welcome : AppRoutes.home,
    routes: [
      GoRoute(
        path: AppRoutes.welcome,
        builder: (context, state) => const OnboardingScreen(),
      ),
      // Each branch keeps its own navigator, so a tab's stack and scroll
      // position survive switching tabs (design.md §3 global rules).
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          _branch(AppRoutes.home, const HomeScreen()),
          _branch(AppRoutes.files, const FilesScreen()),
          _branch(AppRoutes.player, const PlayerScreen()),
          _branch(AppRoutes.vault, const VaultScreen()),
          _branch(AppRoutes.settings, const SettingsScreen()),
        ],
      ),
    ],
  );
}

StatefulShellBranch _branch(String path, Widget screen) {
  return StatefulShellBranch(
    routes: [GoRoute(path: path, builder: (context, state) => screen)],
  );
}

final routerProvider = Provider<GoRouter>((ref) {
  // Read once: the router is created at startup and must not be rebuilt when
  // onboarding completes.
  final prefs = ref.read(preferencesProvider);
  final router = createRouter(
    showOnboarding: !(prefs.getBool(PrefKeys.onboardingComplete) ?? false),
  );
  ref.onDispose(router.dispose);
  return router;
});
