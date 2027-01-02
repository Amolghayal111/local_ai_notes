import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/cloud_gateway.dart';

/// Persists the signed-in cloud session (tokens + account snapshot) in
/// secure storage. Tokens are credentials, so they live in the OS keystore/
/// Keychain via `flutter_secure_storage`, never in the notes database.
abstract interface class CloudTokenStore {
  Future<CloudSession?> read();
  Future<void> write(CloudSession session);
  Future<void> clear();
}

/// [CloudTokenStore] backed by `flutter_secure_storage`.
class SecureCloudTokenStore implements CloudTokenStore {
  SecureCloudTokenStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _sessionKey = 'cloud_session_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<CloudSession?> read() async {
    try {
      final raw = await _storage.read(key: _sessionKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) return null;
      final session = CloudSession.fromJson(decoded);
      if (session.accessToken.isEmpty) return null;
      return session;
    } catch (_) {
      // Corrupt/absent stored session: treat as signed out.
      return null;
    }
  }

  @override
  Future<void> write(CloudSession session) async {
    await _storage.write(key: _sessionKey, value: jsonEncode(session.toJson()));
  }

  @override
  Future<void> clear() async {
    try {
      await _storage.delete(key: _sessionKey);
    } catch (_) {
      // Best-effort: clearing is not critical to correctness.
    }
  }
}
