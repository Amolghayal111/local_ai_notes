import 'package:file_picker/file_picker.dart';

import '../domain/local_model_file_picker.dart';

/// [LocalModelFilePicker] backed by the system file picker.
///
/// Only `.gguf` files are offered: the on-device runtime loads llama.cpp
/// GGUF chat models, so other formats (whisper `.bin`, `.safetensors`,
/// ONNX) are filtered out before they can be picked.
class PluginLocalModelFilePicker implements LocalModelFilePicker {
  @override
  Future<String?> pickModelFile() async {
    final picked = await FilePickerPlatform.instance.pickFile(
      dialogTitle: 'Pick a GGUF chat model file (.gguf)',
      type: FileType.custom,
      allowedExtensions: const ['gguf'],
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
