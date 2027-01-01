import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_permissions.dart';

/// A newer GitHub release found by [AppUpdateService.checkForUpdate].
class UpdateInfo {
  const UpdateInfo({
    required this.tag,
    required this.version,
    required this.name,
    required this.body,
    required this.downloadUrl,
    required this.assetName,
    required this.pageUrl,
  });

  final String tag;
  final String version;
  final String name;
  final String body;
  final String downloadUrl;
  final String assetName;
  final String pageUrl;
}

/// Checks GitHub Releases for a newer build and (optionally) downloads
/// and opens the installer for the matching-ABI release APK.
abstract interface class AppUpdateService {
  Future<UpdateInfo?> checkForUpdate();

  /// Downloads the update APK and opens the system installer for it.
  /// Returns false when Android needs the one-time "install unknown
  /// apps" grant first (system settings are opened for the user).
  Future<bool> downloadAndInstall(
    UpdateInfo info, {
    void Function(int receivedBytes, int totalBytes)? onProgress,
  });
}

class HttpAppUpdateService implements AppUpdateService {
  HttpAppUpdateService({
    http.Client? client,
    required this.currentVersion,
    required this.permissions,
    this.downloadDirectoryOverride,
    this.repository = 'Amolghayal111/local_ai_notes',
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String currentVersion;
  final AppPermissionsService permissions;
  final Directory? downloadDirectoryOverride;
  final String repository;

  static List<int> _parseVersion(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^v'), '');
    return cleaned
        .split('-')
        .first
        .split('.')
        .map((part) => int.tryParse(part) ?? 0)
        .toList();
  }

  static bool isNewer(String candidate, String current) {
    final a = _parseVersion(candidate);
    final b = _parseVersion(current);
    final length = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < length; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) {
        return x > y;
      }
    }
    return false;
  }

  @override
  Future<UpdateInfo?> checkForUpdate() async {
    try {
      final uri = Uri.parse(
        'https://api.github.com/repos/$repository/releases/latest',
      );
      final response = await _client.get(
        uri,
        headers: {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'LocalAI-Notes-Updater',
        },
      );
      if (response.statusCode != 200) {
        return null;
      }
      final decoded = response.body;
      final info = await _parseLatestRelease(decoded);
      if (info == null) {
        return null;
      }
      return isNewer(info.version, currentVersion) ? info : null;
    } catch (_) {
      return null;
    }
  }

  Future<UpdateInfo?> _parseLatestRelease(String body) async {
    final data = _decodeJson(body);
    if (data == null) {
      return null;
    }
    final tag = data['tag_name'] as String? ?? '';
    if (tag.isEmpty) {
      return null;
    }
    final version = tag.replaceFirst(RegExp(r'^v'), '');
    final assets = (data['assets'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final abi = await permissions.abi();
    Map<String, dynamic>? chosen;
    for (final asset in assets) {
      final name = asset['name'] as String? ?? '';
      if (name.contains(abi) && name.endsWith('.apk')) {
        chosen = asset;
        break;
      }
    }
    chosen ??= assets.where((a) {
      final name = a['name'] as String? ?? '';
      return name.endsWith('-release.apk') && !name.contains('debug');
    }).firstOrNull;
    chosen ??= assets.where((a) {
      final name = a['name'] as String? ?? '';
      return name.endsWith('.apk') && !name.contains('debug');
    }).firstOrNull;
    if (chosen == null) {
      return null;
    }
    return UpdateInfo(
      tag: tag,
      version: version,
      name: data['name'] as String? ?? tag,
      body: data['body'] as String? ?? '',
      downloadUrl: chosen['browser_download_url'] as String? ?? '',
      assetName: chosen['name'] as String? ?? '',
      pageUrl: data['html_url'] as String? ?? '',
    );
  }

  @override
  Future<bool> downloadAndInstall(
    UpdateInfo info, {
    void Function(int receivedBytes, int totalBytes)? onProgress,
  }) async {
    final directory = await _downloadDirectory();
    await directory.create(recursive: true);
    final file = File(p.join(directory.path, 'update.apk'));
    if (await file.exists()) {
      await file.delete();
    }
    final request = http.Request('GET', Uri.parse(info.downloadUrl));
    final response = await _client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Update download failed (${response.statusCode})');
    }
    final total = response.contentLength;
    var received = 0;
    final sink = file.openWrite();
    try {
      await for (final chunk in response.stream) {
        received += chunk.length;
        sink.add(chunk);
        onProgress?.call(received, total ?? received);
      }
    } finally {
      await sink.close();
    }
    return permissions.installApk(file.path);
  }

  Future<Directory> _downloadDirectory() async {
    final override = downloadDirectoryOverride;
    if (override != null) {
      return override;
    }
    final base =
        await getExternalStorageDirectory() ??
        await getApplicationDocumentsDirectory();
    return Directory(p.join(base.path, 'updates'));
  }
}

Map<String, dynamic>? _decodeJson(String body) {
  try {
    final decoded = jsonDecode(body);
    return decoded is Map<String, dynamic> ? decoded : null;
  } catch (_) {
    return null;
  }
}
