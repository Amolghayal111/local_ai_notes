/// Named router locations used across the app.
abstract final class AppRoutes {
  static const String notes = '/notes';
  static const String newNote = '/note/new';
  static const String noteDetail = '/note/:noteId';
  static const String assistant = '/assistant';
  static const String settings = '/settings';

  /// Phase 3 push-to-talk dictation tab (gated by `FEATURE_VOICE`).
  static const String voice = '/voice';

  /// Phase 3 lazy speech model download manager.
  static const String models = '/settings/models';

  /// Phase 4 chat/LLM model manager (download, import, URL).
  static const String chatModels = '/settings/chat-models';

  /// Phase 5 cloud AI: sign-in, consent, credits/usage, cloud summaries.
  static const String cloud = '/settings/cloud';

  /// Path for an existing note in the editor.
  static String noteEditor(String noteId) => '/note/$noteId';
}
