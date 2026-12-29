import 'dart:async';
import 'dart:typed_data';

import 'package:local_ai_notes/features/voice/data/voice_model_store.dart';
import 'package:local_ai_notes/features/voice/domain/voice_model.dart';
import 'package:local_ai_notes/features/voice/domain/voice_model_file_picker.dart';
import 'package:local_ai_notes/features/voice/domain/voice_recorder.dart';
import 'package:local_ai_notes/features/voice/domain/voice_transcriber.dart';

/// Sample rate used by recorder and transcriber fakes (matches whisper.cpp).
const int testSampleRate = 16000;

/// In-memory [VoiceModelStore] that never touches the network or disk.
class FakeVoiceModelStore implements VoiceModelStore {
  FakeVoiceModelStore({
    Iterable<String> installed = const [],
    this.corruptModelId,
  }) : installedIds = {...installed};

  /// Model ids currently "on disk".
  final Set<String> installedIds;

  /// When set, [verifiedModelPath] throws [FormatException] for this id.
  String? corruptModelId;

  /// Optional one-shot errors thrown by the matching method.
  Object? downloadError;
  Object? deleteError;
  Object? verifyError;
  Object? importError;

  /// When true, [installedModelIds] throws [StateError].
  bool failInstalledScan = false;

  final List<String> installedRequests = [];
  final List<String> downloadRequests = [];
  final List<Uri?> downloadUrls = [];
  final List<String> importRequests = [];
  final List<String> deleteRequests = [];
  final List<String> verifiedRequests = [];
  final List<String> cancelledDownloads = [];
  final Map<String, List<StreamController<VoiceDownloadProgress>>> _downloads =
      {};
  bool disposed = false;

  StreamController<VoiceDownloadProgress> downloadController(String modelId) {
    return _downloads[modelId]!.last;
  }

  /// Emits a progress event for [modelId] at [fraction] (0..1) of file size.
  void emitDownloadProgress(String modelId, double fraction) {
    final spec = VoiceModelCatalog.byId(modelId)!;
    downloadController(modelId).add(
      VoiceDownloadProgress(
        receivedBytes: (spec.sizeBytes * fraction).round(),
        totalBytes: spec.sizeBytes,
      ),
    );
  }

  /// Marks [modelId] as installed and closes its active download stream.
  Future<void> completeDownload(String modelId) async {
    installedIds.add(modelId);
    final controller = downloadController(modelId);
    if (!controller.isClosed) {
      await controller.close();
    }
  }

  @override
  Future<Set<String>> installedModelIds(List<VoiceModelSpec> models) async {
    installedRequests.add('scan');
    if (failInstalledScan) {
      throw const FileSystemLikeException();
    }
    return models.map((model) => model.id).where(installedIds.contains).toSet();
  }

  @override
  Stream<VoiceDownloadProgress> download(VoiceModelSpec model, {Uri? url}) {
    downloadRequests.add(model.id);
    downloadUrls.add(url);
    late final StreamController<VoiceDownloadProgress> controller;
    controller = StreamController<VoiceDownloadProgress>(
      onListen: () {
        final error = downloadError;
        if (error != null) {
          downloadError = null;
          controller.addError(error, StackTrace.current);
          controller.close();
        }
      },
      onCancel: () {
        if (!controller.isClosed) {
          cancelledDownloads.add(model.id);
        }
      },
    );
    _downloads.putIfAbsent(model.id, () => []).add(controller);
    return controller.stream;
  }

  @override
  Future<void> importModel(VoiceModelSpec model, String sourcePath) async {
    importRequests.add(model.id);
    final error = importError;
    if (error != null) {
      importError = null;
      throw error;
    }
    installedIds.add(model.id);
  }

  @override
  Future<void> delete(VoiceModelSpec model) async {
    deleteRequests.add(model.id);
    final error = deleteError;
    if (error != null) {
      deleteError = null;
      throw error;
    }
    installedIds.remove(model.id);
  }

  @override
  Future<String?> verifiedModelPath(VoiceModelSpec model) async {
    verifiedRequests.add(model.id);
    final error = verifyError;
    if (error != null) {
      verifyError = null;
      throw error;
    }
    if (corruptModelId == model.id) {
      throw const FormatException('Model SHA-256 mismatch');
    }
    if (!installedIds.contains(model.id)) {
      return null;
    }
    return '/fake/whisper_models/${model.fileName}';
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

/// Stand-in exception type used for storage failures in fakes.
class FileSystemLikeException implements Exception {
  const FileSystemLikeException();
}

/// Scriptable [VoiceModelFilePicker] that returns a fixed path.
class FakeVoiceModelFilePicker implements VoiceModelFilePicker {
  FakeVoiceModelFilePicker({this.pickedPath = '/fake/ggml-tiny.en.bin'});

  /// Path returned by [pickModelFile]; `null` simulates cancelling.
  String? pickedPath;

  /// When set, [pickModelFile] throws this once.
  Object? pickError;

  int pickCalls = 0;

  @override
  Future<String?> pickModelFile() async {
    pickCalls++;
    final error = pickError;
    if (error != null) {
      pickError = null;
      throw error;
    }
    return pickedPath;
  }
}

/// Scriptable [VoiceRecorder] that emits PCM chunks on demand into memory.
class FakeVoiceRecorder implements VoiceRecorder {
  bool permissionGranted = true;
  Object? permissionError;
  Object? startError;
  bool failOnStop = false;

  int permissionRequests = 0;
  int startCalls = 0;
  int stopCalls = 0;

  StreamController<VoiceAudioChunk>? _controller;

  bool get isRecording => _controller != null;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    final error = permissionError;
    if (error != null) {
      throw error;
    }
    return permissionGranted;
  }

  @override
  Future<Stream<VoiceAudioChunk>> start() async {
    startCalls++;
    final error = startError;
    if (error != null) {
      throw error;
    }
    final controller = StreamController<VoiceAudioChunk>();
    _controller = controller;
    return controller.stream;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    if (failOnStop) {
      throw StateError('Recorder stop failed');
    }
    final controller = _controller;
    _controller = null;
    if (controller != null && !controller.isClosed) {
      await controller.close();
    }
  }

  /// Adds [samples] as one 16 kHz mono chunk.
  void emitSamples(Float32List samples) {
    final controller = _controller;
    if (controller == null || controller.isClosed) {
      return;
    }
    controller.add(
      VoiceAudioChunk(samples: samples, sampleRate: testSampleRate),
    );
  }

  /// Adds [seconds] worth of silence as one 16 kHz mono chunk.
  void emitSeconds(num seconds) {
    final count = (seconds * testSampleRate).round();
    emitSamples(Float32List(count));
  }

  /// Adds an error event to the active capture stream.
  void emitError(Object error) {
    final controller = _controller;
    if (controller != null && !controller.isClosed) {
      controller.addError(error, StackTrace.current);
    }
  }

  /// Ends the active capture stream without a stop call.
  void endStream() {
    final controller = _controller;
    _controller = null;
    if (controller != null && !controller.isClosed) {
      unawaited(controller.close());
    }
  }
}

/// Scriptable [VoiceTranscriber] that never loads native libraries.
class FakeVoiceTranscriber implements VoiceTranscriber {
  String transcript = 'Remember to call the clinic tomorrow';
  Object? loadError;
  Object? transcribeError;

  /// When set, [transcribe] stays pending until the completer finishes.
  Completer<String>? pendingTranscription;

  int loadCalls = 0;
  int transcribeCalls = 0;
  int cancelCalls = 0;
  int unloadCalls = 0;

  String? loadedPath;
  String? loadedLanguage;
  Float32List? lastSamples;
  final List<int> reportedProgress = [];

  @override
  Future<void> loadModel(String path, {required String language}) async {
    loadCalls++;
    final error = loadError;
    if (error != null) {
      loadError = null;
      throw error;
    }
    loadedPath = path;
    loadedLanguage = language;
  }

  @override
  Future<String> transcribe(
    Float32List samples, {
    void Function(int percent)? onProgress,
  }) async {
    transcribeCalls++;
    lastSamples = samples;
    onProgress?.call(35);
    reportedProgress.add(35);
    final pending = pendingTranscription;
    if (pending != null) {
      return pending.future;
    }
    onProgress?.call(100);
    reportedProgress.add(100);
    final error = transcribeError;
    if (error != null) {
      transcribeError = null;
      throw error;
    }
    return transcript;
  }

  @override
  Future<void> cancel() async {
    cancelCalls++;
  }

  @override
  Future<void> unload() async {
    unloadCalls++;
    loadedPath = null;
    loadedLanguage = null;
  }
}
