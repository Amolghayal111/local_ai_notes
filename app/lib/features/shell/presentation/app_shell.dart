import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';

/// Root shell with the primary destinations.
///
/// Branch order is fixed: Notes (0), Voice (1), Assistant (2), Settings (3).
/// The Voice destination and its branch are shown by default and are hidden
/// only when a build disables `FEATURE_VOICE`, leaving the three-tab layout.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const List<int> _branchesWithoutVoice = [0, 2, 3];
  static const List<int> _branchesWithVoice = [0, 1, 2, 3];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final voiceEnabled = ref.watch(
      appConfigProvider.select((config) => config.features.voice),
    );
    final visibleBranches = voiceEnabled
        ? _branchesWithVoice
        : _branchesWithoutVoice;
    final selectedVisibleIndex = visibleBranches.indexOf(
      navigationShell.currentIndex,
    );

    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedVisibleIndex < 0 ? 0 : selectedVisibleIndex,
        onDestinationSelected: (int visibleIndex) {
          // Tiny haptic tick on every tab tap.
          unawaited(ref.read(completionFeedbackProvider).playTabTap());
          final branchIndex = visibleBranches[visibleIndex];
          navigationShell.goBranch(
            branchIndex,
            initialLocation: branchIndex == navigationShell.currentIndex,
          );
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.sticky_note_2_outlined),
            selectedIcon: Icon(Icons.sticky_note_2),
            label: 'Notes',
          ),
          if (voiceEnabled)
            const NavigationDestination(
              icon: Icon(Icons.mic_none_outlined),
              selectedIcon: Icon(Icons.mic),
              label: 'Voice',
            ),
          const NavigationDestination(
            icon: Icon(Icons.auto_awesome_outlined),
            selectedIcon: Icon(Icons.auto_awesome),
            label: 'Assistant',
          ),
          const NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
