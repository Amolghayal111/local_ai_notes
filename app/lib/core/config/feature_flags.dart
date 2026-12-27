/// Compile-time feature flags for Local AI Notes.
///
/// Voice dictation is enabled by default and can be turned off per build with
/// `--dart-define=FEATURE_VOICE=false`. The optional cloud, sync, and
/// on-device model features remain disabled by default and can be enabled with
/// `--dart-define=FEATURE_<NAME>=true`.
class FeatureFlags {
  const FeatureFlags({
    this.cloudAi = false,
    this.sync = false,
    this.voice = true,
    this.localModel = false,
  });

  factory FeatureFlags.fromEnvironment() {
    return const FeatureFlags(
      cloudAi: bool.fromEnvironment('FEATURE_CLOUD_AI'),
      sync: bool.fromEnvironment('FEATURE_SYNC'),
      voice: bool.fromEnvironment('FEATURE_VOICE', defaultValue: true),
      localModel: bool.fromEnvironment('FEATURE_LOCAL_MODEL'),
    );
  }

  /// Every optional feature off (used by previews and flag-off tests).
  static const FeatureFlags disabled = FeatureFlags(voice: false);

  /// Opt-in cloud AI gateway (Phase 5).
  final bool cloudAi;

  /// Opt-in cross-device sync (Phase 6).
  final bool sync;

  /// Push-to-talk voice capture (Phase 3). On by default.
  final bool voice;

  /// On-device LLM / embedding models (Phase 4).
  final bool localModel;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is FeatureFlags &&
            cloudAi == other.cloudAi &&
            sync == other.sync &&
            voice == other.voice &&
            localModel == other.localModel;
  }

  @override
  int get hashCode => Object.hash(cloudAi, sync, voice, localModel);
}
