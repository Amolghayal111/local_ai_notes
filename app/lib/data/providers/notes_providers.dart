import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../domain/entities/note.dart';
import '../db/app_database.dart';
import '../repositories/drift_notes_repository.dart';

/// Process-wide local SQLite database. Opened lazily off the UI isolate and
/// closed when the [ProviderScope] is disposed.
final appDatabaseProvider = FutureProvider<AppDatabase>((ref) async {
  final database = await AppDatabase.open();
  ref.onDispose(() {
    unawaited(database.close());
  });
  return database;
});

/// Repository used by every notes feature. Depends only on the local database.
final notesRepositoryProvider = FutureProvider<DriftNotesRepository>((
  ref,
) async {
  final database = await ref.watch(appDatabaseProvider.future);
  return DriftNotesRepository(
    database: database,
    logger: ref.watch(appLoggerProvider),
  );
});

/// Current list filter: view, search text, and optional tag.
class NotesFilter {
  const NotesFilter({
    this.view = NotesView.active,
    this.query = '',
    this.tagId,
  });

  final NotesView view;
  final String query;
  final String? tagId;

  bool get isSearching => query.trim().isNotEmpty;

  NotesFilter copyWith({
    NotesView? view,
    String? query,
    Object? tagId = _unset,
  }) {
    return NotesFilter(
      view: view ?? this.view,
      query: query ?? this.query,
      tagId: tagId == _unset ? this.tagId : tagId as String?,
    );
  }

  static const Object _unset = Object();
}

class NotesFilterController extends Notifier<NotesFilter> {
  @override
  NotesFilter build() => const NotesFilter();

  void setView(NotesView view) {
    state = state.copyWith(view: view);
  }

  void setQuery(String query) {
    if (state.query == query) {
      return;
    }
    state = state.copyWith(query: query);
  }

  void setTag(String? tagId) {
    state = state.copyWith(tagId: tagId);
  }

  void clearSearch() {
    state = state.copyWith(query: '');
  }

  void clearAll() {
    state = const NotesFilter();
  }
}

final notesFilterProvider =
    NotifierProvider<NotesFilterController, NotesFilter>(
      NotesFilterController.new,
    );

/// Reactive list of notes + tags for the active filter.
final notesListProvider = StreamProvider<List<NoteWithTags>>((ref) async* {
  final repository = await ref.watch(notesRepositoryProvider.future);
  final filter = ref.watch(notesFilterProvider);
  yield* repository.watchNotes(
    view: filter.view,
    query: filter.query,
    tagId: filter.tagId,
  );
});

/// All tags, ordered by name (for filter chips and the editor).
final tagsProvider = StreamProvider<List<Tag>>((ref) async* {
  final repository = await ref.watch(notesRepositoryProvider.future);
  yield* repository.watchTags();
});

/// A single note by id, including trashed notes (editor / deep links).
final noteProvider = FutureProvider.family<Note?, String>((ref, id) async {
  final repository = await ref.watch(notesRepositoryProvider.future);
  return repository.getNote(id);
});
