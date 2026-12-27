import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/core/logging/app_logger.dart';
import 'package:local_ai_notes/core/providers/app_providers.dart';
import 'package:local_ai_notes/features/settings/application/settings_controller.dart';
import 'package:local_ai_notes/features/settings/domain/settings_state.dart';

void main() {
  test('settings controller updates state and logs privacy-safe events', () {
    final records = <LogRecord>[];
    final container = ProviderContainer(
      overrides: [
        appLoggerProvider.overrideWithValue(
          AppLogger(name: 'test', sink: records.add),
        ),
      ],
    );
    addTearDown(container.dispose);

    expect(
      container.read(settingsControllerProvider).aiMode,
      AiMode.onDeviceOnly,
    );
    expect(container.read(settingsControllerProvider).voiceEnabled, isTrue);

    container.read(settingsControllerProvider.notifier).setVoiceEnabled(false);
    expect(container.read(settingsControllerProvider).voiceEnabled, isFalse);
    expect(records.last.event, 'settings.voice_changed');
    expect(records.last.data['mode'], 'off');

    container.read(settingsControllerProvider.notifier).setVoiceEnabled(true);
    expect(container.read(settingsControllerProvider).voiceEnabled, isTrue);
    expect(records.last.event, 'settings.voice_changed');
    expect(records.last.data['mode'], 'on');

    container
        .read(settingsControllerProvider.notifier)
        .setAiMode(AiMode.cloudAllowed);
    expect(
      container.read(settingsControllerProvider).aiMode,
      AiMode.cloudAllowed,
    );
    expect(records.last.event, 'settings.ai_mode_changed');
    expect(records.last.data['mode'], 'cloud_allowed');
  });
}
