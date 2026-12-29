import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/core/logging/app_logger.dart';
import 'package:local_ai_notes/core/providers/app_providers.dart';
import 'package:local_ai_notes/features/voice/application/voice_models_controller.dart';
import 'package:local_ai_notes/features/voice/application/voice_models_state.dart';
import 'package:local_ai_notes/features/voice/application/voice_providers.dart';
import 'package:local_ai_notes/features/voice/domain/voice_model.dart';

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
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void _expectPrivacySafeLogs(List<LogRecord> logs) {
  final eventPattern = RegExp(r'^[A-Za-z0-9_./:-]{1,80}$');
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
        expect(eventPattern.hasMatch(value), isTrue);
      }
    }
  }
}

class _ModelsRig {
  _ModelsRig(this.store, {List<LogRecord>? logs}) : logs = logs ?? [] {
    container = ProviderContainer(
      overrides: [
        voiceModelStoreProvider.overrideWithValue(store),
        // Every rig captures privacy-safe logs for assertions.
        appLoggerProvider.overrideWithValue(
          AppLogger(name: 'test', sink: this.logs.add),
        ),
      ],
    );
    controller = container.read(voiceModelsControllerProvider.notifier);
  }

  final FakeVoiceModelStore store;
  final List<LogRecord> logs;
  late final ProviderContainer container;
  late final VoiceModelsController controller;

  VoiceModelsState get state => container.read(voiceModelsControllerProvider);

  Future<void> boot() => _flush();

  void dispose() => container.dispose();
}

void main() {
  group('VoiceModelsController', () {
    test(
      'refresh finds installed models, selects one, and downloads nothing',
      () async {
        final store = FakeVoiceModelStore(installed: ['base-en']);
        final rig = _ModelsRig(store);
        addTearDown(rig.dispose);

        expect(rig.state.isChecking, isTrue);
        await rig.boot();

        expect(rig.state.isChecking, isFalse);
        expect(
          rig.state.entryFor('tiny-en').status,
          VoiceModelStatus.notDownloaded,
        );
        expect(
          rig.state.entryFor('base-en').status,
          VoiceModelStatus.installed,
        );
        expect(
          rig.state.entryFor('small-multi').status,
          VoiceModelStatus.notDownloaded,
        );
        expect(rig.state.selectedModelId, 'base-en');
        expect(rig.state.installedModels.map((model) => model.id), ['base-en']);
        expect(store.downloadRequests, isEmpty);
        expect(store.installedRequests, hasLength(1));
      },
    );

    test('tracks download progress and selects a completed model', () async {
      final store = FakeVoiceModelStore();
      final rig = _ModelsRig(store);
      addTearDown(rig.dispose);
      await rig.boot();

      await rig.controller.download('tiny-en');
      // A second tap while downloading is ignored.
      await rig.controller.download('tiny-en');

      expect(store.downloadRequests, ['tiny-en']);
      var entry = rig.state.entryFor('tiny-en');
      expect(entry.status, VoiceModelStatus.downloading);
      expect(entry.totalBytes, VoiceModelCatalog.tinyEnglish.sizeBytes);
      expect(entry.percent, 0);
      expect(rig.state.selectedModelId, isNull);

      store.emitDownloadProgress('tiny-en', 0.5);
      await _flush();
      entry = rig.state.entryFor('tiny-en');
      expect(entry.percent, 50);
      expect(
        entry.receivedBytes,
        (VoiceModelCatalog.tinyEnglish.sizeBytes * 0.5).round(),
      );
      expect(rig.state.selectedModelId, isNull);

      await store.completeDownload('tiny-en');
      await _flush();

      entry = rig.state.entryFor('tiny-en');
      expect(entry.status, VoiceModelStatus.installed);
      expect(entry.error, isNull);
      expect(rig.state.selectedModelId, 'tiny-en');
    });

    test(
      'reports checksum failures, survives refresh, and lets the user retry',
      () async {
        final store = FakeVoiceModelStore();
        final logs = <LogRecord>[];
        final rig = _ModelsRig(store, logs: logs);
        addTearDown(rig.dispose);
        await rig.boot();

        store.downloadError = const FormatException('digest did not match');
        await rig.controller.download('tiny-en');
        await _flush();

        var entry = rig.state.entryFor('tiny-en');
        expect(entry.status, VoiceModelStatus.failed);
        expect(entry.error, VoiceModelError.checksum);
        final failure = logs.last;
        expect(failure.event, 'voice.model_download_failed');
        expect(failure.level, LogLevel.error);
        expect(failure.errorType, 'FormatException');
        expect(failure.data, {
          'feature': 'voice',
          'mode': 'tiny-en',
          'status': 'checksum',
        });

        await rig.controller.refresh();
        entry = rig.state.entryFor('tiny-en');
        expect(entry.status, VoiceModelStatus.failed);
        expect(entry.error, VoiceModelError.checksum);

        // Retrying clears the error and installs the model.
        await rig.controller.download('tiny-en');
        entry = rig.state.entryFor('tiny-en');
        expect(entry.status, VoiceModelStatus.downloading);
        expect(entry.error, isNull);
        store.emitDownloadProgress('tiny-en', 0.25);
        await _flush();
        await store.completeDownload('tiny-en');
        await _flush();

        expect(
          rig.state.entryFor('tiny-en').status,
          VoiceModelStatus.installed,
        );
        expect(rig.state.selectedModelId, 'tiny-en');
        _expectPrivacySafeLogs(logs);
      },
    );

    test(
      'maps download failures to network, storage, and unknown errors',
      () async {
        final failures = <(Object, VoiceModelError)>[
          (const SocketException('offline'), VoiceModelError.network),
          (const HttpException('HTTP 503'), VoiceModelError.network),
          (TimeoutException('slow'), VoiceModelError.network),
          (const FileSystemException('disk full'), VoiceModelError.storage),
          (StateError('unexpected'), VoiceModelError.unknown),
        ];
        for (final (error, kind) in failures) {
          final store = FakeVoiceModelStore()..downloadError = error;
          final rig = _ModelsRig(store);
          addTearDown(rig.dispose);
          await rig.boot();

          await rig.controller.download('tiny-en');
          await _flush();

          final entry = rig.state.entryFor('tiny-en');
          expect(entry.status, VoiceModelStatus.failed, reason: '$error');
          expect(entry.error, kind, reason: '$error');
          expect(rig.state.selectedModelId, isNull, reason: '$error');
        }
      },
    );

    test(
      'cancel stops a download and a later download resumes from zero',
      () async {
        final store = FakeVoiceModelStore();
        final logs = <LogRecord>[];
        final rig = _ModelsRig(store, logs: logs);
        addTearDown(rig.dispose);
        await rig.boot();

        await rig.controller.download('tiny-en');
        store.emitDownloadProgress('tiny-en', 0.25);
        await _flush();
        expect(rig.state.entryFor('tiny-en').percent, 25);

        await rig.controller.cancelDownload('tiny-en');

        expect(store.cancelledDownloads, ['tiny-en']);
        expect(
          rig.state.entryFor('tiny-en').status,
          VoiceModelStatus.notDownloaded,
        );
        expect(rig.state.entryFor('tiny-en').receivedBytes, 0);
        expect(logs.last.event, 'voice.model_download');
        expect(logs.last.data['phase'], 'cancelled');

        // Progress events from the cancelled stream are ignored.
        store.emitDownloadProgress('tiny-en', 0.9);
        await _flush();
        expect(rig.state.entryFor('tiny-en').percent, 0);

        await rig.controller.download('tiny-en');
        expect(store.downloadRequests, ['tiny-en', 'tiny-en']);
        store.emitDownloadProgress('tiny-en', 0.75);
        await _flush();
        expect(rig.state.entryFor('tiny-en').percent, 75);
        await store.completeDownload('tiny-en');
        await _flush();
        expect(
          rig.state.entryFor('tiny-en').status,
          VoiceModelStatus.installed,
        );
        _expectPrivacySafeLogs(logs);
      },
    );

    test(
      'deleting an active download cancels it and removes partial data',
      () async {
        final store = FakeVoiceModelStore();
        final rig = _ModelsRig(store);
        addTearDown(rig.dispose);
        await rig.boot();

        await rig.controller.download('tiny-en');
        store.emitDownloadProgress('tiny-en', 0.2);
        await _flush();

        await rig.controller.deleteModel('tiny-en');

        expect(store.cancelledDownloads, ['tiny-en']);
        expect(store.deleteRequests, ['tiny-en']);
        expect(
          rig.state.entryFor('tiny-en').status,
          VoiceModelStatus.notDownloaded,
        );
        expect(rig.state.entryFor('tiny-en').receivedBytes, 0);
        expect(rig.state.selectedModelId, isNull);
      },
    );

    test(
      'reports delete failures without losing the installed entry',
      () async {
        final store = FakeVoiceModelStore(installed: ['tiny-en']);
        final logs = <LogRecord>[];
        final rig = _ModelsRig(store, logs: logs);
        addTearDown(rig.dispose);
        await rig.boot();

        store.deleteError = const FileSystemException('disk busy');
        await rig.controller.deleteModel('tiny-en');

        var entry = rig.state.entryFor('tiny-en');
        expect(entry.status, VoiceModelStatus.failed);
        expect(entry.error, VoiceModelError.storage);
        expect(store.installedIds, contains('tiny-en'));
        final failure = logs.last;
        expect(failure.event, 'voice.model_delete_failed');
        expect(failure.errorType, 'FileSystemException');
        expect(failure.data, {'feature': 'voice', 'mode': 'tiny-en'});
        _expectPrivacySafeLogs(logs);

        await rig.controller.deleteModel('tiny-en');
        entry = rig.state.entryFor('tiny-en');
        expect(entry.status, VoiceModelStatus.notDownloaded);
        expect(rig.state.selectedModelId, isNull);
        expect(store.installedIds, isEmpty);
      },
    );

    test(
      'selects only installed models and falls back when one is deleted',
      () async {
        final store = FakeVoiceModelStore(
          installed: ['tiny-en', 'small-multi'],
        );
        final rig = _ModelsRig(store);
        addTearDown(rig.dispose);
        await rig.boot();

        expect(rig.state.selectedModelId, 'tiny-en');
        expect(rig.state.installedModels.map((model) => model.id), [
          'tiny-en',
          'small-multi',
        ]);

        rig.controller.selectModel('base-en');
        expect(rig.state.selectedModelId, 'tiny-en');

        rig.controller.selectModel('small-multi');
        expect(rig.state.selectedModelId, 'small-multi');

        await rig.controller.deleteModel('small-multi');
        expect(rig.state.selectedModelId, 'tiny-en');
        expect(rig.state.installedModels.map((model) => model.id), ['tiny-en']);

        await rig.controller.deleteModel('tiny-en');
        expect(rig.state.selectedModelId, isNull);
      },
    );

    test('reportCorrupt removes a damaged file and clears selection', () async {
      final store = FakeVoiceModelStore(installed: ['tiny-en']);
      final logs = <LogRecord>[];
      final rig = _ModelsRig(store, logs: logs);
      addTearDown(rig.dispose);
      await rig.boot();

      await rig.controller.reportCorrupt('tiny-en');

      expect(store.deleteRequests, ['tiny-en']);
      expect(
        rig.state.entryFor('tiny-en').status,
        VoiceModelStatus.notDownloaded,
      );
      expect(rig.state.selectedModelId, isNull);
      expect(logs.last.event, 'voice.model_corrupt');
      expect(logs.last.data['mode'], 'tiny-en');
      _expectPrivacySafeLogs(logs);
    });

    test(
      'recovers from a failed storage scan and keeps busy entries intact',
      () async {
        final store = FakeVoiceModelStore(installed: ['tiny-en'])
          ..failInstalledScan = true;
        final logs = <LogRecord>[];
        final rig = _ModelsRig(store, logs: logs);
        addTearDown(rig.dispose);

        await rig.boot();

        expect(
          rig.state.entryFor('tiny-en').status,
          VoiceModelStatus.notDownloaded,
        );
        expect(rig.state.selectedModelId, isNull);
        expect(logs.single.event, 'voice.models_scan_failed');
        expect(logs.single.errorType, 'FileSystemLikeException');

        store.failInstalledScan = false;
        await rig.controller.refresh();
        expect(
          rig.state.entryFor('tiny-en').status,
          VoiceModelStatus.installed,
        );
        expect(rig.state.selectedModelId, 'tiny-en');

        await rig.controller.download('base-en');
        store.emitDownloadProgress('base-en', 0.4);
        await _flush();
        await rig.controller.refresh();

        expect(
          rig.state.entryFor('base-en').status,
          VoiceModelStatus.downloading,
        );
        expect(rig.state.entryFor('base-en').percent, 40);
        expect(rig.state.selectedModelId, 'tiny-en');
        _expectPrivacySafeLogs(logs);
      },
    );

    test(
      'imports a picked file and selects it without logging the path',
      () async {
        final store = FakeVoiceModelStore();
        final logs = <LogRecord>[];
        final rig = _ModelsRig(store, logs: logs);
        addTearDown(rig.dispose);
        await rig.boot();

        await rig.controller.importModel(
          'tiny-en',
          '/user/secret-folder/ggml-tiny.en.bin',
        );

        expect(store.importRequests, ['tiny-en']);
        expect(
          rig.state.entryFor('tiny-en').status,
          VoiceModelStatus.installed,
        );
        expect(rig.state.selectedModelId, 'tiny-en');
        expect(logs.last.event, 'voice.model_import');
        expect(logs.last.data['phase'], 'completed');
        for (final record in logs) {
          for (final value in record.data.values) {
            expect('$value', isNot(contains('secret-folder')));
          }
        }
        _expectPrivacySafeLogs(logs);
      },
    );

    test(
      'rejects a mismatched import and passes custom URLs through',
      () async {
        final store = FakeVoiceModelStore();
        final logs = <LogRecord>[];
        final rig = _ModelsRig(store, logs: logs);
        addTearDown(rig.dispose);
        await rig.boot();

        store.importError = const FormatException('size mismatch');
        await rig.controller.importModel('tiny-en', '/picked/other.bin');

        var entry = rig.state.entryFor('tiny-en');
        expect(entry.status, VoiceModelStatus.failed);
        expect(entry.error, VoiceModelError.importMismatch);
        expect(rig.state.selectedModelId, isNull);
        expect(logs.last.event, 'voice.model_import_failed');
        expect(logs.last.data['status'], 'importMismatch');

        // A pasted URL is forwarded to the store for the chosen model.
        final uri = Uri.parse('https://example.com/ggml-tiny.en.bin');
        await rig.controller.download('tiny-en', url: uri);
        expect(store.downloadRequests, ['tiny-en']);
        expect(store.downloadUrls, [uri]);
        entry = rig.state.entryFor('tiny-en');
        expect(entry.status, VoiceModelStatus.downloading);
        _expectPrivacySafeLogs(logs);
      },
    );

    test(
      'logs only whitelisted metadata across download, select, and delete',
      () async {
        final store = FakeVoiceModelStore(installed: ['tiny-en']);
        final logs = <LogRecord>[];
        final rig = _ModelsRig(store, logs: logs);
        addTearDown(rig.dispose);
        await rig.boot();

        await rig.controller.download('base-en');
        expect(logs.last.event, 'voice.model_download');
        expect(logs.last.data['phase'], 'started');
        expect(logs.last.data['duration_ms'], isNull);

        store.emitDownloadProgress('base-en', 0.5);
        await _flush();
        await store.completeDownload('base-en');
        await _flush();
        expect(logs.last.event, 'voice.model_download');
        expect(logs.last.data['phase'], 'completed');
        expect(logs.last.data['duration_ms'], isA<int>());

        rig.controller.selectModel('base-en');
        expect(logs.last.event, 'voice.model_select');
        expect(logs.last.data, {
          'feature': 'voice',
          'mode': 'base-en',
          'status': 'ok',
        });

        await rig.controller.deleteModel('base-en');
        expect(logs.last.event, 'voice.model_delete');
        expect(logs.last.data['phase'], 'completed');
        _expectPrivacySafeLogs(logs);
      },
    );
  });
}
