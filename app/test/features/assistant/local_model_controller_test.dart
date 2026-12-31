import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/core/logging/app_logger.dart';
import 'package:local_ai_notes/core/providers/app_providers.dart';
import 'package:local_ai_notes/features/assistant/application/assistant_providers.dart';
import 'package:local_ai_notes/features/assistant/application/local_model_state.dart';
import 'package:local_ai_notes/features/assistant/data/local_model_store.dart';
import 'package:local_ai_notes/features/assistant/domain/local_model_catalog.dart';

import '../../helpers/local_model_fakes.dart';

Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  late List<LogRecord> records;
  late FakeLocalModelStore store;
  late FakeDeviceMemoryProvider memory;

  ProviderContainer buildContainer() {
    final container = ProviderContainer(
      overrides: [
        appLoggerProvider.overrideWithValue(
          AppLogger(name: 'test', sink: records.add),
        ),
        deviceMemoryProvider.overrideWithValue(memory),
        localModelStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  setUp(() {
    records = [];
    store = FakeLocalModelStore();
    memory = FakeDeviceMemoryProvider(8_000_000_000);
  });

  test(
    'blocks download on low-RAM devices and records the detected RAM',
    () async {
      memory = FakeDeviceMemoryProvider(2_000_000_000);
      final container = buildContainer();

      await container.read(localModelControllerProvider.notifier).refresh();

      final state = container.read(localModelControllerProvider);
      expect(state.status, LocalModelStatus.gateBlocked);
      expect(state.totalMemoryBytes, 2_000_000_000);

      await container.read(localModelControllerProvider.notifier).download();
      expect(store.downloadCalls, 0);
      expect(
        container.read(localModelControllerProvider).status,
        LocalModelStatus.gateBlocked,
      );
    },
  );

  test('unknown RAM also keeps the gate closed', () async {
    memory = FakeDeviceMemoryProvider(null);
    final container = buildContainer();

    await container.read(localModelControllerProvider.notifier).refresh();

    expect(
      container.read(localModelControllerProvider).status,
      LocalModelStatus.gateBlocked,
    );
    await container.read(localModelControllerProvider.notifier).download();
    expect(store.downloadCalls, 0);
  });

  test(
    'downloads with progress on a 6 GB-class device, then deletes',
    () async {
      final container = buildContainer();
      final notifier = container.read(localModelControllerProvider.notifier);
      await notifier.refresh();
      expect(
        container.read(localModelControllerProvider).status,
        LocalModelStatus.notDownloaded,
      );
      expect(store.downloadCalls, 0, reason: 'no automatic download');

      await notifier.download();
      expect(store.downloadCalls, 1);
      expect(
        container.read(localModelControllerProvider).status,
        LocalModelStatus.downloading,
      );

      store.emitProgress(0.5);
      await _flush();
      var state = container.read(localModelControllerProvider);
      expect(state.percent, 50);
      expect(state.fraction, closeTo(0.5, 0.001));

      store.completeDownload();
      await _flush();
      state = container.read(localModelControllerProvider);
      expect(state.status, LocalModelStatus.installed);
      expect(store.installed, isTrue);

      await notifier.deleteModel();
      state = container.read(localModelControllerProvider);
      expect(state.status, LocalModelStatus.notDownloaded);
      expect(store.deleteCalls, 1);
      expect(store.installed, isFalse);
    },
  );

  test(
    'cancelling a download cleans the partial file and ignores late bytes',
    () async {
      final container = buildContainer();
      final notifier = container.read(localModelControllerProvider.notifier);
      await notifier.refresh();
      await notifier.download();

      store.emitProgress(0.25);
      await _flush();
      expect(container.read(localModelControllerProvider).percent, 25);

      await notifier.cancelDownload();
      await _flush();
      final state = container.read(localModelControllerProvider);
      expect(state.status, LocalModelStatus.notDownloaded);
      expect(state.receivedBytes, 0);
      expect(store.deleteCalls, 1, reason: 'partial file removed on cancel');

      store.emitProgress(0.9);
      await _flush();
      expect(
        container.read(localModelControllerProvider).status,
        LocalModelStatus.notDownloaded,
      );
    },
  );

  test('checksum failure maps to a retryable failed state', () async {
    store.downloadError = const FormatException('digest mismatch');
    final container = buildContainer();
    final notifier = container.read(localModelControllerProvider.notifier);
    await notifier.refresh();
    await notifier.download();
    await _flush();
    await _flush();

    var state = container.read(localModelControllerProvider);
    expect(state.status, LocalModelStatus.failed);
    expect(state.error, LocalModelError.checksum);

    // Retry after fixing the cause succeeds.
    store.downloadError = null;
    await notifier.download();
    store.completeDownload();
    await _flush();
    state = container.read(localModelControllerProvider);
    expect(state.status, LocalModelStatus.installed);
  });

  test('network failure maps to the network error kind', () async {
    store.downloadError = const SocketException('no route to host');
    final container = buildContainer();
    final notifier = container.read(localModelControllerProvider.notifier);
    await notifier.refresh();
    await notifier.download();
    await _flush();
    await _flush();

    final state = container.read(localModelControllerProvider);
    expect(state.status, LocalModelStatus.failed);
    expect(state.error, LocalModelError.network);
  });

  test('already-installed model is reported without downloading', () async {
    store.installed = true;
    final container = buildContainer();

    await container.read(localModelControllerProvider.notifier).refresh();

    expect(
      container.read(localModelControllerProvider).status,
      LocalModelStatus.installed,
    );
    expect(store.downloadCalls, 0);
  });

  test(
    'larger catalog models need the 6 GB tier even when 0.6B fits',
    () async {
      memory = FakeDeviceMemoryProvider(5500000000);
      final container = buildContainer();
      final notifier = container.read(localModelControllerProvider.notifier);
      await notifier.refresh();
      await _flush(); // Let the build-scheduled refresh settle first.
      await notifier.downloadModel(LocalModelCatalog.qwen25_15b);
      expect(store.downloadCalls, 0);
      expect(
        container.read(localModelControllerProvider).status,
        LocalModelStatus.gateBlocked,
      );

      await notifier.downloadModel(LocalModelCatalog.intentModel);
      expect(store.downloadCalls, 1);
      store.completeDownload();
      await _flush();
      expect(
        container.read(localModelControllerProvider).status,
        LocalModelStatus.installed,
      );
    },
  );

  test('importing a GGUF marks the custom model installed', () async {
    final container = buildContainer();
    final notifier = container.read(localModelControllerProvider.notifier);
    await notifier.refresh();

    await notifier.importModel('/picked/model.gguf');

    expect(store.importCalls, 1);
    expect(store.lastImportedPath, '/picked/model.gguf');
    final state = container.read(localModelControllerProvider);
    expect(state.status, LocalModelStatus.installed);
    expect(state.activeModelId, 'custom');
    expect(state.isModelInstalled('custom'), isTrue);
  });

  test('invalid GGUF from URL maps to the invalid-model error', () async {
    store.downloadError = const InvalidModelFileException();
    final container = buildContainer();
    final notifier = container.read(localModelControllerProvider.notifier);
    await notifier.refresh();

    await notifier.downloadFromUrl(Uri.parse('https://example.com/x.gguf'));
    await _flush();
    await _flush();

    final state = container.read(localModelControllerProvider);
    expect(state.status, LocalModelStatus.failed);
    expect(state.error, LocalModelError.invalidModel);
    expect(store.lastDownloadUrl.toString(), 'https://example.com/x.gguf');
    for (final record in records) {
      for (final value in record.data.values) {
        expect(value.toString(), isNot(contains('example.com')));
      }
    }
  });

  test('logs contain no paths, URLs, or user content', () async {
    final container = buildContainer();
    final notifier = container.read(localModelControllerProvider.notifier);
    await notifier.refresh();
    await notifier.download();
    store.completeDownload();
    await _flush();
    await notifier.deleteModel();

    expect(records, isNotEmpty);
    for (final record in records) {
      for (final value in record.data.values) {
        expect(value.toString(), isNot(contains('http')));
        expect(value.toString(), isNot(contains('llm_models')));
        expect(value.toString(), isNot(contains('/')));
      }
    }
    expect(records.any((r) => r.event == 'ai.local_model_download'), isTrue);
  });
}
