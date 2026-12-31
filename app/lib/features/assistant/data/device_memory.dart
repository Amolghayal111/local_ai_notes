import 'package:flutter/services.dart';

/// Total device RAM lookup used for the Phase 4 model gate.
abstract interface class DeviceMemoryProvider {
  /// Total physical memory in bytes, or `null` when unavailable.
  Future<int?> totalMemoryBytes();
}

/// [DeviceMemoryProvider] backed by the platform channel implemented in
/// `MainActivity.kt` (Android `ActivityManager.MemoryInfo`) and
/// `AppDelegate.swift` (iOS `ProcessInfo.physicalMemory`).
class MethodChannelDeviceMemoryProvider implements DeviceMemoryProvider {
  static const MethodChannel _channel = MethodChannel('local_ai_notes/device');

  @override
  Future<int?> totalMemoryBytes() async {
    try {
      return await _channel.invokeMethod<int>('getTotalMemoryBytes');
    } catch (_) {
      return null;
    }
  }
}
