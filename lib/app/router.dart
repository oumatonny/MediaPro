import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/storage/preferences.dart';
import '../features/files/presentation/files_screen.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/library/domain/media_item.dart';
import '../features/library/presentation/photo_viewer_screen.dart';
import '../features/onboarding/presentation/onboarding_screen.dart';
import '../features/player/presentation/now_playing.dart';
import '../features/player/presentation/player_screen.dart';
import '../features/player/presentation/video_player_screen.dart';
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

  /// Media folder inside the Files tab (extra: [MediaFolder]).
  static const folder = '/files/folder';

  /// Full-screen viewers (extra: [PlaybackRequest]).
  static const watch = '/watch';
  static const photo = '/photo';
  static const nowPlaying = NowPlayingScreen.path;
}

GoRouter createRouter({required bool showOnboarding}) {
  return GoRouter(
    initialLocation: showOnboarding ? AppRoutes.welcome : AppRoutes.home,
    routes: [
      GoRoute(
        path: AppRoutes.welcome,
        builder: (context, state) => const OnboardingScreen(),
      ),
      // Viewers sit above the shell (no navigation bar). Their list is passed
      // in memory; if it is missing (e.g. after the app was restarted on
      // this route) go back to the library instead of showing nothing.
      GoRoute(
        path: AppRoutes.watch,
        redirect: (context, state) =>
            state.extra is PlaybackRequest ? null : AppRoutes.player,
        builder: (context, state) =>
            VideoPlayerScreen(request: state.extra! as PlaybackRequest),
      ),
      GoRoute(
        path: AppRoutes.photo,
        redirect: (context, state) =>
            state.extra is PlaybackRequest ? null : AppRoutes.files,
        builder: (context, state) =>
            PhotoViewerScreen(request: state.extra! as PlaybackRequest),
      ),
      GoRoute(
        path: AppRoutes.nowPlaying,
        builder: (context, state) => const NowPlayingScreen(),
      ),
      // Each branch keeps its own navigator, so a tab's stack and scroll
      // position survive switching tabs (design.md §3 global rules).
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          _branch(AppRoutes.home, const HomeScreen()),
          _branch(
            AppRoutes.files,
            const FilesScreen(),
            routes: [
              GoRoute(
                path: 'folder',
                redirect: (context, state) =>
                    state.extra is MediaFolder ? null : AppRoutes.files,
                builder: (context, state) =>
                    FolderScreen(folder: state.extra! as MediaFolder),
              ),
            ],
          ),
          _branch(AppRoutes.player, const PlayerScreen()),
          _branch(AppRoutes.vault, const VaultScreen()),
          _branch(AppRoutes.settings, const SettingsScreen()),
        ],
      ),
    ],
  );
}

StatefulShellBranch _branch(
  String path,
  Widget screen, {
  List<RouteBase> routes = const [],
}) {
  return StatefulShellBranch(
    routes: [
      GoRoute(path: path, builder: (context, state) => screen, routes: routes),
    ],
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
