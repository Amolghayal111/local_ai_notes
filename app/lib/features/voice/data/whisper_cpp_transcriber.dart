import 'dart:async';
import 'dart:typed_data';

import 'package:whisper_cpp_flutter_plus/whisper_cpp_flutter_plus.dart';

import '../domain/voice_transcriber.dart';

/// Runs whisper.cpp fully on the device through the plugin's native bindings.
class WhisperCppTranscriber implements VoiceTranscriber {
  WhisperEngine? _engine;
  WhisperTask? _task;
  String _language = 'auto';

  @override
  Future<void> loadModel(String path, {required String language}) async {
    await cancel();
    await unload();
    final engine = await WhisperEngine.load(path);
    _engine = engine;
    _language = language;
  }

  @override
  Future<String> transcribe(
    Float32List samples, {
    void Function(int percent)? onProgress,
  }) async {
    final engine = _engine;
    if (engine == null) {
      throw StateError('Speech model is not loaded');
    }
    final options = TranscribeOptions(language: _language)
        .withPerformanceMode(WhisperPerformanceMode.responsive);
    final task = engine.transcribe(samples, options: options);
    _task = task;
    StreamSubscription<int>? progressSubscription;
    if (onProgress != null) {
      progressSubscription = task.progress.listen(onProgress);
    }
    try {
      final result = await task.result;
      return result.text;
    } finally {
      if (identical(_task, task)) {
        _task = null;
      }
      await progressSubscription?.cancel();
    }
  }

  @override
  Future<void> cancel() async {
    _task?.cancel();
    _task = null;
  }

  @override
  Future<void> unload() async {
    final engine = _engine;
    _engine = null;
    _task = null;
    engine?.dispose();
  }
}
