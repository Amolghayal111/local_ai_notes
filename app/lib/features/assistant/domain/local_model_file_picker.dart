/// Boundary for picking a GGUF model file from device storage.
abstract interface class LocalModelFilePicker {
  /// Opens the system file picker for a single `.gguf` model file.
  ///
  /// Returns the local path of the picked file, or `null` when the user
  /// cancels. Paths are device-local only; implementations must not
  /// upload or log the picked path.
  Future<String?> pickModelFile();
}
