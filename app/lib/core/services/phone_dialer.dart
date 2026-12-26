import 'package:url_launcher/url_launcher.dart';

/// Opens the device's phone dialer. Injected so tests never touch a real
/// dialer and the assistant domain does not depend on a plugin.
abstract interface class PhoneDialer {
  /// Opens the dialer pre-filled with [phoneNumber].
  ///
  /// Returns `true` when the dialer was launched. Implementations should not
  /// place the call directly; the user still presses call in the dialer.
  Future<bool> dial(String phoneNumber);
}

/// Default [PhoneDialer] built on `url_launcher` (BSD-3-Clause).
class UrlLauncherPhoneDialer implements PhoneDialer {
  const UrlLauncherPhoneDialer();

  @override
  Future<bool> dial(String phoneNumber) async {
    final target = _telTarget(phoneNumber);
    if (target.isEmpty) {
      return false;
    }
    try {
      return await launchUrl(Uri(scheme: 'tel', path: target));
    } on Exception {
      // No dialer app, or the platform refused the intent.
      return false;
    }
  }

  /// Keeps a leading `+` and digits only, e.g. `+91 98765 43210` becomes
  /// `+919876543210`.
  static String _telTarget(String phoneNumber) {
    final trimmed = phoneNumber.trim();
    final digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      return '';
    }
    return trimmed.startsWith('+') ? '+$digits' : digits;
  }
}
