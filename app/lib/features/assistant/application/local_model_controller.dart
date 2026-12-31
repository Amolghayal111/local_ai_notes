import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../core/providers/app_providers.dart';
import '../data/local_model_store.dart';
import '../domain/local_model_catalog.dart';
import 'local_model_state.dart';
import 'assistant_providers.dart';

/// Owns the intent-model gate, download progress, and deletion.
///
/// Nothing downloads automatically; the file is fetched only from an
/// explicit user tap, and only when the device clears the RAM gate.
/// Logs carry metadata only (model id kind + phase/status), never paths,
/// URLs, prompts, or user text.
class LocalModelController extends Notifier<LocalModelState> {
  StreamSubscription<LocalModelDownloadProgress>? _subscription;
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

  bool get _gateOpen {
    final memory = state.totalMemoryBytes;
    return memory != null && memory >= LocalModelCatalog.minTotalMemoryBytes;
  }

  /// Re-reads gate + installed status. Busy downloads are kept intact.
  Future<void> refresh() async {
    if (_disposed) {
      return;
    }
    final memory = await ref.read(deviceMemoryProvider).totalMemoryBytes();
    if (_disposed) {
      return;
    }
    var installed = false;
    try {
      installed = await ref.read(localModelStoreProvider).isInstalled();
    } catch (_) {
      installed = false;
    }
    if (_disposed || state.isDownloading) {
      return;
    }
    final gateOpen =
        memory != null && memory >= LocalModelCatalog.minTotalMemoryBytes;
    state = LocalModelState(
      status: installed
          ? LocalModelStatus.installed
          : (gateOpen
                ? LocalModelStatus.notDownloaded
                : LocalModelStatus.gateBlocked),
      totalMemoryBytes: memory,
    );
  }

  /// Downloads the intent model (gate permitting).
  Future<void> download() async {
    if (_disposed || state.isDownloading) {
      return;
    }
    if (state.status == LocalModelStatus.checking) {
      await refresh();
    }
    if (_disposed || state.status == LocalModelStatus.installed) {
      return;
    }
    if (!_gateOpen) {
      state = state.copyWith(status: LocalModelStatus.gateBlocked);
      return;
    }
    final generation = ++_generation;
    final stopwatch = Stopwatch()..start();
    state = state.copyWith(
      status: LocalModelStatus.downloading,
      receivedBytes: 0,
      totalBytes: LocalModelCatalog.intentModel.sizeBytes,
      clearError: true,
    );
    final logger = ref.read(appLoggerProvider);
    logger.info('ai.local_model_download', {
      'feature': 'local_model',
      'mode': LocalModelCatalog.intentModel.id,
      'phase': 'started',
      'status': 'ok',
    });
    try {
      final subscription = ref
          .read(localModelStoreProvider)
          .download()
          .listen(
            (progress) {
              if (_disposed || generation != _generation) {
                return;
              }
              state = state.copyWith(
                receivedBytes: progress.receivedBytes,
                totalBytes: progress.totalBytes > 0
                    ? progress.totalBytes
                    : LocalModelCatalog.intentModel.sizeBytes,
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
              state = state.copyWith(
                status: LocalModelStatus.installed,
                receivedBytes: LocalModelCatalog.intentModel.sizeBytes,
                totalBytes: LocalModelCatalog.intentModel.sizeBytes,
                clearError: true,
              );
              logger.info('ai.local_model_download', {
                'feature': 'local_model',
                'mode': LocalModelCatalog.intentModel.id,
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
    _generation++;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    try {
      await ref.read(localModelStoreProvider).delete();
    } catch (_) {
      // Partial cleanup is best-effort; status below reflects reality.
    }
    if (_disposed) {
      return;
    }
    state = state.copyWith(
      status: _gateOpen
          ? LocalModelStatus.notDownloaded
          : LocalModelStatus.gateBlocked,
      receivedBytes: 0,
      clearError: true,
    );
    ref.read(appLoggerProvider).info('ai.local_model_download', {
      'feature': 'local_model',
      'mode': LocalModelCatalog.intentModel.id,
      'phase': 'cancelled',
      'status': 'ok',
    });
  }

  /// Deletes the downloaded intent model.
  Future<void> deleteModel() async {
    if (_disposed) {
      return;
    }
    if (state.isDownloading) {
      await cancelDownload();
    }
    if (_disposed) {
      return;
    }
    try {
      await ref.read(localModelStoreProvider).delete();
    } catch (error, stackTrace) {
      if (_disposed) {
        return;
      }
      state = state.copyWith(
        status: LocalModelStatus.failed,
        error: LocalModelError.storage,
      );
      ref
          .read(appLoggerProvider)
          .error(
            'ai.local_model_delete_failed',
            error,
            stackTrace,
            data: {
              'feature': 'local_model',
              'mode': LocalModelCatalog.intentModel.id,
            },
          );
      return;
    }
    if (_disposed) {
      return;
    }
    state = state.copyWith(
      status: _gateOpen
          ? LocalModelStatus.notDownloaded
          : LocalModelStatus.gateBlocked,
      receivedBytes: 0,
      clearError: true,
    );
    ref.read(appLoggerProvider).info('ai.local_model_delete', {
      'feature': 'local_model',
      'mode': LocalModelCatalog.intentModel.id,
      'phase': 'completed',
      'status': 'ok',
    });
  }

  void _handleError(Object error, StackTrace stackTrace, int generation) {
    if (_disposed || generation != _generation) {
      return;
    }
    _subscription = null;
    final kind = switch (error) {
      FormatException() => LocalModelError.checksum,
      SocketException() ||
      HttpException() ||
      TimeoutException() ||
      HandshakeException() ||
      http.ClientException() => LocalModelError.network,
      FileSystemException() => LocalModelError.storage,
      _ => LocalModelError.unknown,
    };
    state = state.copyWith(status: LocalModelStatus.failed, error: kind);
    ref
        .read(appLoggerProvider)
        .error(
          'ai.local_model_download_failed',
          error,
          stackTrace,
          data: {
            'feature': 'local_model',
            'mode': LocalModelCatalog.intentModel.id,
            'status': kind.name,
          },
        );
  }
}
