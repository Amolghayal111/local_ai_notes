import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/assistant/presentation/assistant_page.dart';
import '../../features/cloud/presentation/cloud_page.dart';
import '../../features/notes/presentation/note_editor_page.dart';
import '../../features/notes/presentation/notes_list_page.dart';
import '../../features/settings/presentation/chat_models_page.dart';
import '../../features/settings/presentation/settings_page.dart';
import '../../features/shell/presentation/app_shell.dart';
import '../../features/voice/presentation/voice_models_page.dart';
import '../../features/voice/presentation/voice_page.dart';
import '../providers/app_providers.dart';
import 'app_routes.dart';

/// Root navigator key, exposed so app-level dialogs (update checks)
/// can be shown above the router from outside the widget tree.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'app',
);

/// Application router with a persistent bottom-navigation shell.
///
/// Primary tabs live inside [StatefulShellRoute]; full-screen pages such as the
/// note editor are declared at the root navigator so the tab bar is hidden.
final appRouterProvider = Provider<GoRouter>((ref) {
  final rootNavigatorKey = appNavigatorKey;
  final logger = ref.read(appLoggerProvider);

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: AppRoutes.notes,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.notes,
                name: 'notes',
                builder: (context, state) => const NotesListPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.voice,
                name: 'voice',
                builder: (context, state) => const VoicePage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.assistant,
                name: 'assistant',
                builder: (context, state) => const AssistantPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.settings,
                name: 'settings',
                builder: (context, state) => const SettingsPage(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.chatModels,
        name: 'chat_models',
        builder: (context, state) => const ChatModelsPage(),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.models,
        name: 'models',
        builder: (context, state) => const VoiceModelsPage(),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.cloud,
        name: 'cloud',
        builder: (context, state) => const CloudPage(),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.newNote,
        name: 'new_note',
        builder: (context, state) => const NoteEditorPage(),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: AppRoutes.noteDetail,
        name: 'edit_note',
        builder: (context, state) =>
            NoteEditorPage(noteId: state.pathParameters['noteId']),
      ),
    ],
  );

  logger.info('router.initialized', {'route': AppRoutes.notes});
  ref.onDispose(router.dispose);
  return router;
});
