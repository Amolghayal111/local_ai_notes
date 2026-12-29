import 'package:file_picker/file_picker.dart';

import '../domain/voice_model_file_picker.dart';

/// [VoiceModelFilePicker] backed by the system file picker.
///
/// Only `.bin` files are offered: the whisper.cpp models used by this app
/// are GGML `.bin` files, so other formats (TinyASR `.tzf.gz`,
/// `.safetensors`, ONNX) are filtered out before they can be picked.
class PluginVoiceModelFilePicker implements VoiceModelFilePicker {
  @override
  Future<String?> pickModelFile() async {
    final picked = await FilePickerPlatform.instance.pickFile(
      dialogTitle: 'Pick a whisper.cpp model file (.bin)',
      type: FileType.custom,
      allowedExtensions: const ['bin'],
    );
    if (picked == null) {
      return null;
    }
    final path = picked.path;
    if (path == null || path.isEmpty) {
      // A cloud/web URI without a local file cannot be copied into app
      // storage by the import flow.
      throw const FormatException('Picked file has no local path');
    }
    return path;
  }
}
