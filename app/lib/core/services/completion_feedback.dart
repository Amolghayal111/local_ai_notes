import 'package:flutter/services.dart';

/// Short tactile/audible feedback for navigation and model completion.
///
/// - Tab taps: a tiny haptic tick on every bottom-navigation tap.
/// - Completion (a speech/chat model finished working): a small
///   vibration plus a short notification "ting" when the device ringer
///   is in normal mode; vibration only in vibrate mode; nothing at all
///   in silent mode. The ringer-mode decision is made natively
///   (Android `AudioManager.ringerMode`; iOS has no public API for the
///   silent switch, so it always vibrates + plays a system sound —
///   a documented platform limitation).
/// Implementations must never throw: feedback is best-effort only.
abstract interface class CompletionFeedback {
  Future<void> playTabTap();
  Future<void> playCompletion();
}

/// [CompletionFeedback] over the `local_ai_notes/device` platform channel
/// (implemented in `MainActivity.kt` / `AppDelegate.swift`).
class MethodChannelCompletionFeedback implements CompletionFeedback {
  static const MethodChannel _channel = MethodChannel('local_ai_notes/device');

  @override
  Future<void> playTabTap() async {
    try {
      await _channel.invokeMethod<void>('vibrateShort');
    } catch (_) {
      // No platform handler (tests/desktop): feedback is optional.
    }
  }

  @override
  Future<void> playCompletion() async {
    try {
      await _channel.invokeMethod<void>('playCompletionFeedback');
    } catch (_) {
      // No platform handler (tests/desktop): feedback is optional.
    }
  }
}

/// No-op feedback for tests/previews that do not care about haptics.
class SilentCompletionFeedback implements CompletionFeedback {
  const SilentCompletionFeedback();

  @override
  Future<void> playTabTap() async {}

  @override
  Future<void> playCompletion() async {}
}
