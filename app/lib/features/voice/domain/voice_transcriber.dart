import 'dart:typed_data';

/// On-device speech-to-text boundary used by the Voice feature.
abstract interface class VoiceTranscriber {
  /// Loads the model at [path] for [language] (`en` or `auto`).
  Future<void> loadModel(String path, {required String language});

  /// Transcribes 16 kHz mono PCM [samples] and returns plain text.
  Future<String> transcribe(
    Float32List samples, {
    void Function(int percent)? onProgress,
  });

  /// Requests cancellation of an in-flight [transcribe] call, if any.
  Future<void> cancel();

  /// Releases the loaded model, if any.
  Future<void> unload();
}
