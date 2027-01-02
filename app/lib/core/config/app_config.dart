import 'feature_flags.dart';

enum AppEnvironment {
  dev,
  staging,
  prod;

  String get label => switch (this) {
    AppEnvironment.dev => 'dev',
    AppEnvironment.staging => 'staging',
    AppEnvironment.prod => 'prod',
  };

  static AppEnvironment parse(String raw) {
    return switch (raw.trim().toLowerCase()) {
      'prod' || 'production' => AppEnvironment.prod,
      'stage' || 'staging' => AppEnvironment.staging,
      _ => AppEnvironment.dev,
    };
  }
}

/// Build-time app configuration.
///
/// Override with:
/// `flutter run --dart-define=APP_ENV=dev --dart-define=FEATURE_VOICE=false`
/// to disable the on-by-default Voice features for a build (or
/// `FEATURE_VOICE=true` to be explicit), and optionally
/// `--dart-define=HELP_PHONE_NUMBER=+91...` to enable the assistant's
/// confirmed "call help" dial action.
class AppConfig {
  const AppConfig({
    required this.environment,
    required this.features,
    this.helpPhoneNumber = '',
    this.cloudGatewayUrl = '',
  });

  factory AppConfig.fromEnvironment() {
    return AppConfig(
      environment: AppEnvironment.parse(
        const String.fromEnvironment('APP_ENV', defaultValue: 'dev'),
      ),
      features: FeatureFlags.fromEnvironment(),
      helpPhoneNumber: const String.fromEnvironment('HELP_PHONE_NUMBER'),
      cloudGatewayUrl: const String.fromEnvironment('CLOUD_GATEWAY_URL').trim(),
    );
  }

  static const String appName = 'Local AI Notes';
  static const String appVersion = '1.0.0';

  /// Safe default used by tests and previews.
  static const AppConfig preview = AppConfig(
    environment: AppEnvironment.dev,
    features: FeatureFlags.disabled,
  );

  final AppEnvironment environment;
  final FeatureFlags features;

  /// Optional support/help line used by the assistant's confirmed dial action.
  /// Empty by default so no build dials a number nobody configured.
  final String helpPhoneNumber;

  /// Phase 5 cloud gateway base URL (`--dart-define=CLOUD_GATEWAY_URL=...`).
  /// Empty by default: cloud AI stays unconfigured (and sends nothing)
  /// until a gateway is set, even with `FEATURE_CLOUD_AI=true`.
  final String cloudGatewayUrl;

  bool get cloudConfigured => cloudGatewayUrl.isNotEmpty;

  bool get isProduction => environment == AppEnvironment.prod;
}
