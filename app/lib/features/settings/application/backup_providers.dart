import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/plugin_backup_file_picker.dart';
import '../domain/backup_file_picker.dart';

/// System file picker/dialog for JSON backup export/import in Settings.
final backupFilePickerProvider = Provider<BackupFilePicker>((ref) {
  return PluginBackupFilePicker();
});
