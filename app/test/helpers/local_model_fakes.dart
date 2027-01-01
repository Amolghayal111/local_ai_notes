import 'dart:async';
import 'dart:typed_data';

import 'package:local_ai_notes/domain/assistant/assistant_action.dart';
import 'package:local_ai_notes/core/services/app_notifications.dart';
import 'package:local_ai_notes/core/services/app_permissions.dart';
import 'package:local_ai_notes/core/services/app_update_service.dart';
import 'package:local_ai_notes/core/services/completion_feedback.dart';
import 'package:local_ai_notes/features/assistant/data/device_memory.dart';
import 'package:local_ai_notes/features/assistant/data/local_model_store.dart';
import 'package:local_ai_notes/features/assistant/domain/intent_model_service.dart';
import 'package:local_ai_notes/features/assistant/domain/local_model_catalog.dart';
import 'package:local_ai_notes/features/assistant/domain/local_model_file_picker.dart';
import 'package:local_ai_notes/features/settings/domain/backup_file_picker.dart';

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
  bool customInstalled = false;

  /// When set, the download stream emits this error instead of progress.
  Object? downloadError;

  /// When set, [delete] throws this error.
  Object? deleteError;

  /// When set, [importModel] throws this error.
  Object? importError;

  /// When true, [verifiedPathOrNull] throws a checksum [FormatException].
  bool corrupt = false;

  int downloadCalls = 0;
  int deleteCalls = 0;
  int importCalls = 0;
  bool disposed = false;
  LocalModelSpec? lastDownloadSpec;
  Uri? lastDownloadUrl;
  String? lastImportedPath;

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
    if (lastDownloadSpec?.isCustom ?? false) {
      customInstalled = true;
    } else {
      installed = true;
    }
    final controller = _controller;
    _controller = null;
    unawaited(controller?.close());
  }

  @override
  Future<bool> isInstalled([LocalModelSpec? spec]) async {
    if (spec?.isCustom ?? false) {
      return customInstalled;
    }
    return installed;
  }

  @override
  Future<String?> verifiedPathOrNull([LocalModelSpec? spec]) async {
    if (spec?.isCustom ?? false) {
      return customInstalled ? '/fake/llm_models/custom-model.gguf' : null;
    }
    if (corrupt) {
      throw const FormatException('fake checksum mismatch');
    }
    return installed ? '/fake/llm_models/Qwen3-0.6B-Q4_K_M.gguf' : null;
  }

  @override
  Future<List<(LocalModelSpec, String)>> installedModels() async {
    return [
      if (installed)
        (
          LocalModelCatalog.intentModel,
          '/fake/llm_models/Qwen3-0.6B-Q4_K_M.gguf',
        ),
      if (customInstalled)
        (LocalModelCatalog.customModel, '/fake/llm_models/custom-model.gguf'),
    ];
  }

  @override
  Stream<LocalModelDownloadProgress> download({
    LocalModelSpec? spec,
    Uri? url,
  }) {
    downloadCalls++;
    lastDownloadSpec = spec;
    lastDownloadUrl = url;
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
  Future<void> importModel(LocalModelSpec spec, String sourcePath) async {
    importCalls++;
    lastImportedPath = sourcePath;
    final error = importError;
    if (error != null) {
      throw error;
    }
    if (spec.isCustom) {
      customInstalled = true;
    } else {
      installed = true;
    }
  }

  @override
  Future<void> delete([LocalModelSpec? spec]) async {
    deleteCalls++;
    final error = deleteError;
    if (error != null) {
      throw error;
    }
    if (spec?.isCustom ?? false) {
      customInstalled = false;
    } else {
      installed = false;
    }
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

/// [IntentModelService] returning scripted proposals/summaries.
class FakeIntentModelService implements IntentModelService {
  FakeIntentModelService({this.result, this.error, this.summarizeResult});

  AssistantAction? result;
  Object? error;
  String? summarizeResult;
  Object? summarizeError;

  int calls = 0;
  int summarizeCalls = 0;
  final List<String> inputs = [];
  final List<String> summarizedTexts = [];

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
  Future<String?> summarize(String text) async {
    summarizeCalls++;
    summarizedTexts.add(text);
    final scriptedError = summarizeError;
    if (scriptedError != null) {
      throw scriptedError;
    }
    return summarizeResult;
  }

  @override
  Future<void> dispose() async {}
}

/// Records feedback calls instead of touching real haptics/audio.
class FakeCompletionFeedback implements CompletionFeedback {
  int tabTapCalls = 0;
  int completionCalls = 0;

  @override
  Future<void> playTabTap() async {
    tabTapCalls++;
  }

  @override
  Future<void> playCompletion() async {
    completionCalls++;
  }
}

/// Records completion notifications instead of posting real ones.
class FakeAppNotifications implements AppNotifications {
  final List<({String title, String body})> calls = [];
  final List<String> begunTitles = [];
  int endCalls = 0;

  @override
  Future<void> showCompletion({
    required String title,
    required String body,
  }) async {
    calls.add((title: title, body: body));
  }

  @override
  Future<void> beginModelWork(String title) async {
    begunTitles.add(title);
  }

  @override
  Future<void> endModelWork() async {
    endCalls++;
  }
}

/// Records permission service calls with scripted statuses.
class FakeAppPermissionsService implements AppPermissionsService {
  FakeAppPermissionsService({Map<AppPermission, bool>? initialStatuses})
    : statusMap = initialStatuses ?? {AppPermission.microphone: true};

  Map<AppPermission, bool> statusMap;
  final List<AppPermission> requested = [];
  int openSettingsCalls = 0;
  int installApkCalls = 0;
  bool requestResult = true;
  bool installResult = true;

  @override
  Future<Map<AppPermission, bool>> statuses() async => statusMap;

  @override
  Future<bool> request(AppPermission permission) async {
    requested.add(permission);
    statusMap[permission] = requestResult;
    return requestResult;
  }

  @override
  Future<void> openSettings() async {
    openSettingsCalls++;
  }

  @override
  Future<String> abi() async => 'arm64-v8a';

  @override
  Future<bool> installApk(String path) async {
    installApkCalls++;
    return installResult;
  }
}

/// Scripted update service: returns [result] from checks, records installs.
class FakeAppUpdateService implements AppUpdateService {
  UpdateInfo? result;
  bool installResult = true;
  int checkCalls = 0;
  int downloadCalls = 0;

  @override
  Future<UpdateInfo?> checkForUpdate() async {
    checkCalls++;
    return result;
  }

  @override
  Future<bool> downloadAndInstall(
    UpdateInfo info, {
    void Function(int receivedBytes, int totalBytes)? onProgress,
  }) async {
    downloadCalls++;
    onProgress?.call(10, 10);
    return installResult;
  }
}

/// Scripted backup file picker: [pathToReturn] for picks, records saves.
class FakeBackupFilePicker implements BackupFilePicker {
  String? contentToReturn;
  bool saveResult = false;
  Object? saveError;
  int saveCalls = 0;
  String? lastSavedName;
  List<int>? lastSavedBytes;

  @override
  Future<String?> pickJsonContent() async => contentToReturn;

  @override
  Future<bool> saveJsonFile(String fileName, Uint8List bytes) async {
    saveCalls++;
    lastSavedName = fileName;
    lastSavedBytes = bytes;
    final error = saveError;
    if (error != null) {
      throw error;
    }
    return saveResult;
  }
}

/// [LocalModelFilePicker] returning a scripted picked path (or `null`).
class FakeLocalModelFilePicker implements LocalModelFilePicker {
  FakeLocalModelFilePicker(this.path);

  String? path;
  int calls = 0;

  @override
  Future<String?> pickModelFile() async {
    calls++;
    return path;
  }
}
