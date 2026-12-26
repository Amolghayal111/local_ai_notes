/// Compile-time feature flags for Local AI Notes.
///
/// Every optional AI/cloud/sync feature is disabled by default. Flags can be
/// enabled per build with `--dart-define=FEATURE_<NAME>=true`.
class FeatureFlags {
  const FeatureFlags({
    this.cloudAi = false,
    this.sync = false,
    this.voice = false,
    this.localModel = false,
  });

  factory FeatureFlags.fromEnvironment() {
    return const FeatureFlags(
      cloudAi: bool.fromEnvironment('FEATURE_CLOUD_AI'),
      sync: bool.fromEnvironment('FEATURE_SYNC'),
      voice: bool.fromEnvironment('FEATURE_VOICE'),
      localModel: bool.fromEnvironment('FEATURE_LOCAL_MODEL'),
    );
  }

  /// Default flags for a local-only build.
  static const FeatureFlags disabled = FeatureFlags();

  /// Opt-in cloud AI gateway (Phase 5).
  final bool cloudAi;

  /// Opt-in cross-device sync (Phase 6).
  final bool sync;

  /// Push-to-talk voice capture (Phase 3).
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
