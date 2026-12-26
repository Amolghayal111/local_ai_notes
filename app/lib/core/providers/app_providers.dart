import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../logging/app_logger.dart';

/// Replaced in `main()` with the compile-time configuration and in tests with
/// deterministic overrides.
final appConfigProvider = Provider<AppConfig>((ref) {
  return AppConfig.fromEnvironment();
});

/// Application-wide privacy-safe logger. The root logger is installed in
/// `main()` before the widget tree starts.
final appLoggerProvider = Provider<AppLogger>((ref) {
  return AppLogger(name: 'local_ai_notes');
});
