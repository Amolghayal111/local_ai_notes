import '../../../domain/assistant/assistant_action.dart';

/// On-device intent model boundary (Phase 4).
///
/// Given one user message, the model may propose at most one
/// schema-validated [AssistantAction] — restricted to id-free actions
/// (`create_note`, `search_notes`, `dial_phone`, `open_screen`) that the
/// existing confirmation flow can safely handle. Anything else,
/// unparsable output, timeouts, and load failures collapse to `null`,
/// meaning "no proposal; fall back to rules/FAQ". Implementations must
/// never log user text, prompts, or model output.
abstract interface class IntentModelService {
  /// Proposes an action for [input], or returns `null` for no proposal.
  Future<AssistantAction?> propose(String input);

  /// Releases the loaded model/engine, if any.
  Future<void> dispose();
}
