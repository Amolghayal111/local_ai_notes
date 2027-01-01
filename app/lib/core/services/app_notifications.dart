import 'package:flutter/services.dart';

/// Short preview of [text] for a completion notification.
String notificationPreview(String text, {int maxLength = 100}) {
  final compact = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (compact.length <= maxLength) {
    return compact;
  }
  return '${compact.substring(0, maxLength).trimRight()}…';
}

/// Shows "model work finished" notifications.
///
/// The app process keeps running while the user is simply away from the
/// screen (home button / recents), so in-flight transcription or chat
/// generation still completes and posts its notification then. If the
/// OS kills the process, no Dart work can finish — nothing is faked.
/// Implementations must never throw.
abstract interface class AppNotifications {
  Future<void> showCompletion({required String title, required String body});

  /// Starts the foreground "model working" service so long model work
  /// (download/generation/transcription) keeps running — and can post
  /// its completion notification — even if the user leaves the app.
  /// Also requests the notification permission on first use (foreground
  /// only, while the user can see the system dialog). Best-effort.
  Future<void> beginModelWork(String title);

  /// Stops the foreground model-work service started by [beginModelWork].
  Future<void> endModelWork();
}

/// [AppNotifications] over the `local_ai_notes/device` platform channel
/// (implemented in `MainActivity.kt` / `AppDelegate.swift`).
class MethodChannelAppNotifications implements AppNotifications {
  static const MethodChannel _channel = MethodChannel('local_ai_notes/device');

  @override
  Future<void> showCompletion({
    required String title,
    required String body,
  }) async {
    try {
      await _channel.invokeMethod<void>('showCompletionNotification', {
        'title': title,
        'body': body,
      });
    } catch (_) {
      // No platform handler (tests/desktop): notifications are optional.
    }
  }

  @override
  Future<void> beginModelWork(String title) async {
    try {
      await _channel.invokeMethod<void>('beginModelWork', {'title': title});
    } catch (_) {
      // Foreground service is best-effort; work continues without it.
    }
  }

  @override
  Future<void> endModelWork() async {
    try {
      await _channel.invokeMethod<void>('endModelWork');
    } catch (_) {
      // Nothing to clean up if the platform never started it.
    }
  }
}

/// No-op notifications for tests/previews.
class SilentAppNotifications implements AppNotifications {
  const SilentAppNotifications();

  @override
  Future<void> showCompletion({
    required String title,
    required String body,
  }) async {}

  @override
  Future<void> beginModelWork(String title) async {}

  @override
  Future<void> endModelWork() async {}
}
