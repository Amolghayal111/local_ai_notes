import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/errors/app_error_handler.dart';
import 'core/logging/app_logger.dart';
import 'core/providers/app_providers.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final config = AppConfig.fromEnvironment();
  final logger = AppLogger(name: 'local_ai_notes');

  AppErrorHandler(logger: logger).install();
  logger.info('app.start', {
    'environment': config.environment.label,
    'phase': 'phase0',
  });

  runApp(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        appLoggerProvider.overrideWithValue(logger),
      ],
      child: const LocalAiNotesApp(),
    ),
  );
}
