import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/core/config/app_config.dart';
import 'package:local_ai_notes/core/config/feature_flags.dart';

void main() {
  group('AppEnvironment.parse', () {
    test('parses known environment names case-insensitively', () {
      expect(AppEnvironment.parse('dev'), AppEnvironment.dev);
      expect(AppEnvironment.parse('STAGING'), AppEnvironment.staging);
      expect(AppEnvironment.parse('Prod'), AppEnvironment.prod);
    });

    test('falls back to dev for unknown or missing values', () {
      expect(AppEnvironment.parse(''), AppEnvironment.dev);
      expect(AppEnvironment.parse('qa'), AppEnvironment.dev);
      expect(AppEnvironment.parse('  '), AppEnvironment.dev);
    });
  });

  group('AppConfig', () {
    test('feature flags enable voice and local model by default', () {
      const defaults = FeatureFlags();
      expect(defaults.voice, isTrue);
      expect(defaults.localModel, isTrue);
      expect(defaults.cloudAi, isFalse);
      expect(defaults.sync, isFalse);
      expect(FeatureFlags.fromEnvironment(), defaults);
      expect(FeatureFlags.disabled.voice, isFalse);
      expect(FeatureFlags.disabled.localModel, isFalse);
    });

    test('preview config keeps every optional feature flag off', () {
      const config = AppConfig.preview;
      expect(config.environment, AppEnvironment.dev);
      expect(config.features.cloudAi, isFalse);
      expect(config.features.sync, isFalse);
      expect(config.features.voice, isFalse);
      expect(config.features.localModel, isFalse);
      expect(config.isProduction, isFalse);
    });

    test('fromEnvironment defaults to dev with Voice and local model on', () {
      final defaults = AppConfig.fromEnvironment();
      expect(defaults.environment, AppEnvironment.dev);
      expect(defaults.features, const FeatureFlags());
      expect(defaults.features.cloudAi, isFalse);
      expect(defaults.features.sync, isFalse);
      expect(defaults.features.voice, isTrue);
      expect(defaults.features.localModel, isTrue);
    });
  });
}
