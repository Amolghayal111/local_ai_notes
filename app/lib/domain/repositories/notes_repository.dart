import '../entities/backup.dart';
import '../entities/note.dart';

class NoteNotFoundException implements Exception {
  const NoteNotFoundException();

  @override
  String toString() => 'NoteNotFoundException';
}

/// Local-first notes data contract. UI never talks to Drift directly.
abstract interface class NotesRepository {
  Stream<List<NoteWithTags>> watchNotes({
    NotesView view = NotesView.active,
    String query = '',
    String? tagId,
  });

  Stream<List<Tag>> watchTags();

  Future<Note?> getNote(String id);

  Future<Note> createNote({
    String title = '',
    String body = '',
    List<String> tags = const [],
    NoteSource source = NoteSource.manual,
  });

  Future<Note> updateNote(
    String id, {
    String? title,
    String? body,
    bool? isPinned,
    bool? isArchived,
    List<String>? tags,
  });

  Future<void> softDeleteNote(String id);

  Future<void> restoreNote(String id);

  Future<void> permanentlyDeleteNote(String id);

  Future<void> emptyTrash();

  /// Permanently removes every note, tag, outbox event, and setting row.
  Future<void> deleteAllLocalData();

  Future<String> exportBackupJson();

  Future<ImportResult> importBackupJson(
    String json, {
    bool replaceExisting = false,
  });
}
