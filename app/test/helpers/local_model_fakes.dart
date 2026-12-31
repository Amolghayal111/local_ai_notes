import 'dart:async';

import 'package:local_ai_notes/domain/assistant/assistant_action.dart';
import 'package:local_ai_notes/features/assistant/data/device_memory.dart';
import 'package:local_ai_notes/features/assistant/data/local_model_store.dart';
import 'package:local_ai_notes/features/assistant/domain/intent_model_service.dart';
import 'package:local_ai_notes/features/assistant/domain/local_model_catalog.dart';

/// In-memory [DeviceMemoryProvider] returning a fixed total (or `null`).
class FakeDeviceMemoryProvider implements DeviceMemoryProvider {
  FakeDeviceMemoryProvider(this.memoryBytes);

  int? memoryBytes;

  @override
  Future<int?> totalMemoryBytes() async => memoryBytes;
}

/// In-memory [LocalModelStore] with a controllable download stream.
class FakeLocalModelStore implements LocalModelStore {
  FakeLocalModelStore({this.installed = false});

  bool installed;

  /// When set, the download stream emits this error instead of progress.
  Object? downloadError;

  /// When set, [delete] throws this error.
  Object? deleteError;

  /// When true, [verifiedPathOrNull] throws a checksum [FormatException].
  bool corrupt = false;

  int downloadCalls = 0;
  int deleteCalls = 0;
  bool disposed = false;

  StreamController<LocalModelDownloadProgress>? _controller;

  void emitProgress(double fraction) {
    final total = LocalModelCatalog.intentModel.sizeBytes;
    _controller?.add(
      LocalModelDownloadProgress(
        receivedBytes: (total * fraction).round(),
        totalBytes: total,
      ),
    );
  }

  void completeDownload() {
    installed = true;
    final controller = _controller;
    _controller = null;
    unawaited(controller?.close());
  }

  @override
  Future<bool> isInstalled() async => installed;

  @override
  Future<String?> verifiedPathOrNull() async {
    if (corrupt) {
      throw const FormatException('fake checksum mismatch');
    }
    return installed ? '/fake/llm_models/Qwen3-0.6B-Q4_K_M.gguf' : null;
  }

  @override
  Stream<LocalModelDownloadProgress> download() {
    downloadCalls++;
    final controller = StreamController<LocalModelDownloadProgress>();
    _controller = controller;
    final error = downloadError;
    if (error != null) {
      scheduleMicrotask(() {
        if (!controller.isClosed) {
          controller.addError(error);
          unawaited(controller.close());
        }
      });
    }
    return controller.stream;
  }

  @override
  Future<void> delete() async {
    deleteCalls++;
    final error = deleteError;
    if (error != null) {
      throw error;
    }
    installed = false;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

/// [IntentModelService] returning a scripted proposal (or throwing).
class FakeIntentModelService implements IntentModelService {
  FakeIntentModelService({this.result, this.error});

  AssistantAction? result;
  Object? error;

  int calls = 0;
  final List<String> inputs = [];

  @override
  Future<AssistantAction?> propose(String input) async {
    calls++;
    inputs.add(input);
    final scriptedError = error;
    if (scriptedError != null) {
      throw scriptedError;
    }
    return result;
  }

  @override
  Future<void> dispose() async {}
}
