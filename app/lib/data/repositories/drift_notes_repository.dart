import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/logging/app_logger.dart';
import '../../domain/entities/backup.dart';
import '../../domain/entities/note.dart';
import '../../domain/search/text_embedding.dart';
import '../../domain/repositories/notes_repository.dart';
import '../db/app_database.dart';
import '../search/fts_query.dart';

/// Drift-backed implementation of [NotesRepository].
///
/// Every mutation runs in one transaction that updates the note row(s), its
/// tags, and the local outbox event. UI code only depends on the repository
/// contract and never sees Drift rows.
class DriftNotesRepository implements NotesRepository {
  DriftNotesRepository({
    required AppDatabase database,
    AppLogger? logger,
    Uuid uuid = const Uuid(),
    DateTime Function()? clock,
  }) : _db = database,
       // ignore: prefer_initializing_formals
       _logger = logger,
       // ignore: prefer_initializing_formals
       _uuid = uuid,
       _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final AppLogger? _logger;
  final Uuid _uuid;
  final DateTime Function() _clock;

  static const int maxTagLength = 40;

  /// Minimum TF-IDF cosine kept as a weak signal alongside coverage.
  static const double semanticThreshold = 0.15;

  /// Minimum fraction of query tokens that must fuzzy-match a document:
  /// a majority. This keeps split-term queries ("annual eggs" across two
  /// notes) from matching anything while typo/joined queries still hit.
  static const double semanticCoverageThreshold = 0.5;

  /// Ranks [rows] by fuzzy token coverage, then semantic similarity
  /// (title + body), keeping the view's order for ties.
  static List<NoteRow> _semanticFilter(List<NoteRow> rows, String query) {
    if (rows.isEmpty) {
      return const [];
    }
    final index = SemanticTextIndex.build(
      rows.map((row) => '${row.title} ${row.body}').toList(growable: false),
    );
    final scores = index.similarities(query);
    final coverages = index.fuzzyCoverages(query);
    final ranked = <({int order, double coverage, double score})>[];
    for (var i = 0; i < rows.length; i++) {
      if (coverages[i] > semanticCoverageThreshold) {
        ranked.add((order: i, coverage: coverages[i], score: scores[i]));
      }
    }
    ranked.sort((a, b) {
      final byCoverage = b.coverage.compareTo(a.coverage);
      if (byCoverage != 0) {
        return byCoverage;
      }
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.order.compareTo(b.order);
    });
    return ranked.map((entry) => rows[entry.order]).toList(growable: false);
  }

  int _nowMs() => _clock().toUtc().millisecondsSinceEpoch;

  // ---------------------------------------------------------------------------
  // Reads / streams
  // ---------------------------------------------------------------------------

  @override
  Stream<List<NoteWithTags>> watchNotes({
    NotesView view = NotesView.active,
    String query = '',
    String? tagId,
  }) async* {
    yield await _queryNotes(view: view, query: query, tagId: tagId);
    final updates = _db.tableUpdates(
      TableUpdateQuery.onAllTables([_db.notes, _db.tags, _db.noteTags]),
    );
    await for (final _ in updates) {
      yield await _queryNotes(view: view, query: query, tagId: tagId);
    }
  }

  @override
  Stream<List<Tag>> watchTags() {
    return _queryTags().asStream().asyncExpand((initial) async* {
      yield initial;
      final updates = _db.tableUpdates(
        TableUpdateQuery.onAllTables([_db.tags, _db.noteTags]),
      );
      await for (final _ in updates) {
        yield await _queryTags();
      }
    });
  }

  Future<List<Tag>> _queryTags() async {
    final rows = await (_db.select(
      _db.tags,
    )..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
    return rows.map(_toTag).toList(growable: false);
  }

  Future<List<NoteWithTags>> _queryNotes({
    required NotesView view,
    required String query,
    String? tagId,
  }) async {
    final ftsQuery = buildFtsQuery(query);
    final trimmedQuery = query.trim();

    var rows = await _queryRowsForView(view);
    if (tagId != null) {
      final tagged = await (_db.select(
        _db.noteTags,
      )..where((t) => t.tagId.equals(tagId))).get();
      final taggedIds = tagged.map((row) => row.noteId).toSet();
      rows = rows.where((row) => taggedIds.contains(row.id)).toList();
    }
    if (trimmedQuery.isNotEmpty) {
      var filtered = const <NoteRow>[];
      if (ftsQuery.isNotEmpty) {
        final matchRows = await _db
            .customSelect(
              'SELECT n.id AS id FROM notes_fts f '
              'JOIN notes n ON n.rowid = f.rowid '
              'WHERE notes_fts MATCH ?',
              variables: [Variable<String>(ftsQuery)],
              readsFrom: {_db.notes},
            )
            .get();
        final allowedIds = matchRows
            .map((row) => row.read<String>('id'))
            .toSet();
        filtered = rows.where((row) => allowedIds.contains(row.id)).toList();
      }
      // Semantic fallback (Phase 4): when exact FTS indexing finds nothing
      // (typos, joined words, script variants), rank the same filtered rows
      // by local TF-IDF cosine similarity instead of returning empty.
      rows = filtered.isEmpty ? _semanticFilter(rows, trimmedQuery) : filtered;
    }
    if (rows.isEmpty) {
      return const [];
    }
    final tagsByNote = await _tagsForNotes(rows.map((row) => row.id).toList());
    return rows
        .map(
          (row) => NoteWithTags(
            note: _toNote(row),
            tags: tagsByNote[row.id] ?? const [],
          ),
        )
        .toList(growable: false);
  }

  Future<List<NoteRow>> _queryRowsForView(NotesView view) {
    final select = _db.select(_db.notes);
    switch (view) {
      case NotesView.active:
        select.where((t) => t.deletedAt.isNull() & t.isArchived.equals(false));
      case NotesView.pinned:
        select.where(
          (t) =>
              t.deletedAt.isNull() &
              t.isArchived.equals(false) &
              t.isPinned.equals(true),
        );
      case NotesView.archived:
        select.where((t) => t.deletedAt.isNull() & t.isArchived.equals(true));
      case NotesView.trash:
        select.where((t) => t.deletedAt.isNotNull());
    }
    select.orderBy([
      (t) => OrderingTerm.desc(t.isPinned),
      (t) => OrderingTerm.desc(t.updatedAt),
      (t) => OrderingTerm.desc(t.createdAt),
    ]);
    return select.get();
  }

  Future<Map<String, List<Tag>>> _tagsForNotes(List<String> noteIds) async {
    final query = _db.select(_db.noteTags).join([
      innerJoin(_db.tags, _db.tags.id.equalsExp(_db.noteTags.tagId)),
    ]);
    query.where(_db.noteTags.noteId.isIn(noteIds));
    final rows = await query.get();
    final result = <String, List<Tag>>{};
    for (final row in rows) {
      final link = row.readTable(_db.noteTags);
      final tag = _toTag(row.readTable(_db.tags));
      (result[link.noteId] ??= []).add(tag);
    }
    for (final tags in result.values) {
      tags.sort((a, b) => a.name.compareTo(b.name));
    }
    return result;
  }

  @override
  Future<Note?> getNote(String id) async {
    final row = await (_db.select(
      _db.notes,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : _toNote(row);
  }

  /// Tags attached to a note, including trashed notes (used by the editor).
  Future<List<Tag>> getTagsForNote(String noteId) async {
    final map = await _tagsForNotes([noteId]);
    return map[noteId] ?? const [];
  }

  // ---------------------------------------------------------------------------
  // Mutations
  // ---------------------------------------------------------------------------

  @override
  Future<Note> createNote({
    String title = '',
    String body = '',
    List<String> tags = const [],
    NoteSource source = NoteSource.manual,
  }) async {
    final now = _nowMs();
    final note = Note(
      id: _uuid.v4(),
      title: title,
      body: body,
      createdAt: _fromMs(now),
      updatedAt: _fromMs(now),
      deletedAt: null,
      isPinned: false,
      isArchived: false,
      source: source,
      version: 1,
    );
    await _db.transaction(() async {
      await _db
          .into(_db.notes)
          .insert(
            NotesCompanion.insert(
              id: note.id,
              title: note.title,
              body: note.body,
              createdAt: now,
              updatedAt: now,
              isPinned: Value(note.isPinned),
              isArchived: Value(note.isArchived),
              source: Value(note.source.name),
              version: Value(note.version),
            ),
          );
      await _setTags(note.id, tags);
      await _writeOutbox('create', note, baseVersion: 0);
    });
    _logger?.info('note.created', {'count': 1});
    return note;
  }

  @override
  Future<Note> updateNote(
    String id, {
    String? title,
    String? body,
    bool? isPinned,
    bool? isArchived,
    List<String>? tags,
  }) async {
    late Note updated;
    await _db.transaction(() async {
      final existing = await _requireRow(id);
      final now = _nowMs();
      updated = _toNote(existing).copyWith(
        title: title,
        body: body,
        isPinned: isPinned,
        isArchived: isArchived,
        updatedAt: _fromMs(now),
        version: existing.version + 1,
      );
      await (_db.update(_db.notes)..where((t) => t.id.equals(id))).write(
        NotesCompanion(
          title: Value(updated.title),
          body: Value(updated.body),
          isPinned: Value(updated.isPinned),
          isArchived: Value(updated.isArchived),
          updatedAt: Value(now),
          version: Value(updated.version),
        ),
      );
      if (tags != null) {
        await _setTags(id, tags);
      }
      await _writeOutbox('update', updated, baseVersion: existing.version);
    });
    _logger?.info('note.updated', {'count': 1});
    return updated;
  }

  @override
  Future<void> softDeleteNote(String id) async {
    await _db.transaction(() async {
      final existing = await _requireRow(id);
      if (existing.deletedAt != null) {
        return;
      }
      final now = _nowMs();
      await (_db.update(_db.notes)..where((t) => t.id.equals(id))).write(
        NotesCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          version: Value(existing.version + 1),
        ),
      );
      await _writeOutbox(
        'delete',
        _toNote(existing).copyWith(
          deletedAt: _fromMs(now),
          updatedAt: _fromMs(now),
          version: existing.version + 1,
        ),
        baseVersion: existing.version,
      );
    });
    _logger?.info('note.trashed', {'count': 1});
  }

  @override
  Future<void> restoreNote(String id) async {
    await _db.transaction(() async {
      final existing = await _requireRow(id);
      if (existing.deletedAt == null) {
        return;
      }
      final now = _nowMs();
      await (_db.update(_db.notes)..where((t) => t.id.equals(id))).write(
        NotesCompanion(
          deletedAt: const Value(null),
          updatedAt: Value(now),
          version: Value(existing.version + 1),
        ),
      );
      await _writeOutbox(
        'restore',
        _toNote(existing).copyWith(
          deletedAt: null,
          updatedAt: _fromMs(now),
          version: existing.version + 1,
        ),
        baseVersion: existing.version,
      );
    });
    _logger?.info('note.restored', {'count': 1});
  }

  @override
  Future<void> permanentlyDeleteNote(String id) async {
    await _db.transaction(() async {
      await _purge(id);
    });
    _logger?.info('note.purged', {'count': 1});
  }

  @override
  Future<void> emptyTrash() async {
    var purged = 0;
    await _db.transaction(() async {
      final trashed = await (_db.select(
        _db.notes,
      )..where((t) => t.deletedAt.isNotNull())).get();
      for (final row in trashed) {
        await _purge(row.id, existing: row);
        purged++;
      }
    });
    _logger?.info('trash.emptied', {'count': purged});
  }

  Future<void> _purge(String id, {NoteRow? existing}) async {
    final row = existing ?? await _getRow(id);
    if (row == null) {
      return;
    }
    await (_db.delete(_db.notes)..where((t) => t.id.equals(id))).go();
    await _db
        .into(_db.outboxEvents)
        .insert(
          OutboxEventsCompanion(
            id: Value(_uuid.v4()),
            entityType: const Value('note'),
            entityId: Value(id),
            operation: const Value('purge'),
            payloadJson: Value(jsonEncode({'id': id})),
            baseVersion: Value(row.version),
            createdAt: Value(_nowMs()),
          ),
        );
  }

  // ---------------------------------------------------------------------------
  // Tags
  // ---------------------------------------------------------------------------

  Future<void> _setTags(String noteId, List<String> rawTags) async {
    final names = normalizeTagNames(rawTags);
    final existingLinks = await (_db.select(
      _db.noteTags,
    )..where((t) => t.noteId.equals(noteId))).get();
    final desiredTagIds = <String>[];
    final now = _nowMs();
    for (final name in names) {
      var tagRow = await (_db.select(
        _db.tags,
      )..where((t) => t.name.equals(name))).getSingleOrNull();
      if (tagRow == null) {
        final id = _uuid.v4();
        await _db
            .into(_db.tags)
            .insert(TagsCompanion.insert(id: id, name: name, createdAt: now));
        desiredTagIds.add(id);
      } else {
        desiredTagIds.add(tagRow.id);
      }
    }
    final existingTagIds = existingLinks.map((link) => link.tagId).toSet();
    final stale = existingTagIds.difference(desiredTagIds.toSet());
    if (stale.isNotEmpty) {
      await (_db.delete(
        _db.noteTags,
      )..where((t) => t.noteId.equals(noteId) & t.tagId.isIn(stale))).go();
    }
    for (final tagId in desiredTagIds) {
      if (!existingTagIds.contains(tagId)) {
        await _db
            .into(_db.noteTags)
            .insert(
              NoteTagsCompanion(noteId: Value(noteId), tagId: Value(tagId)),
            );
      }
    }
  }

  /// Trims, lower-cases, strips a leading `#`, collapses whitespace, drops
  /// empties, limits length, and de-duplicates while keeping order.
  static List<String> normalizeTagNames(Iterable<String> rawTags) {
    final result = <String>[];
    final seen = <String>{};
    for (final raw in rawTags) {
      var name = raw.trim().toLowerCase();
      if (name.startsWith('#')) {
        name = name.substring(1).trim();
      }
      name = name.replaceAll(RegExp(r'\s+'), ' ');
      if (name.isEmpty) {
        continue;
      }
      if (name.length > maxTagLength) {
        name = name.substring(0, maxTagLength).trim();
      }
      if (seen.add(name)) {
        result.add(name);
      }
    }
    return result;
  }

  @override
  Future<void> deleteAllLocalData() async {
    await _db.transaction(() async {
      await _db.delete(_db.notes).go();
      await _db.delete(_db.tags).go();
      await _db.delete(_db.outboxEvents).go();
      await _db.delete(_db.settingsEntries).go();
      await _db.delete(_db.usageLedgerEntries).go();
    });
    _logger?.info('local_data.cleared', {'count': 1});
  }

  // ---------------------------------------------------------------------------
  // Backup
  // ---------------------------------------------------------------------------

  @override
  Future<String> exportBackupJson() async {
    final noteRows = await (_db.select(
      _db.notes,
    )..orderBy([(t) => OrderingTerm.asc(t.createdAt)])).get();
    final tagsByNote = await _tagsForNotes(
      noteRows.map((row) => row.id).toList(),
    );
    final tags = await _queryTags();
    final payload = BackupPayload(
      exportedAt: _clock().toUtc(),
      tags: [for (final tag in tags) tag.name],
      notes: [
        for (final row in noteRows)
          BackupNote(
            id: row.id,
            title: row.title,
            body: row.body,
            createdAt: _fromMs(row.createdAt),
            updatedAt: _fromMs(row.updatedAt),
            deletedAt: row.deletedAt == null ? null : _fromMs(row.deletedAt!),
            isPinned: row.isPinned,
            isArchived: row.isArchived,
            source: NoteSource.parse(row.source),
            version: row.version,
            tags: [
              for (final tag in tagsByNote[row.id] ?? const <Tag>[]) tag.name,
            ],
          ),
      ],
    );
    final json = const JsonEncoder.withIndent('  ').convert(payload.toJson());
    _logger?.info('backup.exported', {'count': noteRows.length});
    return json;
  }

  @override
  Future<ImportResult> importBackupJson(
    String json, {
    bool replaceExisting = false,
  }) async {
    final BackupPayload payload;
    try {
      payload = BackupPayload.fromJson(jsonDecode(json));
    } on FormatException {
      throw const BackupFormatException('Backup is not valid JSON.');
    }
    var imported = 0;
    var updated = 0;
    var skipped = 0;
    await _db.transaction(() async {
      for (final note in payload.notes) {
        final existing = await _getRow(note.id);
        if (existing != null && !replaceExisting) {
          skipped++;
          continue;
        }
        final now = _nowMs();
        if (existing == null) {
          final version = note.version < 1 ? 1 : note.version;
          await _db
              .into(_db.notes)
              .insert(
                NotesCompanion.insert(
                  id: note.id,
                  title: note.title,
                  body: note.body,
                  createdAt: note.createdAt.millisecondsSinceEpoch,
                  updatedAt: note.updatedAt.millisecondsSinceEpoch,
                  deletedAt: Value(note.deletedAt?.millisecondsSinceEpoch),
                  isPinned: Value(note.isPinned),
                  isArchived: Value(note.isArchived),
                  source: Value(note.source.name),
                  version: Value(version),
                ),
              );
          await _setTags(note.id, note.tags);
          await _writeOutbox(
            'import.create',
            _toNote(await _requireRow(note.id)),
            baseVersion: 0,
            payloadOverride: {'id': note.id},
          );
          imported++;
        } else {
          final version = existing.version + 1;
          await (_db.update(
            _db.notes,
          )..where((t) => t.id.equals(note.id))).write(
            NotesCompanion(
              title: Value(note.title),
              body: Value(note.body),
              createdAt: Value(note.createdAt.millisecondsSinceEpoch),
              updatedAt: Value(now),
              deletedAt: Value(note.deletedAt?.millisecondsSinceEpoch),
              isPinned: Value(note.isPinned),
              isArchived: Value(note.isArchived),
              source: Value(note.source.name),
              version: Value(version),
            ),
          );
          await _setTags(note.id, note.tags);
          await _writeOutbox(
            'import.update',
            _toNote(await _requireRow(note.id)),
            baseVersion: existing.version,
            payloadOverride: {'id': note.id},
          );
          updated++;
        }
      }
    });
    _logger?.info('backup.imported', {
      'count': imported + updated,
      'status': 'ok',
    });
    return ImportResult(imported: imported, updated: updated, skipped: skipped);
  }

  // ---------------------------------------------------------------------------
  // Outbox / helpers
  // ---------------------------------------------------------------------------

  Future<void> _writeOutbox(
    String operation,
    Note note, {
    required int baseVersion,
    Map<String, Object?>? payloadOverride,
  }) async {
    final payload =
        payloadOverride ??
        {
          'id': note.id,
          'title': note.title,
          'body': note.body,
          'createdAt': note.createdAt.toUtc().toIso8601String(),
          'updatedAt': note.updatedAt.toUtc().toIso8601String(),
          'deletedAt': note.deletedAt?.toUtc().toIso8601String(),
          'isPinned': note.isPinned,
          'isArchived': note.isArchived,
          'source': note.source.name,
          'version': note.version,
        };
    await _db
        .into(_db.outboxEvents)
        .insert(
          OutboxEventsCompanion(
            id: Value(_uuid.v4()),
            entityType: const Value('note'),
            entityId: Value(note.id),
            operation: Value(operation),
            payloadJson: Value(jsonEncode(payload)),
            baseVersion: Value(baseVersion),
            createdAt: Value(_nowMs()),
          ),
        );
  }

  Future<NoteRow?> _getRow(String id) {
    return (_db.select(
      _db.notes,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Future<NoteRow> _requireRow(String id) async {
    final row = await _getRow(id);
    if (row == null) {
      throw const NoteNotFoundException();
    }
    return row;
  }

  static Note _toNote(NoteRow row) {
    return Note(
      id: row.id,
      title: row.title,
      body: row.body,
      createdAt: _fromMs(row.createdAt),
      updatedAt: _fromMs(row.updatedAt),
      deletedAt: row.deletedAt == null ? null : _fromMs(row.deletedAt!),
      isPinned: row.isPinned,
      isArchived: row.isArchived,
      source: NoteSource.parse(row.source),
      version: row.version,
    );
  }

  static Tag _toTag(TagRow row) {
    return Tag(id: row.id, name: row.name, createdAt: _fromMs(row.createdAt));
  }

  static DateTime _fromMs(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
}
