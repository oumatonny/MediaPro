import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/permissions/permission_service.dart';
import '../../features/library/application/media_library.dart';
import '../../features/player/presentation/now_playing.dart';
import '../../features/vault/presentation/vault_session.dart';
import '../theme/app_colors.dart';

class _Destination {
  const _Destination(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const _destinations = [
  _Destination('Home', Icons.home_outlined, Icons.home_rounded),
  _Destination('Files', Icons.folder_outlined, Icons.folder_rounded),
  _Destination(
    'Player',
    Icons.play_circle_outline_rounded,
    Icons.play_circle_rounded,
  ),
  _Destination('Private', Icons.lock_outline_rounded, Icons.lock_rounded),
  _Destination('Settings', Icons.settings_outlined, Icons.settings_rounded),
];

/// Top-level scaffold hosting the five main destinations.
///
/// Uses a bottom [NavigationBar] on phones in portrait and a
/// [NavigationRail] when the window is wide (landscape / large phones), so
/// content is never squeezed by a bottom bar in landscape.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  /// Width above which the side rail replaces the bottom bar.
  static const railBreakpoint = 640.0;

  /// Branch index of the Private tab (see router.dart).
  static const vaultIndex = 3;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Photos taken, music downloaded or access changed in Android settings
    // while the app was in the background show up on return.
    _lifecycle = AppLifecycleListener(
      onResume: () => ref
        ..invalidate(mediaLibraryProvider)
        ..invalidate(accessStatusProvider),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    const vaultIndex = AppShell.vaultIndex;
    void select(int index) {
      // Leaving the Private tab locks the vault.
      if (shell.currentIndex == vaultIndex && index != vaultIndex) {
        ref.read(vaultSessionProvider.notifier).lock();
      }
      // Re-selecting the current tab returns it to its root screen.
      shell.goBranch(index, initialLocation: index == shell.currentIndex);
    }

    final useRail =
        MediaQuery.sizeOf(context).width >= AppShell.railBreakpoint;

    if (useRail) {
      return Scaffold(
        body: Row(
          children: [
            SafeArea(
              right: false,
              child: NavigationRail(
                selectedIndex: shell.currentIndex,
                onDestinationSelected: select,
                labelType: NavigationRailLabelType.all,
                destinations: [
                  for (final d in _destinations)
                    NavigationRailDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selectedIcon),
                      label: Text(d.label),
                    ),
                ],
              ),
            ),
            VerticalDivider(width: 1, color: AppPalette.of(context).divider),
            Expanded(
              child: Column(
                children: [
                  Expanded(child: shell),
                  const MiniPlayer(),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: shell,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayer(),
          NavigationBar(
            selectedIndex: shell.currentIndex,
            onDestinationSelected: select,
            destinations: [
              for (final d in _destinations)
                NavigationDestination(
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selectedIcon),
                  label: d.label,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
