/// Port the assistant uses for an optional cloud note-summary path (Phase 5).
///
/// The assistant consumes this interface so it never depends on the cloud
/// gateway directly. Implementations must never log note text or results.
abstract interface class CloudNoteSummarizer {
  /// Summarizes [body] for a note titled [title], or returns `null` to fall
  /// back to the on-device/extractive summary.
  Future<String?> summarizeNote({required String title, required String body});
}
