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
/// each setting is implemented.
class SettingsState {
  const SettingsState({
    this.aiMode = AiMode.onDeviceOnly,
    this.voiceEnabled = false,
  });

  final AiMode aiMode;
  final bool voiceEnabled;

  SettingsState copyWith({AiMode? aiMode, bool? voiceEnabled}) {
    return SettingsState(
      aiMode: aiMode ?? this.aiMode,
      voiceEnabled: voiceEnabled ?? this.voiceEnabled,
    );
  }
}
