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
/// `flutter run --dart-define=APP_ENV=dev --dart-define=FEATURE_VOICE=true`
class AppConfig {
  const AppConfig({required this.environment, required this.features});

  factory AppConfig.fromEnvironment() {
    return AppConfig(
      environment: AppEnvironment.parse(
        const String.fromEnvironment('APP_ENV', defaultValue: 'dev'),
      ),
      features: FeatureFlags.fromEnvironment(),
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

  bool get isProduction => environment == AppEnvironment.prod;
}
