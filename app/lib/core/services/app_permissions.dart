import 'package:flutter/services.dart';

/// A device permission this app uses, shown in Settings →
/// Phone & permissions with its live granted/not-granted status.
/// Tapping a not-granted runtime permission requests it; tapping a
/// granted one (or the special install permission) opens system
/// settings where it can be revoked.
enum AppPermission {
  microphone('microphone', 'Microphone', 'Voice dictation'),
  notifications('notifications', 'Notifications', 'Model-result alerts'),
  installApps('installApps', 'Install updates', 'Automatic update installs'),
  vibrate('vibrate', 'Vibration', 'Tab ticks + completion buzz'),
  internet('internet', 'Internet', 'Model downloads + update checks');

  const AppPermission(this.wireName, this.label, this.description);

  final String wireName;
  final String label;
  final String description;

  static AppPermission? fromWireName(String name) {
    for (final permission in values) {
      if (permission.wireName == name) {
        return permission;
      }
    }
    return null;
  }
}

/// Permission status + system-settings bridge (native channel
/// `local_ai_notes/device`, see MainActivity/AppDelegate).
abstract interface class AppPermissionsService {
  Future<Map<AppPermission, bool>> statuses();
  Future<bool> request(AppPermission permission);
  Future<void> openSettings();
  Future<String> abi();
  Future<bool> installApk(String path);
}

class MethodChannelAppPermissionsService implements AppPermissionsService {
  static const MethodChannel _channel = MethodChannel('local_ai_notes/device');

  @override
  Future<Map<AppPermission, bool>> statuses() async {
    try {
      final raw = await _channel.invokeMapMethod<String, bool>(
        'getPermissionStatuses',
      );
      if (raw == null) {
        return const {};
      }
      final result = <AppPermission, bool>{};
      for (final entry in raw.entries) {
        final permission = AppPermission.fromWireName(entry.key);
        if (permission != null) {
          result[permission] = entry.value;
        }
      }
      return result;
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<bool> request(AppPermission permission) async {
    try {
      final granted = await _channel.invokeMethod<bool>('requestPermission', {
        'name': permission.wireName,
      });
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      await _channel.invokeMethod<void>('openAppSettings');
    } catch (_) {
      // Best-effort: nothing else we can do from here.
    }
  }

  @override
  Future<String> abi() async {
    try {
      final value = await _channel.invokeMethod<String>('getAbi');
      return value ?? 'arm64-v8a';
    } catch (_) {
      return 'arm64-v8a';
    }
  }

  @override
  Future<bool> installApk(String path) async {
    try {
      final opened = await _channel.invokeMethod<bool>('installApk', {
        'path': path,
      });
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }
}

/// No-op permissions for tests/previews.
class SilentAppPermissionsService implements AppPermissionsService {
  const SilentAppPermissionsService();

  @override
  Future<Map<AppPermission, bool>> statuses() async => const {};

  @override
  Future<bool> request(AppPermission permission) async => false;

  @override
  Future<void> openSettings() async {}

  @override
  Future<String> abi() async => 'arm64-v8a';

  @override
  Future<bool> installApk(String path) async => false;
}
