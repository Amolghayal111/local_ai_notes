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

/// Storage boundary for the downloaded intent-model file.
abstract interface class LocalModelStore {
  /// Whether the model file is present with the exact catalog size.
  Future<bool> isInstalled();

  /// Path of the installed model after SHA-256 verification, or `null`
  /// when absent. Throws [FormatException] on checksum mismatch.
  Future<String?> verifiedPathOrNull();

  /// Downloads the catalog model with progress; verifies SHA-256 before
  /// the file becomes visible as installed.
  Stream<LocalModelDownloadProgress> download();

  /// Deletes the model file and any partial download.
  Future<void> delete();

  /// Releases HTTP resources.
  Future<void> dispose();
}

/// [LocalModelStore] backed by an HTTPS download into the
/// application-support `llm_models/` directory.
class HttpLocalModelStore implements LocalModelStore {
  HttpLocalModelStore({
    http.Client? client,
    this._spec = LocalModelCatalog.intentModel,
    this._directoryOverride,
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final LocalModelSpec _spec;
  final Directory? _directoryOverride;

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

  Future<File> _modelFile() async {
    final directory = await _directory();
    return File(p.join(directory.path, _spec.fileName));
  }

  @override
  Future<bool> isInstalled() async {
    try {
      final file = await _modelFile();
      return await file.exists() && await file.length() == _spec.sizeBytes;
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<String?> verifiedPathOrNull() async {
    if (!await isInstalled()) {
      return null;
    }
    final file = await _modelFile();
    final digest = await crypto.sha256.bind(file.openRead()).first;
    if (digest.toString() != _spec.sha256) {
      throw const FormatException('Intent model SHA-256 mismatch');
    }
    return file.path;
  }

  @override
  Stream<LocalModelDownloadProgress> download() async* {
    final directory = await _directory();
    final part = File(p.join(directory.path, '${_spec.fileName}.part'));
    final destination = File(p.join(directory.path, _spec.fileName));
    final request = http.Request('GET', Uri.parse(_spec.url));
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
              : _spec.sizeBytes,
        );
      }
    } finally {
      await sink.close();
    }
    final digest = await crypto.sha256.bind(part.openRead()).first;
    if (digest.toString() != _spec.sha256 ||
        await part.length() != _spec.sizeBytes) {
      if (await part.exists()) {
        await part.delete();
      }
      throw const FormatException('Intent model SHA-256 mismatch');
    }
    if (await destination.exists()) {
      await destination.delete();
    }
    await part.rename(destination.path);
  }

  @override
  Future<void> delete() async {
    final directory = await _directory();
    for (final name in [_spec.fileName, '${_spec.fileName}.part']) {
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
