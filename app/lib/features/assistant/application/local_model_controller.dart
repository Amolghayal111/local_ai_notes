import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../core/providers/app_providers.dart';
import '../data/local_model_store.dart';
import '../domain/local_model_catalog.dart';
import 'local_model_state.dart';
import 'assistant_providers.dart';

/// Owns the intent-model RAM gate, downloads (catalog or URL), imports,
/// cancel, and deletion.
///
/// Nothing downloads automatically; a file is fetched only from an
/// explicit user tap, and only when the device clears the RAM gate for
/// that model. Logs carry metadata only (model id kind + phase/status),
/// never paths, URLs, prompts, or user text.
class LocalModelController extends Notifier<LocalModelState> {
  StreamSubscription<LocalModelDownloadProgress>? _subscription;
  LocalModelSpec? _activeSpec;
  int _generation = 0;
  bool _disposed = false;

  @override
  LocalModelState build() {
    ref.onDispose(() {
      _disposed = true;
      _generation++;
      unawaited(_subscription?.cancel());
      _subscription = null;
    });
    unawaited(Future<void>.microtask(refresh));
    return LocalModelState.checking;
  }

  bool _gateOpenFor(LocalModelSpec spec) {
    final memory = state.totalMemoryBytes;
    return memory != null && memory >= spec.minRamBytes;
  }

  bool get _gateOpen => _gateOpenFor(LocalModelCatalog.intentModel);

  /// Re-reads gate + installed status. Busy downloads are kept intact.
  Future<void> refresh() async {
    if (_disposed) {
      return;
    }
    final memory = await ref.read(deviceMemoryProvider).totalMemoryBytes();
    if (_disposed) {
      return;
    }
    var installed = <(LocalModelSpec, String)>[];
    try {
      installed = await ref.read(localModelStoreProvider).installedModels();
    } catch (_) {
      installed = const [];
    }
    if (_disposed || state.isDownloading) {
      return;
    }
    final gateOpen =
        memory != null && memory >= LocalModelCatalog.minTotalMemoryBytes;
    state = LocalModelState(
      status: installed.isNotEmpty
          ? LocalModelStatus.installed
          : (gateOpen
                ? LocalModelStatus.notDownloaded
                : LocalModelStatus.gateBlocked),
      totalMemoryBytes: memory,
      activeModelId: installed.isEmpty ? null : installed.first.$1.id,
      installedIds: Set.unmodifiable(installed.map((entry) => entry.$1.id)),
    );
  }

  /// Downloads the default catalog model (used by the Settings tile).
  Future<void> download() => downloadModel(LocalModelCatalog.intentModel);

  /// Downloads a catalog [spec] (gate permitting for that spec).
  Future<void> downloadModel(LocalModelSpec spec) async {
    if (_disposed || state.isDownloading) {
      return;
    }
    if (state.status == LocalModelStatus.checking) {
      await refresh();
    }
    if (_disposed || state.installedIds.contains(spec.id)) {
      return;
    }
    if (!_gateOpenFor(spec)) {
      state = state.copyWith(
        status: LocalModelStatus.gateBlocked,
        activeModelId: spec.id,
      );
      return;
    }
    _startDownload(
      spec,
      ref.read(localModelStoreProvider).download(spec: spec),
      totalHint: spec.sizeBytes,
    );
  }

  /// Downloads a user-supplied GGUF from an HTTPS [url] into the custom
  /// slot. The URL itself is never logged.
  Future<void> downloadFromUrl(Uri url) {
    return _downloadCustom(
      ref
          .read(localModelStoreProvider)
          .download(spec: LocalModelCatalog.customModel, url: url),
    );
  }

  /// Imports a picked GGUF file into the custom slot.
  Future<void> importModel(String sourcePath) async {
    if (_disposed || state.isDownloading) {
      return;
    }
    if (state.status == LocalModelStatus.checking) {
      await refresh();
    }
    if (_disposed) {
      return;
    }
    const spec = LocalModelCatalog.customModel;
    if (!_gateOpenFor(spec)) {
      state = state.copyWith(
        status: LocalModelStatus.gateBlocked,
        activeModelId: spec.id,
      );
      return;
    }
    final generation = ++_generation;
    _activeSpec = spec;
    final stopwatch = Stopwatch()..start();
    state = state.copyWith(
      status: LocalModelStatus.downloading,
      receivedBytes: 0,
      totalBytes: 0,
      activeModelId: spec.id,
      clearError: true,
    );
    unawaited(
      ref
          .read(appNotificationsProvider)
          .beginModelWork('Importing chat model…'),
    );
    final logger = ref.read(appLoggerProvider);
    logger.info('ai.local_model_download', {
      'feature': 'local_model',
      'mode': spec.id,
      'phase': 'started',
      'status': 'ok',
    });
    try {
      await ref.read(localModelStoreProvider).importModel(spec, sourcePath);
      if (_disposed || generation != _generation) {
        return;
      }
      _activeSpec = null;
      state = state.copyWith(
        status: LocalModelStatus.installed,
        activeModelId: spec.id,
        installedIds: Set.unmodifiable({...state.installedIds, spec.id}),
        clearError: true,
      );
      unawaited(ref.read(appNotificationsProvider).endModelWork());
      unawaited(ref.read(completionFeedbackProvider).playCompletion());
      unawaited(
        ref
            .read(appNotificationsProvider)
            .showCompletion(
              title: 'Chat model ready',
              body: '${spec.displayName} is installed.',
            ),
      );
      logger.info('ai.local_model_download', {
        'feature': 'local_model',
        'mode': spec.id,
        'phase': 'completed',
        'status': 'ok',
        'duration_ms': stopwatch.elapsedMilliseconds,
      });
    } catch (error, stackTrace) {
      _handleError(error, stackTrace, generation);
    }
  }

  Future<void> _downloadCustom(
    Stream<LocalModelDownloadProgress> stream,
  ) async {
    if (_disposed || state.isDownloading) {
      return;
    }
    if (state.status == LocalModelStatus.checking) {
      await refresh();
    }
    if (_disposed) {
      return;
    }
    const spec = LocalModelCatalog.customModel;
    if (!_gateOpenFor(spec)) {
      state = state.copyWith(
        status: LocalModelStatus.gateBlocked,
        activeModelId: spec.id,
      );
      return;
    }
    _startDownload(spec, stream, totalHint: spec.sizeBytes);
  }

  void _startDownload(
    LocalModelSpec spec,
    Stream<LocalModelDownloadProgress> stream, {
    required int totalHint,
  }) {
    final generation = ++_generation;
    _activeSpec = spec;
    final stopwatch = Stopwatch()..start();
    state = state.copyWith(
      status: LocalModelStatus.downloading,
      receivedBytes: 0,
      totalBytes: totalHint,
      activeModelId: spec.id,
      clearError: true,
    );
    unawaited(
      ref
          .read(appNotificationsProvider)
          .beginModelWork('Downloading chat model…'),
    );
    final logger = ref.read(appLoggerProvider);
    logger.info('ai.local_model_download', {
      'feature': 'local_model',
      'mode': spec.id,
      'phase': 'started',
      'status': 'ok',
    });
    try {
      final subscription = stream.listen(
        (progress) {
          if (_disposed || generation != _generation) {
            return;
          }
          state = state.copyWith(
            receivedBytes: progress.receivedBytes,
            totalBytes: progress.totalBytes > 0
                ? progress.totalBytes
                : totalHint,
          );
        },
        onError: (Object error, StackTrace stackTrace) {
          _handleError(error, stackTrace, generation);
        },
        onDone: () {
          if (_disposed || generation != _generation) {
            return;
          }
          _subscription = null;
          _activeSpec = null;
          unawaited(ref.read(appNotificationsProvider).endModelWork());
          unawaited(ref.read(completionFeedbackProvider).playCompletion());
          unawaited(
            ref
                .read(appNotificationsProvider)
                .showCompletion(
                  title: 'Chat model ready',
                  body: '${spec.displayName} is installed.',
                ),
          );
          state = state.copyWith(
            status: LocalModelStatus.installed,
            activeModelId: spec.id,
            receivedBytes: spec.sizeBytes > 0
                ? spec.sizeBytes
                : state.receivedBytes,
            totalBytes: spec.sizeBytes > 0 ? spec.sizeBytes : state.totalBytes,
            installedIds: Set.unmodifiable({...state.installedIds, spec.id}),
            clearError: true,
          );
          logger.info('ai.local_model_download', {
            'feature': 'local_model',
            'mode': spec.id,
            'phase': 'completed',
            'status': 'ok',
            'duration_ms': stopwatch.elapsedMilliseconds,
          });
        },
        cancelOnError: true,
      );
      if (_disposed || generation != _generation) {
        unawaited(subscription.cancel());
        return;
      }
      _subscription = subscription;
    } catch (error, stackTrace) {
      _handleError(error, stackTrace, generation);
    }
  }

  /// Stops an active download and removes the partial file.
  Future<void> cancelDownload() async {
    if (_disposed || !state.isDownloading) {
      return;
    }
    unawaited(ref.read(appNotificationsProvider).endModelWork());
    _generation++;
    final subscription = _subscription;
    _subscription = null;
    final spec = _activeSpec;
    _activeSpec = null;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    try {
      await ref.read(localModelStoreProvider).delete(spec);
    } catch (_) {
      // Partial cleanup is best-effort; status below reflects reality.
    }
    if (_disposed) {
      return;
    }
    state = state.copyWith(
      status: state.installedIds.isNotEmpty
          ? LocalModelStatus.installed
          : (_gateOpen
                ? LocalModelStatus.notDownloaded
                : LocalModelStatus.gateBlocked),
      receivedBytes: 0,
      clearError: true,
    );
    ref.read(appLoggerProvider).info('ai.local_model_download', {
      'feature': 'local_model',
      'mode': spec?.id ?? LocalModelCatalog.intentModel.id,
      'phase': 'cancelled',
      'status': 'ok',
    });
  }

  /// Deletes an installed model (default: the catalog Qwen3-0.6B).
  Future<void> deleteModel([LocalModelSpec? spec]) async {
    if (_disposed) {
      return;
    }
    final target = spec ?? LocalModelCatalog.intentModel;
    if (state.isDownloading && _activeSpec?.id == target.id) {
      await cancelDownload();
    }
    if (_disposed) {
      return;
    }
    try {
      await ref.read(localModelStoreProvider).delete(target);
    } catch (error, stackTrace) {
      if (_disposed) {
        return;
      }
      state = state.copyWith(
        status: LocalModelStatus.failed,
        error: LocalModelError.storage,
        activeModelId: target.id,
      );
      ref
          .read(appLoggerProvider)
          .error(
            'ai.local_model_delete_failed',
            error,
            stackTrace,
            data: {'feature': 'local_model', 'mode': target.id},
          );
      return;
    }
    if (_disposed) {
      return;
    }
    final remaining = {...state.installedIds}..remove(target.id);
    state = state.copyWith(
      status: remaining.isNotEmpty
          ? LocalModelStatus.installed
          : (_gateOpen
                ? LocalModelStatus.notDownloaded
                : LocalModelStatus.gateBlocked),
      receivedBytes: 0,
      activeModelId: remaining.isEmpty ? null : remaining.first,
      clearActive: remaining.isEmpty,
      installedIds: Set.unmodifiable(remaining),
      clearError: true,
    );
    ref.read(appLoggerProvider).info('ai.local_model_delete', {
      'feature': 'local_model',
      'mode': target.id,
      'phase': 'completed',
      'status': 'ok',
    });
  }

  void _handleError(Object error, StackTrace stackTrace, int generation) {
    if (_disposed || generation != _generation) {
      return;
    }
    unawaited(ref.read(appNotificationsProvider).endModelWork());
    _subscription = null;
    final spec = _activeSpec;
    _activeSpec = null;
    final kind = switch (error) {
      InvalidModelFileException() => LocalModelError.invalidModel,
      FormatException() => LocalModelError.checksum,
      SocketException() ||
      HttpException() ||
      TimeoutException() ||
      HandshakeException() ||
      http.ClientException() => LocalModelError.network,
      FileSystemException() => LocalModelError.storage,
      _ => LocalModelError.unknown,
    };
    state = state.copyWith(
      status: LocalModelStatus.failed,
      error: kind,
      activeModelId: spec?.id,
    );
    ref
        .read(appLoggerProvider)
        .error(
          'ai.local_model_download_failed',
          error,
          stackTrace,
          data: {
            'feature': 'local_model',
            'mode': spec?.id ?? LocalModelCatalog.intentModel.id,
            'status': kind.name,
          },
        );
  }
}
