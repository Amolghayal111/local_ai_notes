/// How AI features are allowed to use the network.
enum AiMode {
  onDeviceOnly,
  cloudAllowed;

  String get label => switch (this) {
    AiMode.onDeviceOnly => 'On-device only',
    AiMode.cloudAllowed => 'Cloud allowed (opt-in)',
  };

  String get logValue => switch (this) {
    AiMode.onDeviceOnly => 'on_device_only',
    AiMode.cloudAllowed => 'cloud_allowed',
  };
}

/// In-memory settings state for Phase 0.
///
/// Persistence (Drift / secure storage) is added when the feature that owns
/// each setting is implemented. Voice input is on by default whenever
/// `FEATURE_VOICE` is enabled; the microphone only records while the user
/// holds the talk button.
class SettingsState {
  const SettingsState({
    this.aiMode = AiMode.onDeviceOnly,
    this.voiceEnabled = true,
    this.voiceCleanupEnabled = true,
  });

  final AiMode aiMode;
  final bool voiceEnabled;

  /// Applies the optional dictation cleanup (filler removal, capitalization,
  /// end punctuation) to transcripts before review. On by default.
  final bool voiceCleanupEnabled;

  SettingsState copyWith({
    AiMode? aiMode,
    bool? voiceEnabled,
    bool? voiceCleanupEnabled,
  }) {
    return SettingsState(
      aiMode: aiMode ?? this.aiMode,
      voiceEnabled: voiceEnabled ?? this.voiceEnabled,
      voiceCleanupEnabled: voiceCleanupEnabled ?? this.voiceCleanupEnabled,
    );
  }
}
