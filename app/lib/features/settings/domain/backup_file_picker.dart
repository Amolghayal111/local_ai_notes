import 'dart:typed_data';

/// Boundary for saving/loading the JSON backup file in Settings.
abstract interface class BackupFilePicker {
  /// Opens the system picker for one `.json` file and returns its text
  /// content, or `null` when the user cancels. Content is never logged.
  Future<String?> pickJsonContent();

  /// Opens a save dialog for [fileName] and writes [bytes] there.
  /// Returns true when the file was saved, false when cancelled.
  Future<bool> saveJsonFile(String fileName, Uint8List bytes);
}
