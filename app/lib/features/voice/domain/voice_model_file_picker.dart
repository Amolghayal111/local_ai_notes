/// Boundary for letting the user pick a speech-model file from storage.
///
/// Kept behind an interface so widget tests can script the picked file
/// without opening the platform picker.
abstract interface class VoiceModelFilePicker {
  /// Opens the system file picker for a single model file.
  ///
  /// Returns the local path of the picked file, or `null` when the user
  /// cancels. Paths are device-local only; implementations must not upload
  /// or log the picked path.
  Future<String?> pickModelFile();
}
