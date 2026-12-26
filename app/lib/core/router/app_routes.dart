/// Named router locations used across the app.
abstract final class AppRoutes {
  static const String notes = '/notes';
  static const String newNote = '/note/new';
  static const String noteDetail = '/note/:noteId';
  static const String assistant = '/assistant';
  static const String settings = '/settings';

  /// Path for an existing note in the editor.
  static String noteEditor(String noteId) => '/note/$noteId';
}
