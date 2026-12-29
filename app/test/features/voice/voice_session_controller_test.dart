import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/core/logging/app_logger.dart';
import 'package:local_ai_notes/core/providers/app_providers.dart';
import 'package:local_ai_notes/features/settings/application/settings_controller.dart';
import 'package:local_ai_notes/features/voice/application/voice_models_controller.dart';
import 'package:local_ai_notes/features/voice/application/voice_models_state.dart';
import 'package:local_ai_notes/features/voice/application/voice_providers.dart';
import 'package:local_ai_notes/features/voice/application/voice_session_controller.dart';
import 'package:local_ai_notes/features/voice/application/voice_session_state.dart';

import '../../helpers/voice_fakes.dart';

const Set<String> _allowedLogKeys = {
  'environment',
  'route',
  'screen',
  'feature',
  'mode',
  'status',
  'phase',
  'count',
  'duration_ms',
};

Future<void> _flush() async {
  for (var i = 0; i < 3; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void _expectPrivacySafeLogs(List<LogRecord> logs) {
  final valuePattern = RegExp(r'^[A-Za-z0-9_./:-]{1,80}$');
  for (final record in logs) {
    expect(
      RegExp(r'^[a-z0-9_.-]{1,64}$').hasMatch(record.event),
      isTrue,
      reason: record.event,
    );
    for (final entry in record.data.entries) {
      expect(_allowedLogKeys, contains(entry.key), reason: record.event);
      final value = entry.value;
      if (value is String) {
        expect(
          value,
          isNot(AppLogger.redacted),
          reason: '${record.event}.${entry.key}',
        );
        expect(valuePattern.hasMatch(value), isTrue);
      }
    }
  }
}

class _SessionRig {
  _SessionRig({
    Iterable<String> installed = const ['tiny-en'],
    String? corruptModelId,
    List<LogRecord>? logs,
  }) : store = FakeVoiceModelStore(
         installed: installed,
         corruptModelId: corruptModelId,
       ),
       logs = logs ?? [] {
    container = ProviderContainer(
      overrides: [
        voiceModelStoreProvider.overrideWithValue(store),
        voiceRecorderProvider.overrideWithValue(recorder),
        voiceTranscriberProvider.overrideWithValue(transcriber),
        // Every rig captures privacy-safe logs for assertions.
        appLoggerProvider.overrideWithValue(
          AppLogger(name: 'test', sink: this.logs.add),
        ),
      ],
    );
  }

  final FakeVoiceModelStore store;
  final List<LogRecord> logs;
  final FakeVoiceRecorder recorder = FakeVoiceRecorder();
  final FakeVoiceTranscriber transcriber = FakeVoiceTranscriber();
  late final ProviderContainer container;

  VoiceSessionController get controller =>
      container.read(voiceSessionControllerProvider.notifier);

  VoiceModelsController get models =>
      container.read(voiceModelsControllerProvider.notifier);

  VoiceSessionState get state => container.read(voiceSessionControllerProvider);

  VoiceModelsState get modelsState =>
      container.read(voiceModelsControllerProvider);

  Future<void> boot() async {
    container.read(voiceSessionControllerProvider);
    container.read(voiceModelsControllerProvider);
    await _flush();
  }

  /// Starts a take, emits [chunkSeconds] of audio, then stops and transcribes.
  Future<void> record(Iterable<num> chunkSeconds) async {
    await controller.startRecording();
    for (final seconds in chunkSeconds) {
      recorder.emitSeconds(seconds);
    }
    await _flush();
    await controller.stopRecording();
  }

  void dispose() => container.dispose();
}

void main() {
  group('VoiceSessionController.cleanTranscript', () {
    test('trims and collapses whitespace', () {
      expect(
        VoiceSessionController.cleanTranscript('  hello   world \n again '),
        'hello world again',
      );
    });

    test('drops whisper silent-audio markers', () {
      expect(VoiceSessionController.cleanTranscript(''), '');
      expect(VoiceSessionController.cleanTranscript('   '), '');
      expect(VoiceSessionController.cleanTranscript('[BLANK_AUDIO]'), '');
      expect(
        VoiceSessionController.cleanTranscript(' [BLANK_AUDIO]  [SILENCE] '),
        '',
      );
    });

    test('drops markers at the edges but keeps spoken words', () {
      expect(
        VoiceSessionController.cleanTranscript('[BLANK_AUDIO] hello'),
        'hello',
      );
      expect(
        VoiceSessionController.cleanTranscript('hello [SILENCE]'),
        'hello',
      );
      expect(
        VoiceSessionController.cleanTranscript(
          '[BLANK_AUDIO] hello [SILENCE] world',
        ),
        'hello [SILENCE] world',
      );
    });
  });

  group('VoiceSessionController.polishTranscript', () {
    test('removes filler words and capitalizes the start', () {
      expect(
        VoiceSessionController.polishTranscript('um hello uh world'),
        'Hello world.',
      );
      expect(
        VoiceSessionController.polishTranscript('well, um, i think so'),
        'Well, I think so.',
      );
    });

    test('capitalizes after sentence punctuation and fixes spacing', () {
      expect(
        VoiceSessionController.polishTranscript('hello. world , again'),
        'Hello. World, again.',
      );
    });

    test('keeps finished text and non-Latin scripts intact', () {
      expect(
        VoiceSessionController.polishTranscript('Hello world.'),
        'Hello world.',
      );
      expect(
        VoiceSessionController.polishTranscript('नमस्ते दोस्त'),
        'नमस्ते दोस्त.',
      );
      expect(VoiceSessionController.polishTranscript(''), '');
      expect(VoiceSessionController.polishTranscript('um uh'), '');
    });
  });

  group('VoiceSessionController', () {
    test('blocks capture when no model is installed', () async {
      final rig = _SessionRig(installed: const []);
      addTearDown(rig.dispose);
      await rig.boot();

      await rig.controller.startRecording();

      expect(rig.state.phase, VoicePhase.idle);
      expect(rig.state.notice, VoiceNotice.noModel);
      expect(rig.state.noticeRevision, 1);
      expect(rig.recorder.permissionRequests, 0);
      expect(rig.recorder.startCalls, 0);
      expect(rig.transcriber.transcribeCalls, 0);
    });

    test(
      'reports denied microphone permission and clears the notice on retry',
      () async {
        final rig = _SessionRig();
        addTearDown(rig.dispose);
        await rig.boot();
        rig.recorder.permissionGranted = false;

        await rig.controller.startRecording();

        expect(rig.state.phase, VoicePhase.idle);
        expect(rig.state.notice, VoiceNotice.permissionDenied);
        expect(rig.recorder.permissionRequests, 1);
        expect(rig.recorder.startCalls, 0);
        expect(rig.logs.last.event, 'voice.permission');
        expect(rig.logs.last.data['status'], 'denied');

        rig.recorder.permissionGranted = true;
        await rig.controller.startRecording();

        expect(rig.state.phase, VoicePhase.recording);
        expect(rig.state.notice, isNull);
        expect(rig.logs.last.event, 'voice.record');
        expect(rig.logs.last.data['phase'], 'started');
        await rig.controller.cancelRecording();
      },
    );

    test('maps permission and recorder failures to notices', () async {
      final rig = _SessionRig();
      addTearDown(rig.dispose);
      await rig.boot();

      rig.recorder.permissionError = StateError('permission channel failed');
      await rig.controller.startRecording();
      expect(rig.state.phase, VoicePhase.idle);
      expect(rig.state.notice, VoiceNotice.micError);
      expect(rig.logs.last.event, 'voice.permission_failed');
      expect(rig.logs.last.errorType, 'StateError');

      rig.recorder.permissionError = null;
      rig.recorder.startError = StateError('mic busy');
      await rig.controller.startRecording();
      expect(rig.state.phase, VoicePhase.idle);
      expect(rig.state.notice, VoiceNotice.micError);
      expect(rig.logs.last.event, 'voice.record_failed');
      expect(rig.recorder.startCalls, 1);
      expect(rig.transcriber.transcribeCalls, 0);
      _expectPrivacySafeLogs(rig.logs);
    });

    test('rejects takes shorter than the minimum', () async {
      final rig = _SessionRig();
      addTearDown(rig.dispose);
      await rig.boot();

      await rig.controller.startRecording();
      rig.recorder.emitSeconds(0.2);
      await _flush();
      expect(rig.state.phase, VoicePhase.recording);
      expect(rig.state.durationMs, 200);

      await rig.controller.stopRecording();

      expect(rig.state.phase, VoicePhase.idle);
      expect(rig.state.notice, VoiceNotice.tooShort);
      expect(rig.state.noticeRevision, 1);
      expect(rig.recorder.stopCalls, 1);
      expect(rig.transcriber.transcribeCalls, 0);

      // Stopping with no audio at all is also too short.
      await rig.controller.startRecording();
      await rig.controller.stopRecording();
      expect(rig.state.notice, VoiceNotice.tooShort);
      expect(rig.state.noticeRevision, 2);
      expect(rig.transcriber.transcribeCalls, 0);
    });

    test(
      'transcribes in-memory audio and keeps only the cleaned transcript',
      () async {
        final logs = <LogRecord>[];
        final rig = _SessionRig(logs: logs);
        addTearDown(rig.dispose);
        await rig.boot();
        rig.transcriber.transcript = '  call   the clinic \n tomorrow  ';

        await rig.record([0.5, 0.75]);

        expect(rig.state.phase, VoicePhase.review);
        // Basic cleanup plus the default-on polish (capital + period).
        expect(rig.state.transcript, 'Call the clinic tomorrow.');
        expect(rig.state.durationMs, 1250);
        expect(rig.state.progress, 100);
        expect(rig.state.notice, isNull);
        expect(rig.state.transcriptRevision, 1);
        expect(rig.transcriber.loadCalls, 1);
        expect(
          rig.transcriber.loadedPath,
          '/fake/whisper_models/ggml-tiny.en.bin',
        );
        expect(rig.transcriber.loadedLanguage, 'en');
        expect(rig.transcriber.transcribeCalls, 1);
        expect(rig.transcriber.lastSamples!.length, 20000);
        expect(rig.transcriber.reportedProgress, [35, 100]);

        final transcribeLog = logs.lastWhere(
          (r) => r.event == 'voice.transcribe',
        );
        expect(transcribeLog.data, {
          'feature': 'voice',
          'mode': 'tiny-en',
          'status': 'ok',
          'duration_ms': transcribeLog.data['duration_ms'],
        });
        expect(transcribeLog.data['duration_ms'], isA<int>());
        final logText = logs
            .map((r) => '${r.event} ${r.data} ${r.errorType ?? ''}')
            .join(' ');
        expect(logText, isNot(contains('clinic')));
        expect(logText, isNot(contains('tomorrow')));
        _expectPrivacySafeLogs(logs);
      },
    );

    test('treats silent-audio markers as no speech', () async {
      final rig = _SessionRig();
      addTearDown(rig.dispose);
      await rig.boot();
      rig.transcriber.transcript = ' [BLANK_AUDIO] ';

      await rig.record([0.5]);

      expect(rig.state.phase, VoicePhase.idle);
      expect(rig.state.transcript, isNull);
      expect(rig.state.notice, VoiceNotice.noSpeech);
      expect(rig.transcriber.transcribeCalls, 1);
      expect(rig.logs.last.event, 'voice.transcribe');
      expect(rig.logs.last.data['status'], 'empty');
    });

    test('each take uses fresh audio, reuses the loaded model, and reloads after switching', () async {
      final rig = _SessionRig(installed: ['tiny-en', 'small-multi']);
      addTearDown(rig.dispose);
      await rig.boot();
      expect(rig.modelsState.selectedModelId, 'tiny-en');

      await rig.record([0.5]);
      expect(rig.state.phase, VoicePhase.review);
      expect(rig.transcriber.loadCalls, 1);
      expect(rig.transcriber.loadedLanguage, 'en');

      rig.controller.discardTranscript();
      expect(rig.state.phase, VoicePhase.idle);
      expect(rig.state.transcript, isNull);
      expect(rig.state.durationMs, 0);

      await rig.record([0.5]);
      expect(rig.transcriber.loadCalls, 1);
      expect(rig.transcriber.transcribeCalls, 2);
      // Only the second take's audio is sent; the first buffer was cleared.
      expect(rig.transcriber.lastSamples!.length, 8000);

      rig.controller.discardTranscript();
      rig.models.selectModel('small-multi');
      await rig.record([0.5]);

      expect(rig.transcriber.unloadCalls, 1);
      expect(rig.transcriber.loadCalls, 2);
      expect(
        rig.transcriber.loadedPath,
        '/fake/whisper_models/ggml-small-q5_1.bin',
      );
      expect(rig.transcriber.loadedLanguage, 'auto');
    });

    test('auto-stops and transcribes at the maximum take length', () async {
      final rig = _SessionRig();
      addTearDown(rig.dispose);
      await rig.boot();

      await rig.controller.startRecording();
      for (var i = 0; i < 61; i++) {
        rig.recorder.emitSeconds(1);
      }
      await _flush();

      expect(rig.state.phase, VoicePhase.review);
      expect(rig.state.durationMs, VoiceSessionController.maxRecordingMs);
      expect(rig.state.durationMs, 60000);
      expect(rig.transcriber.lastSamples!.length, 16000 * 60);
      expect(rig.recorder.stopCalls, 1);
    });

    test('cancel during transcription stops the engine and ignores the late result', () async {
      final rig = _SessionRig();
      addTearDown(rig.dispose);
      await rig.boot();
      final pending = Completer<String>();
      rig.transcriber.pendingTranscription = pending;

      await rig.controller.startRecording();
      rig.recorder.emitSeconds(1);
      await _flush();
      final stopFuture = rig.controller.stopRecording();
      await _flush();

      expect(rig.state.phase, VoicePhase.transcribing);
      expect(rig.state.progress, 35);
      expect(rig.transcriber.transcribeCalls, 1);

      await rig.controller.cancelRecording();

      expect(rig.state.phase, VoicePhase.idle);
      expect(rig.state.progress, 0);
      expect(rig.transcriber.cancelCalls, 1);
      expect(rig.transcriber.unloadCalls, 0);

      pending.complete('late transcript');
      await stopFuture;

      expect(rig.state.phase, VoicePhase.idle);
      expect(rig.state.transcript, isNull);
      expect(rig.transcriber.loadCalls, 1);

      rig.transcriber.pendingTranscription = null;
      rig.transcriber.transcript = 'fresh transcript';
      await rig.record([0.5]);

      expect(rig.state.phase, VoicePhase.review);
      expect(rig.state.transcript, 'Fresh transcript.');
      expect(rig.transcriber.loadCalls, 1);
    });

    test('skips polish when text cleanup is turned off', () async {
      final rig = _SessionRig();
      addTearDown(rig.dispose);
      await rig.boot();
      rig.container
          .read(settingsControllerProvider.notifier)
          .setVoiceCleanupEnabled(false);
      rig.transcriber.transcript = 'um call the clinic';

      await rig.record([0.5]);

      expect(rig.state.phase, VoicePhase.review);
      // Basic cleanup only: filler kept, no capitalization or period.
      expect(rig.state.transcript, 'um call the clinic');
    });

    test('cancel during recording discards buffered audio', () async {
      final rig = _SessionRig();
      addTearDown(rig.dispose);
      await rig.boot();

      await rig.controller.startRecording();
      rig.recorder.emitSeconds(1);
      await _flush();
      expect(rig.state.phase, VoicePhase.recording);
      expect(rig.state.durationMs, 1000);

      await rig.controller.cancelRecording();

      expect(rig.state.phase, VoicePhase.idle);
      expect(rig.state.durationMs, 0);
      expect(rig.recorder.stopCalls, 1);
      expect(rig.transcriber.transcribeCalls, 0);
      expect(rig.logs.last.event, 'voice.record');
      expect(rig.logs.last.data['phase'], 'cancelled');

      // The discarded second of audio is gone, so an empty retry is too short.
      await rig.controller.startRecording();
      await rig.controller.stopRecording();
      expect(rig.state.notice, VoiceNotice.tooShort);
      expect(rig.transcriber.transcribeCalls, 0);
    });

    test(
      'handles engine load and transcription failures and recovers on retry',
      () async {
        final rig = _SessionRig();
        addTearDown(rig.dispose);
        await rig.boot();

        rig.transcriber.loadError = StateError('load failed');
        await rig.record([0.5]);
        expect(rig.state.phase, VoicePhase.idle);
        expect(rig.state.notice, VoiceNotice.modelUnavailable);
        expect(rig.logs.last.event, 'voice.model_load_failed');
        expect(rig.transcriber.loadCalls, 1);

        rig.transcriber.transcribeError = StateError('decode failed');
        await rig.record([0.5]);
        expect(rig.state.phase, VoicePhase.idle);
        expect(rig.state.notice, VoiceNotice.transcriptionFailed);
        expect(rig.logs.last.event, 'voice.transcribe_failed');
        expect(rig.transcriber.loadCalls, 2);
        // The first take never reached transcription because loading failed.
        expect(rig.transcriber.transcribeCalls, 1);

        await rig.record([0.5]);
        expect(rig.state.phase, VoicePhase.review);
        expect(rig.state.notice, isNull);
        expect(rig.transcriber.loadCalls, 2);
        expect(rig.transcriber.transcribeCalls, 2);
        _expectPrivacySafeLogs(rig.logs);
      },
    );

    test('reports a model file that vanished and rescans storage', () async {
      final rig = _SessionRig();
      addTearDown(rig.dispose);
      await rig.boot();
      rig.store.installedIds.remove('tiny-en');

      await rig.record([0.5]);

      expect(rig.state.phase, VoicePhase.idle);
      expect(rig.state.notice, VoiceNotice.noModel);
      expect(rig.transcriber.loadCalls, 0);
      expect(rig.modelsState.selectedModelId, isNull);
      expect(
        rig.modelsState.entryFor('tiny-en').status,
        VoiceModelStatus.notDownloaded,
      );
      expect(
        rig.logs.any(
          (r) =>
              r.event == 'voice.model_missing' && r.data['mode'] == 'tiny-en',
        ),
        isTrue,
      );
    });

    test('removes a model whose checksum no longer matches and recovers after re-download', () async {
      final rig = _SessionRig(corruptModelId: 'tiny-en');
      addTearDown(rig.dispose);
      await rig.boot();

      await rig.record([0.5]);

      expect(rig.state.phase, VoicePhase.idle);
      expect(rig.state.notice, VoiceNotice.modelDamaged);
      expect(rig.transcriber.loadCalls, 0);
      expect(rig.store.deleteRequests, ['tiny-en']);
      expect(rig.store.installedIds, isEmpty);
      expect(rig.modelsState.selectedModelId, isNull);
      expect(
        rig.modelsState.entryFor('tiny-en').status,
        VoiceModelStatus.notDownloaded,
      );
      expect(rig.logs.last.event, 'voice.model_corrupt');

      rig.store.corruptModelId = null;
      await rig.models.download('tiny-en');
      await rig.store.completeDownload('tiny-en');
      await _flush();
      expect(
        rig.modelsState.entryFor('tiny-en').status,
        VoiceModelStatus.installed,
      );
      expect(rig.modelsState.selectedModelId, 'tiny-en');

      await rig.record([0.5]);
      expect(rig.state.phase, VoicePhase.review);
      expect(rig.transcriber.loadCalls, 1);
      expect(rig.state.notice, isNull);
      _expectPrivacySafeLogs(rig.logs);
    });

    test('handles recorder errors and a stream that ends on its own', () async {
      final rig = _SessionRig();
      addTearDown(rig.dispose);
      await rig.boot();

      await rig.controller.startRecording();
      rig.recorder.emitSeconds(1);
      await _flush();
      rig.recorder.emitError(StateError('mic lost'));
      await _flush();

      expect(rig.state.phase, VoicePhase.idle);
      expect(rig.state.notice, VoiceNotice.micError);
      expect(rig.recorder.stopCalls, 1);
      expect(rig.transcriber.transcribeCalls, 0);
      expect(rig.logs.last.event, 'voice.record_failed');

      await rig.controller.startRecording();
      expect(rig.state.notice, isNull);
      rig.recorder.emitSeconds(0.6);
      await _flush();
      rig.recorder.endStream();
      await _flush();

      expect(rig.state.phase, VoicePhase.review);
      expect(rig.transcriber.lastSamples!.length, 9600);
      expect(rig.transcriber.transcribeCalls, 1);
    });

    test('onModelRemoved unloads only the active model', () async {
      final rig = _SessionRig(installed: ['tiny-en', 'base-en']);
      addTearDown(rig.dispose);
      await rig.boot();
      await rig.record([0.5]);
      expect(rig.state.phase, VoicePhase.review);

      await rig.controller.onModelRemoved('base-en');
      expect(rig.transcriber.unloadCalls, 0);

      await rig.controller.onModelRemoved('tiny-en');
      expect(rig.transcriber.unloadCalls, 1);
    });

    test('disposing the session stops an active recorder', () async {
      final rig = _SessionRig();
      await rig.boot();

      await rig.controller.startRecording();
      expect(rig.state.phase, VoicePhase.recording);

      rig.dispose();
      await _flush();

      expect(rig.recorder.stopCalls, 1);
      expect(rig.transcriber.transcribeCalls, 0);
    });

    test(
      'never accumulates audio or transcript in logs across a full flow',
      () async {
        final logs = <LogRecord>[];
        final rig = _SessionRig(logs: logs);
        addTearDown(rig.dispose);
        await rig.boot();
        final secret = 'buy oat milk for the secret recipe';
        rig.transcriber.transcript = secret;

        await rig.record([0.5, 0.5]);
        rig.controller.discardTranscript();

        final events = logs.map((r) => r.event).toList();
        expect(events, contains('voice.permission'));
        expect(events, contains('voice.record'));
        expect(events, contains('voice.transcribe'));
        expect(rig.state.phase, VoicePhase.idle);
        final serialized = logs
            .map((r) => '${r.event} ${r.data} ${r.errorType ?? ''}')
            .join(' ');
        expect(serialized, isNot(contains('oat')));
        expect(serialized, isNot(contains('milk')));
        expect(serialized, isNot(contains('secret')));
        _expectPrivacySafeLogs(logs);
      },
    );
  });
}
