import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../logging/app_logger.dart';
import '../services/app_notifications.dart';
import '../services/completion_feedback.dart';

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

/// Tab-tap haptics + model-completion vibration/ting (native, ringer-aware).
final completionFeedbackProvider = Provider<CompletionFeedback>((ref) {
  return MethodChannelCompletionFeedback();
});

/// Model-result notifications (transcription/generation/downloads).
final appNotificationsProvider = Provider<AppNotifications>((ref) {
  return MethodChannelAppNotifications();
});
