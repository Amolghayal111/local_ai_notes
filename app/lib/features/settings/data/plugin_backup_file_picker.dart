import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../domain/backup_file_picker.dart';

/// [BackupFilePicker] backed by the system file picker/dialogs.
class PluginBackupFilePicker implements BackupFilePicker {
  @override
  Future<String?> pickJsonContent() async {
    final picked = await FilePickerPlatform.instance.pickFile(
      dialogTitle: 'Pick a Local AI Notes backup (.json)',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (picked == null) {
      return null;
    }
    final path = picked.path;
    if (path == null || path.isEmpty) {
      throw const FormatException('Picked file has no local path');
    }
    return File(path).readAsString();
  }

  @override
  Future<bool> saveJsonFile(String fileName, Uint8List bytes) async {
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/json',
      dialogTitle: 'Save backup JSON',
    );
    return uri != null;
  }
}
