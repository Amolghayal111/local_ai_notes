import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../domain/local_model_catalog.dart';

/// Progress of one intent-model file download.
class LocalModelDownloadProgress {
  const LocalModelDownloadProgress({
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

/// Thrown when a user-supplied file/URL is not a usable GGUF model.
class InvalidModelFileException implements Exception {
  const InvalidModelFileException();

  @override
  String toString() => 'InvalidModelFileException';
}

/// Storage boundary for downloaded/imported intent-model GGUF files.
///
/// Methods take the target [LocalModelSpec] (default: the catalog
/// Qwen3-0.6B). Catalog specs are verified by exact size + SHA-256; the
/// custom spec (empty checksum) is verified by GGUF magic bytes only.
abstract interface class LocalModelStore {
  /// Whether [spec]'s file is present (exact size for catalog models,
  /// GGUF-magic for the custom model).
  Future<bool> isInstalled([LocalModelSpec? spec]);

  /// Path of the installed model after verification, or `null` when
  /// absent. Throws [FormatException] on catalog checksum mismatch and
  /// [InvalidModelFileException] when a custom file is not GGUF.
  Future<String?> verifiedPathOrNull([LocalModelSpec? spec]);

  /// Paths of every installed model (catalog order, then custom).
  Future<List<(LocalModelSpec, String)>> installedModels();

  /// Downloads [spec] (or [url] when given) with progress; catalog files
  /// are SHA-256-verified before becoming visible as installed.
  Stream<LocalModelDownloadProgress> download({LocalModelSpec? spec, Uri? url});

  /// Copies [sourcePath] into app storage as [spec], verifying it the
  /// same way as a download. The picker cache copy is removed afterwards.
  Future<void> importModel(LocalModelSpec spec, String sourcePath);

  /// Deletes [spec]'s file and any partial download.
  Future<void> delete([LocalModelSpec? spec]);

  /// Releases HTTP resources.
  Future<void> dispose();
}

/// [LocalModelStore] backed by HTTPS downloads/files in the
/// application-support `llm_models/` directory.
class HttpLocalModelStore implements LocalModelStore {
  HttpLocalModelStore({http.Client? client, this._directoryOverride})
    : _client = client ?? http.Client();

  final http.Client _client;
  final Directory? _directoryOverride;

  static const int _minCustomBytes = 1024 * 1024;

  Future<Directory> _directory() async {
    final override = _directoryOverride;
    if (override != null) {
      return override;
    }
    final support = await getApplicationSupportDirectory();
    final directory = Directory(p.join(support.path, 'llm_models'));
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<File> _fileFor(LocalModelSpec spec) async {
    final directory = await _directory();
    return File(p.join(directory.path, spec.fileName));
  }

  Future<bool> _hasGgufMagic(File file) async {
    final handle = await file.open();
    try {
      final header = await handle.read(4);
      return header.length == 4 &&
          header[0] == 0x47 && // G
          header[1] == 0x47 && // G
          header[2] == 0x55 && // U
          header[3] == 0x46; // F
    } finally {
      await handle.close();
    }
  }

  @override
  Future<bool> isInstalled([LocalModelSpec? spec]) async {
    final target = spec ?? LocalModelCatalog.intentModel;
    try {
      final file = await _fileFor(target);
      if (!await file.exists()) {
        return false;
      }
      if (target.isCustom) {
        return await file.length() > _minCustomBytes &&
            await _hasGgufMagic(file);
      }
      return await file.length() == target.sizeBytes;
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<String?> verifiedPathOrNull([LocalModelSpec? spec]) async {
    final target = spec ?? LocalModelCatalog.intentModel;
    if (!await isInstalled(target)) {
      return null;
    }
    final file = await _fileFor(target);
    if (target.isCustom) {
      if (!await _hasGgufMagic(file)) {
        throw const InvalidModelFileException();
      }
      return file.path;
    }
    final digest = await crypto.sha256.bind(file.openRead()).first;
    if (digest.toString() != target.sha256) {
      throw const FormatException('Intent model SHA-256 mismatch');
    }
    return file.path;
  }

  @override
  Future<List<(LocalModelSpec, String)>> installedModels() async {
    final found = <(LocalModelSpec, String)>[];
    for (final spec in [
      ...LocalModelCatalog.models,
      LocalModelCatalog.customModel,
    ]) {
      try {
        final path = await verifiedPathOrNull(spec);
        if (path != null) {
          found.add((spec, path));
        }
      } catch (_) {
        // A corrupt catalog file is skipped here; first load reports it.
      }
    }
    return found;
  }

  @override
  Stream<LocalModelDownloadProgress> download({
    LocalModelSpec? spec,
    Uri? url,
  }) async* {
    final target = spec ?? LocalModelCatalog.intentModel;
    final uri = url ?? Uri.parse(target.url);
    final directory = await _directory();
    final part = File(p.join(directory.path, '${target.fileName}.part'));
    final destination = File(p.join(directory.path, target.fileName));
    final request = http.Request('GET', uri);
    final response = await _client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw http.ClientException(
        'HTTP ${response.statusCode} while downloading the intent model',
        request.url,
      );
    }
    var received = 0;
    final contentLength = response.contentLength;
    final sink = part.openWrite();
    try {
      await for (final chunk in response.stream) {
        received += chunk.length;
        sink.add(chunk);
        yield LocalModelDownloadProgress(
          receivedBytes: received,
          totalBytes: contentLength != null && contentLength > 0
              ? contentLength
              : target.sizeBytes,
        );
      }
    } finally {
      await sink.close();
    }
    await _verifyDownloaded(target, part);
    if (await destination.exists()) {
      await destination.delete();
    }
    await part.rename(destination.path);
  }

  Future<void> _verifyDownloaded(LocalModelSpec target, File part) async {
    if (target.isCustom) {
      if (!await part.exists() ||
          await part.length() <= _minCustomBytes ||
          !await _hasGgufMagic(part)) {
        if (await part.exists()) {
          await part.delete();
        }
        throw const InvalidModelFileException();
      }
      return;
    }
    final digest = await crypto.sha256.bind(part.openRead()).first;
    if (digest.toString() != target.sha256 ||
        await part.length() != target.sizeBytes) {
      if (await part.exists()) {
        await part.delete();
      }
      throw const FormatException('Intent model SHA-256 mismatch');
    }
  }

  @override
  Future<void> importModel(LocalModelSpec spec, String sourcePath) async {
    final directory = await _directory();
    final part = File(p.join(directory.path, '${spec.fileName}.part'));
    final destination = File(p.join(directory.path, spec.fileName));
    try {
      await File(sourcePath).copy(part.path);
      await _verifyDownloaded(spec, part);
      if (await destination.exists()) {
        await destination.delete();
      }
      await part.rename(destination.path);
    } finally {
      await _deletePickerCacheCopy(sourcePath);
    }
  }

  /// `file_picker` copies picks into `<cache>/file_picker/<uuid>/`.
  /// Remove that duplicate (74 MB–2 GB) after import; never touch files
  /// outside the app cache. Android reports the cache as both
  /// `/data/data/<pkg>/cache/...` and `/data/user/0/<pkg>/cache/...`.
  Future<void> _deletePickerCacheCopy(String sourcePath) async {
    try {
      final cache = await getTemporaryDirectory();
      final candidates = <String>{
        cache.path,
        cache.path.replaceFirst('/data/user/0/', '/data/data/'),
        cache.path.replaceFirst('/data/data/', '/data/user/0/'),
      };
      final normalized = sourcePath.replaceAll('\\', '/');
      final underCache =
          candidates.any((dir) => normalized.startsWith('$dir/')) &&
          normalized.contains('/file_picker/');
      if (!underCache) {
        return;
      }
      final copy = File(sourcePath);
      if (await copy.exists()) {
        await copy.delete();
      }
    } catch (_) {
      // Best-effort cleanup; the import result stands either way.
    }
  }

  @override
  Future<void> delete([LocalModelSpec? spec]) async {
    final target = spec ?? LocalModelCatalog.intentModel;
    final directory = await _directory();
    for (final name in [target.fileName, '${target.fileName}.part']) {
      final file = File(p.join(directory.path, name));
      if (await file.exists()) {
        await file.delete();
      }
    }
  }

  @override
  Future<void> dispose() async {
    _client.close();
  }
}
