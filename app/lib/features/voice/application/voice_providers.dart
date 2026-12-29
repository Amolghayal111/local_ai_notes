import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/plugin_voice_model_file_picker.dart';
import '../data/plugin_voice_recorder.dart';
import '../data/voice_model_store.dart';
import '../data/whisper_cpp_transcriber.dart';
import '../domain/voice_model_file_picker.dart';
import '../domain/voice_recorder.dart';
import '../domain/voice_transcriber.dart';
import 'voice_models_controller.dart';
import 'voice_models_state.dart';
import 'voice_session_controller.dart';
import 'voice_session_state.dart';

/// App-storage speech model store (lazy; creates its HTTP client on first use).
final voiceModelStoreProvider = Provider<VoiceModelStore>((ref) {
  final store = WhisperModelStore();
  ref.onDispose(() => unawaited(store.dispose()));
  return store;
});

/// System file picker used to import a model file from storage.
final voiceModelFilePickerProvider = Provider<VoiceModelFilePicker>((ref) {
  return PluginVoiceModelFilePicker();
});

/// Microphone recorder that streams in-memory PCM chunks.
final voiceRecorderProvider = Provider<VoiceRecorder>((ref) {
  return PluginVoiceRecorder();
});

/// On-device whisper.cpp transcriber.
final voiceTranscriberProvider = Provider<VoiceTranscriber>((ref) {
  final transcriber = WhisperCppTranscriber();
  ref.onDispose(() {
    unawaited(transcriber.unload().catchError((_) {}));
  });
  return transcriber;
});

final voiceModelsControllerProvider =
    NotifierProvider<VoiceModelsController, VoiceModelsState>(
      VoiceModelsController.new,
    );

final voiceSessionControllerProvider =
    NotifierProvider<VoiceSessionController, VoiceSessionState>(
      VoiceSessionController.new,
    );
