import 'dart:typed_data';

/// One in-memory chunk of mono floating-point PCM captured from the mic.
class VoiceAudioChunk {
  const VoiceAudioChunk({required this.samples, required this.sampleRate});

  /// Normalized samples in the range -1..1.
  final Float32List samples;

  /// Samples per second.
  final int sampleRate;
}

/// Microphone boundary used by the Voice feature.
///
/// Implementations must stream audio directly into memory; nothing in this
/// interface writes audio files.
abstract interface class VoiceRecorder {
  /// Requests microphone access and returns whether it is now available.
  Future<bool> requestPermission();

  /// Starts capturing 16 kHz mono PCM chunks.
  Future<Stream<VoiceAudioChunk>> start();

  /// Stops capturing and closes the stream returned by [start].
  Future<void> stop();
}
