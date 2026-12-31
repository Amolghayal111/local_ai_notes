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
enum LocalModelError { network, checksum, storage, unknown }

/// UI state for the intent-model download card.
class LocalModelState {
  const LocalModelState({
    required this.status,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.totalMemoryBytes,
    this.error,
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

  bool get isDownloading => status == LocalModelStatus.downloading;
  bool get isInstalled => status == LocalModelStatus.installed;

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
  }) {
    return LocalModelState(
      status: status ?? this.status,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      totalMemoryBytes: clearMemory
          ? null
          : totalMemoryBytes ?? this.totalMemoryBytes,
      error: clearError ? null : error ?? this.error,
    );
  }
}
