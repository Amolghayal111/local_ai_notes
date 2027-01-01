import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/config/app_config.dart';
import 'core/providers/app_providers.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/settings/application/settings_controller.dart';
import 'features/settings/presentation/app_update_dialog.dart';

class LocalAiNotesApp extends ConsumerStatefulWidget {
  const LocalAiNotesApp({super.key});

  @override
  ConsumerState<LocalAiNotesApp> createState() => _LocalAiNotesAppState();
}

class _LocalAiNotesAppState extends ConsumerState<LocalAiNotesApp> {
  bool _updateChecked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoCheckUpdates());
  }

  /// Silent startup update check (Settings → App updates controls it).
  /// Shows the update dialog only when a newer release exists; with
  /// automatic installs on, goes straight to download + installer.
  Future<void> _autoCheckUpdates() async {
    if (_updateChecked) {
      return;
    }
    _updateChecked = true;
    final settings = ref.read(settingsControllerProvider);
    if (!settings.autoCheckUpdates) {
      return;
    }
    final info = await ref.read(appUpdateServiceProvider).checkForUpdate();
    if (info == null || !mounted) {
      return;
    }
    final dialogContext = appNavigatorKey.currentContext;
    if (dialogContext == null || !dialogContext.mounted) {
      return;
    }
    await showUpdateDialog(
      dialogContext,
      ref,
      info,
      autoStart: settings.autoInstallUpdates,
    );
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      routerConfig: router,
    );
  }
}
