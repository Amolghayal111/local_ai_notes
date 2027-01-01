import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/app_providers.dart';
import '../domain/settings_state.dart';

/// Holds Phase 0 in-memory settings and logs changes without user content.
class SettingsController extends Notifier<SettingsState> {
  @override
  SettingsState build() => const SettingsState();

  void setVoiceEnabled(bool enabled) {
    if (state.voiceEnabled == enabled) {
      return;
    }
    state = state.copyWith(voiceEnabled: enabled);
    ref.read(appLoggerProvider).info('settings.voice_changed', {
      'mode': enabled ? 'on' : 'off',
    });
  }

  void setVoiceCleanupEnabled(bool enabled) {
    if (state.voiceCleanupEnabled == enabled) {
      return;
    }
    state = state.copyWith(voiceCleanupEnabled: enabled);
    ref.read(appLoggerProvider).info('settings.voice_cleanup_changed', {
      'mode': enabled ? 'on' : 'off',
    });
  }

  void setAutoCheckUpdates(bool enabled) {
    if (state.autoCheckUpdates == enabled) {
      return;
    }
    state = state.copyWith(autoCheckUpdates: enabled);
    ref.read(appLoggerProvider).info('settings.update_check_changed', {
      'mode': enabled ? 'on' : 'off',
    });
  }

  void setAutoInstallUpdates(bool enabled) {
    if (state.autoInstallUpdates == enabled) {
      return;
    }
    state = state.copyWith(autoInstallUpdates: enabled);
    ref.read(appLoggerProvider).info('settings.auto_install_changed', {
      'mode': enabled ? 'on' : 'off',
    });
  }

  void setAiMode(AiMode mode) {
    if (state.aiMode == mode) {
      return;
    }
    state = state.copyWith(aiMode: mode);
    ref.read(appLoggerProvider).info('settings.ai_mode_changed', {
      'mode': mode.logValue,
    });
  }
}

final settingsControllerProvider =
    NotifierProvider<SettingsController, SettingsState>(SettingsController.new);
