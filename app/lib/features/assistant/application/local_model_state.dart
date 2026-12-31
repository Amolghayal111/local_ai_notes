/// Lifecycle of the optional on-device intent model.
enum LocalModelStatus {
  checking,
  gateBlocked,
  notDownloaded,
  downloading,
  installed,
  failed,
}

/// User-actionable failure reason for a local-model operation.
enum LocalModelError { network, checksum, storage, unknown, invalidModel }

/// UI state for intent-model cards (Settings tile + Assistant sheet).
class LocalModelState {
  const LocalModelState({
    required this.status,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.totalMemoryBytes,
    this.error,
    this.activeModelId,
    this.installedIds = const {},
  });

  static const LocalModelState checking = LocalModelState(
    status: LocalModelStatus.checking,
  );

  final LocalModelStatus status;
  final int receivedBytes;
  final int totalBytes;

  /// Detected total device RAM, when known (shown in the gate message).
  final int? totalMemoryBytes;

  final LocalModelError? error;

  /// Id of the model currently being downloaded / last installed model.
  final String? activeModelId;

  /// Catalog/custom ids with a verified file on this device.
  final Set<String> installedIds;

  bool get isDownloading => status == LocalModelStatus.downloading;
  bool get isInstalled => status == LocalModelStatus.installed;
  bool isModelInstalled(String id) => installedIds.contains(id);

  double get fraction {
    if (totalBytes <= 0) {
      return 0;
    }
    return (receivedBytes / totalBytes).clamp(0.0, 1.0);
  }

  int get percent => (fraction * 100).round();

  LocalModelState copyWith({
    LocalModelStatus? status,
    int? receivedBytes,
    int? totalBytes,
    int? totalMemoryBytes,
    bool clearMemory = false,
    LocalModelError? error,
    bool clearError = false,
    String? activeModelId,
    bool clearActive = false,
    Set<String>? installedIds,
  }) {
    return LocalModelState(
      status: status ?? this.status,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      totalMemoryBytes: clearMemory
          ? null
          : totalMemoryBytes ?? this.totalMemoryBytes,
      error: clearError ? null : error ?? this.error,
      activeModelId: clearActive ? null : activeModelId ?? this.activeModelId,
      installedIds: installedIds ?? this.installedIds,
    );
  }
}
