import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/app_providers.dart';
import '../data/voice_model_store.dart';
import '../domain/voice_model.dart';
import 'voice_models_state.dart';
import 'voice_providers.dart';

/// Owns the lazy model download manager: installed status, download progress,
/// checksum verification results, selection, and deletion.
///
/// Never downloads anything automatically; files are only fetched when
/// [download] is called from the model manager UI.
class VoiceModelsController extends Notifier<VoiceModelsState> {
  final Map<String, StreamSubscription<VoiceDownloadProgress>> _subscriptions =
      {};
  final Map<String, int> _generation = {};
  final Map<String, Stopwatch> _stopwatches = {};
  bool _disposed = false;

  VoiceModelStore get _store => ref.read(voiceModelStoreProvider);

  @override
  VoiceModelsState build() {
    ref.onDispose(() {
      _disposed = true;
      for (final subscription in _subscriptions.values) {
        unawaited(subscription.cancel());
      }
      _subscriptions.clear();
    });
    unawaited(Future<void>.microtask(refresh));
    return VoiceModelsState.initial();
  }

  /// Re-reads installed files from app storage.
  Future<void> refresh() async {
    if (_disposed) {
      return;
    }
    Set<String> installed;
    try {
      installed = await _store.installedModelIds(VoiceModelCatalog.models);
    } catch (error, stackTrace) {
      if (_disposed) {
        return;
      }
      ref
          .read(appLoggerProvider)
          .error(
            'voice.models_scan_failed',
            error,
            stackTrace,
            data: {'feature': 'voice'},
          );
      installed = const <String>{};
    }
    if (_disposed) {
      return;
    }
    final next = <String, VoiceModelEntry>{};
    for (final model in VoiceModelCatalog.models) {
      final current = state.entries[model.id];
      if (current != null && current.isBusy) {
        next[model.id] = current;
      } else if (installed.contains(model.id)) {
        next[model.id] = VoiceModelEntry.installed;
      } else if (current != null &&
          current.status == VoiceModelStatus.failed &&
          current.error != null) {
        next[model.id] = current;
      } else {
        next[model.id] = VoiceModelEntry.notDownloaded;
      }
    }
    state = VoiceModelsState(
      entries: Map.unmodifiable(next),
      selectedModelId: _resolveSelection(next, state.selectedModelId),
    );
  }

  /// Downloads [modelId] if it is not already downloading/installed.
  ///
  /// [url] optionally overrides the pinned URL (a pasted download link);
  /// size/SHA-256 verification still uses the catalog entry.
  Future<void> download(String modelId, {Uri? url}) async {
    final model = VoiceModelCatalog.byId(modelId);
    if (model == null || _disposed) {
      return;
    }
    final current = state.entryFor(modelId);
    if (current.isBusy) {
      return;
    }
    final generation = (_generation[modelId] ?? 0) + 1;
    _generation[modelId] = generation;
    _setEntry(
      modelId,
      VoiceModelEntry(
        status: VoiceModelStatus.downloading,
        totalBytes: model.sizeBytes,
      ),
    );
    unawaited(
      ref
          .read(appNotificationsProvider)
          .beginModelWork('Downloading speech model…'),
    );
    final stopwatch = Stopwatch()..start();
    _stopwatches[modelId] = stopwatch;
    ref.read(appLoggerProvider).info('voice.model_download', {
      'feature': 'voice',
      'mode': modelId,
      'phase': 'started',
      'status': 'ok',
    });

    try {
      final subscription = _store
          .download(model, url: url)
          .listen(
            (progress) {
              if (_disposed || _generation[modelId] != generation) {
                return;
              }
              _setEntry(
                modelId,
                VoiceModelEntry(
                  status: VoiceModelStatus.downloading,
                  receivedBytes: progress.receivedBytes,
                  totalBytes: progress.totalBytes > 0
                      ? progress.totalBytes
                      : model.sizeBytes,
                ),
              );
            },
            onError: (Object error, StackTrace stackTrace) {
              _handleDownloadError(modelId, error, stackTrace, generation);
            },
            onDone: () {
              _handleDownloadDone(modelId, generation);
            },
            cancelOnError: true,
          );
      if (_disposed || _generation[modelId] != generation) {
        unawaited(subscription.cancel());
        return;
      }
      _subscriptions[modelId] = subscription;
    } catch (error, stackTrace) {
      _handleDownloadError(modelId, error, stackTrace, generation);
    }
  }

  /// Imports a user-picked model file for [modelId] from [sourcePath].
  ///
  /// The store copies the file into app storage and verifies its size and
  /// SHA-256 against the catalog; a mismatch (wrong model, TinyASR pack,
  /// safetensors/ONNX file) fails with [VoiceModelError.importMismatch].
  /// The source path is never logged.
  Future<void> importModel(String modelId, String sourcePath) async {
    final model = VoiceModelCatalog.byId(modelId);
    if (model == null || _disposed) {
      return;
    }
    if (state.entryFor(modelId).isBusy) {
      return;
    }
    _setEntry(
      modelId,
      VoiceModelEntry(
        status: VoiceModelStatus.importing,
        totalBytes: model.sizeBytes,
      ),
    );
    unawaited(
      ref
          .read(appNotificationsProvider)
          .beginModelWork('Importing speech model…'),
    );
    final stopwatch = Stopwatch()..start();
    ref.read(appLoggerProvider).info('voice.model_import', {
      'feature': 'voice',
      'mode': modelId,
      'phase': 'started',
      'status': 'ok',
    });
    try {
      await _store.importModel(model, sourcePath);
    } catch (error, stackTrace) {
      if (_disposed) {
        return;
      }
      final kind = switch (error) {
        FormatException() => VoiceModelError.importMismatch,
        FileSystemException() => VoiceModelError.storage,
        _ => VoiceModelError.unknown,
      };
      _setEntry(
        modelId,
        VoiceModelEntry(status: VoiceModelStatus.failed, error: kind),
      );
      ref
          .read(appLoggerProvider)
          .error(
            'voice.model_import_failed',
            error,
            stackTrace,
            data: {'feature': 'voice', 'mode': modelId, 'status': kind.name},
          );
      unawaited(ref.read(appNotificationsProvider).endModelWork());
      return;
    }
    if (_disposed) {
      return;
    }
    final next = Map<String, VoiceModelEntry>.of(state.entries);
    next[modelId] = VoiceModelEntry.installed;
    final selected = state.selectedModelId;
    final keepSelected =
        selected != null && (next[selected]?.isInstalled ?? false);
    state = VoiceModelsState(
      entries: Map.unmodifiable(next),
      selectedModelId: keepSelected ? selected : modelId,
    );
    unawaited(ref.read(completionFeedbackProvider).playCompletion());
    unawaited(ref.read(appNotificationsProvider).endModelWork());
    final importSpec = VoiceModelCatalog.byId(modelId);
    unawaited(
      ref
          .read(appNotificationsProvider)
          .showCompletion(
            title: 'Speech model ready',
            body:
                '${importSpec?.displayName ?? 'Speech model'} is installed '
                'and ready to dictate.',
          ),
    );
    ref.read(appLoggerProvider).info('voice.model_import', {
      'feature': 'voice',
      'mode': modelId,
      'phase': 'completed',
      'status': 'ok',
      'duration_ms': stopwatch.elapsedMilliseconds,
    });
  }

  /// Stops an active download. Partial bytes stay on disk for resume.
  Future<void> cancelDownload(String modelId) async {
    if (_disposed || !state.entryFor(modelId).isDownloading) {
      return;
    }
    unawaited(ref.read(appNotificationsProvider).endModelWork());
    _generation[modelId] = (_generation[modelId] ?? 0) + 1;
    final subscription = _subscriptions.remove(modelId);
    unawaited(_cancelSubscription(subscription));
    _stopwatches.remove(modelId);
    if (_disposed) {
      return;
    }
    _setEntry(modelId, VoiceModelEntry.notDownloaded);
    ref.read(appLoggerProvider).info('voice.model_download', {
      'feature': 'voice',
      'mode': modelId,
      'phase': 'cancelled',
      'status': 'ok',
    });
  }

  Future<void> _cancelSubscription(
    StreamSubscription<VoiceDownloadProgress>? subscription,
  ) async {
    if (subscription == null) {
      return;
    }
    try {
      // Reset the UI state first: cancel() may wait on transport teardown.
      await subscription.cancel();
    } catch (_) {
      // The download was abandoned; a teardown error needs no recovery.
    }
  }

  /// Deletes [modelId] and any partial download from app storage.
  Future<void> deleteModel(String modelId) async {
    final model = VoiceModelCatalog.byId(modelId);
    if (model == null || _disposed) {
      return;
    }
    if (state.entryFor(modelId).isDownloading) {
      await cancelDownload(modelId);
    }
    if (_disposed) {
      return;
    }
    _setEntry(modelId, VoiceModelEntry.deleting);
    try {
      await _store.delete(model);
    } catch (error, stackTrace) {
      if (_disposed) {
        return;
      }
      _setEntry(
        modelId,
        const VoiceModelEntry(
          status: VoiceModelStatus.failed,
          error: VoiceModelError.storage,
        ),
      );
      ref
          .read(appLoggerProvider)
          .error(
            'voice.model_delete_failed',
            error,
            stackTrace,
            data: {'feature': 'voice', 'mode': modelId},
          );
      return;
    }
    if (_disposed) {
      return;
    }
    final next = Map<String, VoiceModelEntry>.of(state.entries);
    next[modelId] = VoiceModelEntry.notDownloaded;
    final selected = state.selectedModelId == modelId
        ? _resolveSelection(next, null)
        : state.selectedModelId;
    state = VoiceModelsState(
      entries: Map.unmodifiable(next),
      selectedModelId: selected,
    );
    ref.read(appLoggerProvider).info('voice.model_delete', {
      'feature': 'voice',
      'mode': modelId,
      'phase': 'completed',
      'status': 'ok',
    });
  }

  /// Removes a model file that failed checksum verification.
  Future<void> reportCorrupt(String modelId) async {
    final model = VoiceModelCatalog.byId(modelId);
    if (model == null || _disposed) {
      return;
    }
    try {
      await _store.delete(model);
    } catch (error, stackTrace) {
      if (_disposed) {
        return;
      }
      _setEntry(
        modelId,
        const VoiceModelEntry(
          status: VoiceModelStatus.failed,
          error: VoiceModelError.storage,
        ),
      );
      ref
          .read(appLoggerProvider)
          .error(
            'voice.model_corrupt_delete_failed',
            error,
            stackTrace,
            data: {'feature': 'voice', 'mode': modelId},
          );
      return;
    }
    if (_disposed) {
      return;
    }
    final next = Map<String, VoiceModelEntry>.of(state.entries);
    next[modelId] = VoiceModelEntry.notDownloaded;
    state = VoiceModelsState(
      entries: Map.unmodifiable(next),
      selectedModelId: state.selectedModelId == modelId
          ? _resolveSelection(next, null)
          : state.selectedModelId,
    );
    ref.read(appLoggerProvider).warning('voice.model_corrupt', {
      'feature': 'voice',
      'mode': modelId,
      'status': 'removed',
    });
  }

  /// Marks [modelId] as the active dictation model when it is installed.
  void selectModel(String modelId) {
    if (_disposed || !state.entryFor(modelId).isInstalled) {
      return;
    }
    if (state.selectedModelId == modelId) {
      return;
    }
    state = state.copyWith(selectedModelId: modelId);
    ref.read(appLoggerProvider).info('voice.model_select', {
      'feature': 'voice',
      'mode': modelId,
      'status': 'ok',
    });
  }

  void _setEntry(String modelId, VoiceModelEntry entry) {
    if (_disposed) {
      return;
    }
    state = state.copyWith(
      entries: Map.unmodifiable({...state.entries, modelId: entry}),
    );
  }

  void _handleDownloadError(
    String modelId,
    Object error,
    StackTrace stackTrace,
    int generation,
  ) {
    if (_disposed || _generation[modelId] != generation) {
      return;
    }
    unawaited(ref.read(appNotificationsProvider).endModelWork());
    _subscriptions.remove(modelId);
    _stopwatches.remove(modelId);
    final kind = switch (error) {
      FormatException() => VoiceModelError.checksum,
      SocketException() ||
      HttpException() ||
      TimeoutException() ||
      HandshakeException() => VoiceModelError.network,
      FileSystemException() => VoiceModelError.storage,
      _ => VoiceModelError.unknown,
    };
    _setEntry(
      modelId,
      VoiceModelEntry(status: VoiceModelStatus.failed, error: kind),
    );
    final logger = ref.read(appLoggerProvider);
    logger.error(
      'voice.model_download_failed',
      error,
      stackTrace,
      data: {'feature': 'voice', 'mode': modelId, 'status': kind.name},
    );
  }

  void _handleDownloadDone(String modelId, int generation) {
    if (_disposed || _generation[modelId] != generation) {
      return;
    }
    _subscriptions.remove(modelId);
    final elapsedMs = _stopwatches.remove(modelId)?.elapsedMilliseconds ?? 0;
    final current = state.entryFor(modelId);
    if (current.status != VoiceModelStatus.downloading) {
      return;
    }
    final next = Map<String, VoiceModelEntry>.of(state.entries);
    next[modelId] = VoiceModelEntry.installed;
    final selected = state.selectedModelId;
    final keepSelected =
        selected != null && (next[selected]?.isInstalled ?? false);
    state = VoiceModelsState(
      entries: Map.unmodifiable(next),
      selectedModelId: keepSelected ? selected : modelId,
    );
    unawaited(ref.read(completionFeedbackProvider).playCompletion());
    unawaited(ref.read(appNotificationsProvider).endModelWork());
    final spec = VoiceModelCatalog.byId(modelId);
    unawaited(
      ref
          .read(appNotificationsProvider)
          .showCompletion(
            title: 'Speech model ready',
            body:
                '${spec?.displayName ?? 'Speech model'} is installed and '
                'ready to dictate.',
          ),
    );
    ref.read(appLoggerProvider).info('voice.model_download', {
      'feature': 'voice',
      'mode': modelId,
      'phase': 'completed',
      'status': 'ok',
      'duration_ms': elapsedMs,
    });
  }

  String? _resolveSelection(
    Map<String, VoiceModelEntry> entries,
    String? preferred,
  ) {
    if (preferred != null && (entries[preferred]?.isInstalled ?? false)) {
      return preferred;
    }
    for (final model in VoiceModelCatalog.models) {
      if (entries[model.id]?.isInstalled ?? false) {
        return model.id;
      }
    }
    return null;
  }
}
