import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:whisper_cpp_flutter_plus/whisper_cpp_flutter_plus.dart';

import '../domain/voice_model.dart';

/// Progress of one model file download.
class VoiceDownloadProgress {
  const VoiceDownloadProgress({
    required this.receivedBytes,
    required this.totalBytes,
  });

  final int receivedBytes;
  final int totalBytes;

  double get fraction {
    if (totalBytes <= 0) {
      return 0;
    }
    return (receivedBytes / totalBytes).clamp(0.0, 1.0);
  }
}

/// Storage and download boundary for speech model files.
abstract interface class VoiceModelStore {
  /// Returns the ids of catalog [models] that are fully present on disk.
  Future<Set<String>> installedModelIds(List<VoiceModelSpec> models);

  /// Downloads [model] into app storage, verifying its SHA-256 checksum.
  ///
  /// When [url] is given it replaces the model's pinned URL (the user pasted
  /// a download URL); the expected size and SHA-256 still come from [model],
  /// so a URL pointing at a different file fails the checksum.
  Stream<VoiceDownloadProgress> download(VoiceModelSpec model, {Uri? url});

  /// Copies a user-picked model file at [sourcePath] into app storage.
  ///
  /// Throws [FormatException] when the file has the wrong size or SHA-256
  /// for [model] (for example a TinyASR `.tzf.gz` pack or a different
  /// whisper model); the rejected copy is removed.
  Future<void> importModel(VoiceModelSpec model, String sourcePath);

  /// Deletes [model] and any partial download from app storage.
  Future<void> delete(VoiceModelSpec model);

  /// Returns the verified local path for [model], or `null` if it is absent.
  ///
  /// Throws [FormatException] when the file exists but fails the SHA-256 check.
  Future<String?> verifiedModelPath(VoiceModelSpec model);

  /// Releases HTTP resources owned by the store.
  Future<void> dispose();
}

/// [VoiceModelStore] backed by the whisper.cpp plugin's resumable downloader
/// and application-support model directory.
class WhisperModelStore implements VoiceModelStore {
  factory WhisperModelStore({
    WhisperModelManager? manager,
    bool allowInsecureHttp = false,
  }) => WhisperModelStore._(manager, allowInsecureHttp);

  WhisperModelStore._(this._manager, this._allowInsecureHttp);

  WhisperModelManager? _manager;
  final bool _allowInsecureHttp;

  WhisperModelManager get _active => _manager ??= WhisperModelManager();

  @override
  Future<Set<String>> installedModelIds(List<VoiceModelSpec> models) async {
    final files = await _active.list();
    final byName = <String, File>{
      for (final file in files) p.basename(file.path): file,
    };
    final installed = <String>{};
    for (final model in models) {
      final file = byName[model.fileName];
      if (file == null) {
        continue;
      }
      try {
        if (await file.length() == model.sizeBytes) {
          installed.add(model.id);
        }
      } on FileSystemException {
        // Treat an unreadable entry as not installed; the user can re-download.
      }
    }
    return installed;
  }

  @override
  Stream<VoiceDownloadProgress> download(
    VoiceModelSpec model, {
    Uri? url,
  }) async* {
    final manager = _active;
    final stream = manager.download(
      url ?? Uri.parse(model.url),
      model.fileName,
      sha256Hex: model.sha256,
      allowInsecureHttp: _allowInsecureHttp,
    );
    await for (final progress in stream) {
      yield VoiceDownloadProgress(
        receivedBytes: progress.received,
        totalBytes: progress.total > 0 ? progress.total : model.sizeBytes,
      );
    }
  }

  /// Deletes the file picker's cache copy of a picked model, if any.
  ///
  /// Android/iOS pickers copy the chosen file into the app cache before
  /// returning its path; leaving that copy behind would keep a second
  /// ~74–181 MB barely-needed copy on disk after every import. Best
  /// effort only: anything outside the cache directory is never touched,
  /// and failures are ignored (the OS reclaims cache space eventually).
  /// Maps the Android `/data/data/<pkg>` alias to `/data/user/0/<pkg>`.
  ///
  /// The file picker reports cache copies under `/data/data/...` while
  /// path_provider reports the same directory under `/data/user/0/...`;
  /// canonicalize does not unify the two on device, so prefix checks must
  /// normalize the root first.
  static String _normalizeAndroidDataRoot(String path) {
    const alias = '/data/data/';
    if (path.startsWith(alias)) {
      return '/data/user/0/${path.substring(alias.length)}';
    }
    return path;
  }

  Future<void> _deletePickerCacheCopy(String sourcePath) async {
    try {
      final cacheDirectory = await getApplicationCacheDirectory();
      final cachePath = _normalizeAndroidDataRoot(
        p.canonicalize(cacheDirectory.path),
      );
      final source = _normalizeAndroidDataRoot(p.canonicalize(sourcePath));
      if (!p.isWithin(cachePath, source)) {
        return;
      }
      final file = File(source);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort cleanup; import results do not depend on it.
    }
  }

  @override
  Future<void> importModel(VoiceModelSpec model, String sourcePath) async {
    try {
      await _importModel(model, sourcePath);
    } finally {
      await _deletePickerCacheCopy(sourcePath);
    }
  }

  Future<void> _importModel(VoiceModelSpec model, String sourcePath) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw const FormatException('Picked model file not found');
    }
    if (await source.length() != model.sizeBytes) {
      throw FormatException(
        'Picked file size does not match ${model.displayName}',
      );
    }
    final directory = await _active.directory;
    final destination = File(p.join(directory.path, model.fileName));
    if (p.canonicalize(source.path) == p.canonicalize(destination.path)) {
      // Already in app storage under the right name: only verify it.
      final digest = await crypto.sha256.bind(source.openRead()).first;
      if (digest.toString() != model.sha256) {
        throw const FormatException('Picked file checksum mismatch');
      }
      return;
    }
    final staging = File('${destination.path}.import');
    try {
      await source.copy(staging.path);
      final digest = await crypto.sha256.bind(staging.openRead()).first;
      if (digest.toString() != model.sha256) {
        throw const FormatException('Picked file checksum mismatch');
      }
      if (await destination.exists()) {
        await destination.delete();
      }
      await staging.rename(destination.path);
    } catch (_) {
      if (await staging.exists()) {
        await staging.delete();
      }
      rethrow;
    }
  }

  @override
  Future<void> delete(VoiceModelSpec model) async {
    final manager = _active;
    final directory = await manager.directory;
    for (final name in [model.fileName, '${model.fileName}.part']) {
      final file = File(p.join(directory.path, name));
      if (await file.exists()) {
        await file.delete();
      }
    }
  }

  @override
  Future<String?> verifiedModelPath(VoiceModelSpec model) async {
    final manager = _active;
    final descriptor = WhisperModelDescriptor(
      id: model.id,
      fileName: model.fileName,
      url: model.url,
      sha256: model.sha256,
      approximateBytes: model.sizeBytes,
      languageScope: model.isMultilingual
          ? WhisperModelLanguageScope.multilingual
          : WhisperModelLanguageScope.english,
      purpose: WhisperModelPurpose.transcription,
    );
    final file = await manager.findCatalogModel(descriptor);
    return file?.path;
  }

  @override
  Future<void> dispose() async {
    _manager?.close();
    _manager = null;
  }
}
