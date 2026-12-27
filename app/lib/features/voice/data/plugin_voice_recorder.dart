import 'package:whisper_cpp_flutter_plus/whisper_cpp_flutter_plus.dart';

import '../domain/voice_recorder.dart';

/// Streams PCM chunks from the device microphone through the whisper.cpp
/// plugin. Audio stays in memory; the plugin never writes recording files for
/// this path.
class PluginVoiceRecorder implements VoiceRecorder {
  final WhisperRecorder _recorder = WhisperRecorder();

  @override
  Future<bool> requestPermission() => _recorder.requestPermission();

  @override
  Future<Stream<VoiceAudioChunk>> start() async {
    final stream = await _recorder.start(
      sampleRate: 16000,
      chunkMilliseconds: 100,
    );
    return stream.map(
      (chunk) =>
          VoiceAudioChunk(samples: chunk.samples, sampleRate: chunk.sampleRate),
    );
  }

  @override
  Future<void> stop() => _recorder.stop();
}
