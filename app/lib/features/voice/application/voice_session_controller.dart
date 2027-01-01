import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/services/app_notifications.dart';
import '../../settings/application/settings_controller.dart';
import '../domain/voice_model.dart';
import '../domain/voice_recorder.dart';
import 'voice_providers.dart';
import 'voice_session_state.dart';

/// Push-to-talk dictation controller.
///
/// Audio is accumulated only in memory, transcribed on device, and dropped as
/// soon as the transcript is ready or the take is cancelled. Logs carry no
/// audio, transcript, or note content.
class VoiceSessionController extends Notifier<VoiceSessionState> {
  /// Longest single push-to-talk take.
  static const int maxRecordingMs = 60000;

  /// Shortest take that is sent to the recognizer.
  static const int minRecordingMs = 400;

  static const int _sampleRate = 16000;

  StreamSubscription<VoiceAudioChunk>? _audioSubscription;
  final List<Float32List> _chunks = [];
  int _sampleCount = 0;

  bool _recording = false;
  bool _stopRequested = false;
  bool _disposed = false;
  String? _loadedModelId;
  int _transcriptionGeneration = 0;
  int _transcriptRevision = 0;
  int _noticeRevision = 0;

  @override
  VoiceSessionState build() {
    final recorder = ref.read(voiceRecorderProvider);
    ref.onDispose(() {
      _disposed = true;
      _transcriptionGeneration++;
      _recording = false;
      _detachAudioSubscription();
      _chunks.clear();
      _sampleCount = 0;
      unawaited(_stopRecorderQuietly(recorder));
    });
    return const VoiceSessionState();
  }

  /// Starts a push-to-talk take if idle, a model is installed, and the
  /// microphone permission is granted.
  Future<void> startRecording() async {
    if (_disposed || _recording || state.phase != VoicePhase.idle) {
      return;
    }
    final models = ref.read(voiceModelsControllerProvider);
    final model = models.selectedModel;
    if (model == null || !models.entryFor(model.id).isInstalled) {
      _emitNotice(VoiceNotice.noModel);
      return;
    }
    final logger = ref.read(appLoggerProvider);
    final recorder = ref.read(voiceRecorderProvider);

    bool granted;
    try {
      granted = await recorder.requestPermission();
    } catch (error, stackTrace) {
      if (_disposed) {
        return;
      }
      logger.error(
        'voice.permission_failed',
        error,
        stackTrace,
        data: {'feature': 'voice'},
      );
      _emitNotice(VoiceNotice.micError);
      return;
    }
    if (_disposed) {
      return;
    }
    logger.info('voice.permission', {
      'feature': 'voice',
      'status': granted ? 'granted' : 'denied',
    });
    if (!granted) {
      _emitNotice(VoiceNotice.permissionDenied);
      return;
    }
    if (_recording || state.phase != VoicePhase.idle) {
      return;
    }

    try {
      final stream = await recorder.start();
      if (_disposed) {
        await _stopRecorderQuietly(recorder);
        return;
      }
      if (_recording || state.phase != VoicePhase.idle) {
        await _stopRecorderQuietly(recorder);
        return;
      }
      _chunks.clear();
      _sampleCount = 0;
      _stopRequested = false;
      _recording = true;
      _audioSubscription = stream.listen(
        _onAudioChunk,
        onError: _onRecorderError,
        onDone: _onRecorderDone,
      );
      state = VoiceSessionState(
        phase: VoicePhase.recording,
        transcriptRevision: _transcriptRevision,
        noticeRevision: _noticeRevision,
      );
      logger.info('voice.record', {
        'feature': 'voice',
        'phase': 'started',
        'status': 'ok',
      });
    } catch (error, stackTrace) {
      if (_disposed) {
        return;
      }
      _recording = false;
      logger.error(
        'voice.record_failed',
        error,
        stackTrace,
        data: {'feature': 'voice'},
      );
      _emitNotice(VoiceNotice.micError);
    }
  }

  /// Stops the active take and transcribes it on device.
  Future<void> stopRecording() async {
    if (_disposed || !_recording || _stopRequested) {
      return;
    }
    _stopRequested = true;
    final logger = ref.read(appLoggerProvider);
    final recorder = ref.read(voiceRecorderProvider);
    await _stopRecorderQuietly(recorder);
    _detachAudioSubscription();
    _recording = false;
    if (_disposed) {
      _clearBuffer();
      return;
    }

    final samples = _takeSamples();
    final durationMs = samples.isEmpty
        ? 0
        : ((samples.length * 1000) / _sampleRate).round();
    if (samples.isEmpty || durationMs < minRecordingMs) {
      logger.info('voice.record', {
        'feature': 'voice',
        'phase': 'stopped',
        'status': 'too_short',
      });
      _emitNotice(VoiceNotice.tooShort);
      return;
    }
    state = VoiceSessionState(
      phase: VoicePhase.transcribing,
      durationMs: durationMs,
      progress: 0,
      transcriptRevision: _transcriptRevision,
      noticeRevision: _noticeRevision,
    );
    await _transcribe(samples, durationMs);
  }

  /// Stops and discards an active take or an in-flight transcription.
  Future<void> cancelRecording() async {
    if (_disposed || (!_recording && state.phase != VoicePhase.transcribing)) {
      return;
    }
    _transcriptionGeneration++;
    final wasRecording = _recording;
    final wasTranscribing = state.phase == VoicePhase.transcribing;
    _recording = false;
    _stopRequested = true;
    if (wasTranscribing) {
      try {
        await ref.read(voiceTranscriberProvider).cancel();
      } catch (_) {
        // A model that is still loading has no job to cancel.
      }
    }
    final recorder = ref.read(voiceRecorderProvider);
    if (wasRecording) {
      await _stopRecorderQuietly(recorder);
      _detachAudioSubscription();
    }
    _clearBuffer();
    if (_disposed) {
      return;
    }
    state = VoiceSessionState(
      transcriptRevision: _transcriptRevision,
      noticeRevision: _noticeRevision,
    );
    ref.read(appLoggerProvider).info('voice.record', {
      'feature': 'voice',
      'phase': 'cancelled',
      'status': 'ok',
    });
  }

  /// Drops the transcript under review and returns to idle.
  void discardTranscript() {
    if (_disposed || _recording) {
      return;
    }
    _transcriptionGeneration++;
    state = VoiceSessionState(
      transcriptRevision: _transcriptRevision,
      noticeRevision: _noticeRevision,
    );
  }

  /// Releases the in-memory speech model (for example after it is deleted).
  Future<void> onModelRemoved(String modelId) async {
    if (_loadedModelId != modelId) {
      return;
    }
    _loadedModelId = null;
    try {
      await ref.read(voiceTranscriberProvider).unload();
    } catch (_) {
      // The engine may still be finishing; it will be replaced on next load.
    }
  }

  void _onAudioChunk(VoiceAudioChunk chunk) {
    if (_disposed || !_recording || _stopRequested || chunk.samples.isEmpty) {
      return;
    }
    _chunks.add(chunk.samples);
    _sampleCount += chunk.samples.length;
    final durationMs = _sampleCount * 1000 ~/ _sampleRate;
    if (state.phase == VoicePhase.recording) {
      state = state.copyWith(durationMs: durationMs);
    }
    if (durationMs >= maxRecordingMs) {
      unawaited(stopRecording());
    }
  }

  void _onRecorderError(Object error, StackTrace stackTrace) {
    if (_disposed || !_recording || _stopRequested) {
      return;
    }
    ref
        .read(appLoggerProvider)
        .error(
          'voice.record_failed',
          error,
          stackTrace,
          data: {'feature': 'voice'},
        );
    unawaited(_abortRecording(notice: VoiceNotice.micError));
  }

  void _onRecorderDone() {
    if (_disposed || !_recording || _stopRequested) {
      return;
    }
    unawaited(stopRecording());
  }

  Future<void> _abortRecording({VoiceNotice? notice}) async {
    if (_disposed) {
      return;
    }
    _transcriptionGeneration++;
    _recording = false;
    _stopRequested = true;
    final recorder = ref.read(voiceRecorderProvider);
    await _stopRecorderQuietly(recorder);
    _detachAudioSubscription();
    _clearBuffer();
    if (_disposed) {
      return;
    }
    if (notice != null) {
      _emitNotice(notice);
    } else {
      state = VoiceSessionState(
        transcriptRevision: _transcriptRevision,
        noticeRevision: _noticeRevision,
      );
    }
  }

  Future<void> _transcribe(Float32List samples, int durationMs) async {
    final logger = ref.read(appLoggerProvider);
    final modelsController = ref.read(voiceModelsControllerProvider.notifier);
    final models = ref.read(voiceModelsControllerProvider);
    final model = models.selectedModel;
    final generation = ++_transcriptionGeneration;
    if (model == null || !models.entryFor(model.id).isInstalled) {
      _emitNotice(VoiceNotice.noModel);
      return;
    }
    final transcriber = ref.read(voiceTranscriberProvider);
    final store = ref.read(voiceModelStoreProvider);
    final stopwatch = Stopwatch()..start();
    var loadingModel = false;
    var beganWork = false;
    try {
      await ref
          .read(appNotificationsProvider)
          .beginModelWork('Transcribing on this device…');
      beganWork = true;
      if (_loadedModelId != model.id) {
        loadingModel = true;
        if (_loadedModelId != null) {
          await transcriber.unload();
          _loadedModelId = null;
        }
        final String? path;
        try {
          path = await store.verifiedModelPath(model);
        } on FormatException {
          if (_disposed || generation != _transcriptionGeneration) {
            return;
          }
          _loadedModelId = null;
          await _handleDamagedModel(model);
          return;
        }
        if (_disposed || generation != _transcriptionGeneration) {
          return;
        }
        if (path == null) {
          logger.warning('voice.model_missing', {
            'feature': 'voice',
            'mode': model.id,
          });
          await modelsController.refresh();
          if (_disposed || generation != _transcriptionGeneration) {
            return;
          }
          _emitNotice(VoiceNotice.noModel);
          return;
        }
        await transcriber.loadModel(path, language: model.languageTag);
        if (_disposed || generation != _transcriptionGeneration) {
          return;
        }
        _loadedModelId = model.id;
        loadingModel = false;
      }

      final text = await transcriber.transcribe(
        samples,
        onProgress: (percent) {
          if (_disposed || generation != _transcriptionGeneration) {
            return;
          }
          if (state.phase == VoicePhase.transcribing) {
            state = state.copyWith(progress: percent.clamp(0, 100));
          }
        },
      );
      if (_disposed || generation != _transcriptionGeneration) {
        return;
      }
      final basic = cleanTranscript(text);
      final cleanupOn = ref
          .read(settingsControllerProvider)
          .voiceCleanupEnabled;
      final cleaned = cleanupOn ? polishTranscript(basic) : basic;
      if (cleaned.isEmpty) {
        state = VoiceSessionState(
          transcriptRevision: _transcriptRevision,
          noticeRevision: _noticeRevision,
        );
        _emitNotice(VoiceNotice.noSpeech);
        logger.info('voice.transcribe', {
          'feature': 'voice',
          'mode': model.id,
          'status': 'empty',
          'duration_ms': stopwatch.elapsedMilliseconds,
        });
        return;
      }
      _transcriptRevision++;
      state = VoiceSessionState(
        phase: VoicePhase.review,
        durationMs: durationMs,
        progress: 100,
        transcript: cleaned,
        transcriptRevision: _transcriptRevision,
        noticeRevision: _noticeRevision,
      );
      unawaited(ref.read(completionFeedbackProvider).playCompletion());
      unawaited(
        ref
            .read(appNotificationsProvider)
            .showCompletion(
              title: 'Voice note transcribed',
              body: notificationPreview(cleaned),
            ),
      );
      logger.info('voice.transcribe', {
        'feature': 'voice',
        'mode': model.id,
        'status': 'ok',
        'duration_ms': stopwatch.elapsedMilliseconds,
      });
    } catch (error, stackTrace) {
      if (_disposed || generation != _transcriptionGeneration) {
        return;
      }
      logger.error(
        loadingModel ? 'voice.model_load_failed' : 'voice.transcribe_failed',
        error,
        stackTrace,
        data: {'feature': 'voice', 'mode': model.id},
      );
      state = VoiceSessionState(
        transcriptRevision: _transcriptRevision,
        noticeRevision: _noticeRevision,
      );
      _emitNotice(
        loadingModel
            ? VoiceNotice.modelUnavailable
            : VoiceNotice.transcriptionFailed,
      );
    } finally {
      if (beganWork) {
        unawaited(ref.read(appNotificationsProvider).endModelWork());
      }
    }
  }

  Future<void> _handleDamagedModel(VoiceModelSpec model) async {
    if (_disposed) {
      return;
    }
    _loadedModelId = null;
    final transcriber = ref.read(voiceTranscriberProvider);
    try {
      await transcriber.unload();
    } catch (_) {
      // Nothing is loaded when verification fails before model load.
    }
    final modelsController = ref.read(voiceModelsControllerProvider.notifier);
    await modelsController.reportCorrupt(model.id);
    if (_disposed) {
      return;
    }
    state = VoiceSessionState(
      transcriptRevision: _transcriptRevision,
      noticeRevision: _noticeRevision,
    );
    _emitNotice(VoiceNotice.modelDamaged);
  }

  void _emitNotice(VoiceNotice notice) {
    if (_disposed) {
      return;
    }
    _noticeRevision++;
    state = VoiceSessionState(
      notice: notice,
      noticeRevision: _noticeRevision,
      transcriptRevision: _transcriptRevision,
    );
  }

  Float32List _takeSamples() {
    final total = _chunks.fold<int>(0, (sum, chunk) => sum + chunk.length);
    final samples = Float32List(total);
    var offset = 0;
    for (final chunk in _chunks) {
      samples.setRange(offset, offset + chunk.length, chunk);
      offset += chunk.length;
    }
    _chunks.clear();
    _sampleCount = 0;
    return samples;
  }

  void _clearBuffer() {
    _chunks.clear();
    _sampleCount = 0;
  }

  Future<void> _stopRecorderQuietly(VoiceRecorder recorder) async {
    try {
      await recorder.stop();
    } catch (_) {
      // Releasing the mic must never mask the user-facing flow.
    }
  }

  /// Detaches the capture stream without blocking state updates on stream
  /// teardown. Callers stop accepting chunks first (`_stopRequested`,
  /// `_recording`), so any late callback is ignored.
  void _detachAudioSubscription() {
    final subscription = _audioSubscription;
    _audioSubscription = null;
    if (subscription == null) {
      return;
    }
    unawaited(
      subscription.cancel().catchError((Object _) {
        // The take already ended; teardown errors need no recovery.
      }),
    );
  }

  /// Filler words removed by [polishTranscript] (compared lowercase, with
  /// surrounding punctuation ignored).
  static const Set<String> _fillerWords = {
    'um',
    'umm',
    'uh',
    'uhh',
    'uhm',
    'erm',
  };

  static const String _edgePunctuation = '.,;:!?"\'()[]{}';

  /// Optional cleanup applied to an already-[cleanTranscript]ed transcript
  /// when the "Clean up dictation text" setting is on: removes standalone
  /// filler words (um/uh/…), fixes standalone "i", removes spaces before
  /// punctuation, capitalizes sentence starts, and adds a final period when
  /// the text ends on a letter or digit. Rule-based and offline; it never
  /// rewrites words, numbers, or non-Latin scripts beyond the final period.
  static String polishTranscript(String cleaned) {
    if (cleaned.isEmpty) {
      return '';
    }
    final kept = <String>[];
    for (final token in cleaned.split(' ')) {
      if (token.isEmpty) {
        continue;
      }
      final core = _stripEdgePunctuation(token).toLowerCase();
      if (_fillerWords.contains(core)) {
        continue;
      }
      kept.add(core == 'i' ? token.replaceFirst('i', 'I') : token);
    }
    var result = kept.join(' ');
    if (result.isEmpty) {
      return '';
    }
    result = result.replaceAllMapped(
      RegExp(r'\s+([,.!?;:])'),
      (match) => match[1]!,
    );
    result = _capitalizeSentenceStarts(result);
    final lastChar = String.fromCharCode(result.runes.last);
    if (RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(lastChar)) {
      result = '$result.';
    }
    return result;
  }

  static String _stripEdgePunctuation(String token) {
    var start = 0;
    var end = token.length;
    while (start < end && _edgePunctuation.contains(token[start])) {
      start++;
    }
    while (end > start && _edgePunctuation.contains(token[end - 1])) {
      end--;
    }
    return token.substring(start, end);
  }

  static String _capitalizeSentenceStarts(String text) {
    final buffer = StringBuffer();
    var capitalizeNext = true;
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      if (capitalizeNext && RegExp(r'\p{L}', unicode: true).hasMatch(char)) {
        buffer.write(char.toUpperCase());
        capitalizeNext = false;
      } else {
        buffer.write(char);
        if (char == '.' || char == '!' || char == '?') {
          capitalizeNext = true;
        } else if (RegExp(r'\p{L}|\p{N}', unicode: true).hasMatch(char)) {
          capitalizeNext = false;
        }
      }
    }
    return buffer.toString();
  }

  /// Trims transcript whitespace, drops whisper's edge silent-audio markers,
  /// and collapses whitespace runs into single spaces.
  static String cleanTranscript(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return '';
    }
    final withoutEdgeMarkers = trimmed
        .replaceAll(RegExp(r'^(?:\[[^\]]*\]\s*)+'), '')
        .replaceAll(RegExp(r'(?:\s*\[[^\]]*\])+$'), '')
        .trim();
    if (withoutEdgeMarkers.isEmpty) {
      return '';
    }
    return withoutEdgeMarkers.replaceAll(RegExp(r'\s+'), ' ');
  }
}
