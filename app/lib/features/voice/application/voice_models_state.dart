import '../domain/voice_model.dart';

/// Lifecycle of one downloadable speech model on this device.
enum VoiceModelStatus {
  checking,
  notDownloaded,
  downloading,
  importing,
  deleting,
  installed,
  failed,
}

/// User-actionable failure reason for a model operation.
enum VoiceModelError { network, checksum, storage, unknown, importMismatch }

/// UI state for one catalog model.
class VoiceModelEntry {
  const VoiceModelEntry({
    required this.status,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.error,
  });

  static const VoiceModelEntry checking = VoiceModelEntry(
    status: VoiceModelStatus.checking,
  );

  static const VoiceModelEntry notDownloaded = VoiceModelEntry(
    status: VoiceModelStatus.notDownloaded,
  );

  static const VoiceModelEntry installed = VoiceModelEntry(
    status: VoiceModelStatus.installed,
  );

  static const VoiceModelEntry deleting = VoiceModelEntry(
    status: VoiceModelStatus.deleting,
  );

  final VoiceModelStatus status;
  final int receivedBytes;
  final int totalBytes;

  /// Set when [status] is [VoiceModelStatus.failed].
  final VoiceModelError? error;

  bool get isInstalled => status == VoiceModelStatus.installed;

  bool get isDownloading => status == VoiceModelStatus.downloading;

  bool get isImporting => status == VoiceModelStatus.importing;

  bool get isBusy =>
      isDownloading || isImporting || status == VoiceModelStatus.deleting;

  /// Download completion ratio in the range 0..1.
  double get fraction {
    if (totalBytes <= 0) {
      return 0;
    }
    return (receivedBytes / totalBytes).clamp(0.0, 1.0);
  }

  /// Completed download percentage in the range 0..100.
  int get percent => (fraction * 100).round();

  VoiceModelEntry copyWith({
    VoiceModelStatus? status,
    int? receivedBytes,
    int? totalBytes,
    VoiceModelError? error,
    bool clearError = false,
  }) {
    return VoiceModelEntry(
      status: status ?? this.status,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      error: clearError ? null : error ?? this.error,
    );
  }
}

/// State for the on-device speech model download manager.
class VoiceModelsState {
  const VoiceModelsState({required this.entries, this.selectedModelId});

  factory VoiceModelsState.initial() {
    return VoiceModelsState(
      entries: Map.unmodifiable({
        for (final model in VoiceModelCatalog.models)
          model.id: VoiceModelEntry.checking,
      }),
    );
  }

  final Map<String, VoiceModelEntry> entries;

  /// Model used for dictation, or `null` when none is installed.
  final String? selectedModelId;

  VoiceModelEntry entryFor(String modelId) =>
      entries[modelId] ?? VoiceModelEntry.notDownloaded;

  VoiceModelSpec? get selectedModel {
    final id = selectedModelId;
    if (id == null) {
      return null;
    }
    return VoiceModelCatalog.byId(id);
  }

  /// Installed models in catalog order.
  List<VoiceModelSpec> get installedModels => List.unmodifiable(
    VoiceModelCatalog.models.where((model) => entryFor(model.id).isInstalled),
  );

  bool get isChecking => entries.values.every(
    (entry) => entry.status == VoiceModelStatus.checking,
  );

  VoiceModelsState copyWith({
    Map<String, VoiceModelEntry>? entries,
    Object? selectedModelId = _unset,
  }) {
    return VoiceModelsState(
      entries: entries ?? this.entries,
      selectedModelId: selectedModelId == _unset
          ? this.selectedModelId
          : selectedModelId as String?,
    );
  }

  static const Object _unset = Object();
}
