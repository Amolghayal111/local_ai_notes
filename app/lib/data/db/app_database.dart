import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'app_database.g.dart';

@DataClassName('NoteRow')
class Notes extends Table {
  @override
  String get tableName => 'notes';

  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get body => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();
  BoolColumn get isPinned => boolean().withDefault(const Constant(false))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  TextColumn get source => text().withDefault(const Constant('manual'))();
  IntColumn get version => integer().withDefault(const Constant(1))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('TagRow')
class Tags extends Table {
  @override
  String get tableName => 'tags';

  TextColumn get id => text()();
  TextColumn get name => text().unique()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('NoteTagRow')
class NoteTags extends Table {
  @override
  String get tableName => 'note_tags';

  TextColumn get noteId =>
      text().references(Notes, #id, onDelete: KeyAction.cascade)();
  TextColumn get tagId =>
      text().references(Tags, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column<Object>> get primaryKey => {noteId, tagId};
}

@DataClassName('OutboxEventRow')
class OutboxEvents extends Table {
  @override
  String get tableName => 'outbox_events';

  TextColumn get id => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => text()();
  TextColumn get payloadJson => text()();
  IntColumn get baseVersion => integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('SettingRow')
class SettingsEntries extends Table {
  @override
  String get tableName => 'settings';

  TextColumn get key => text()();
  TextColumn get valueJson => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// SQLite schema for Local AI Notes.
///
/// Schema version 1 is Phase 1: notes, tags, note_tags, outbox_events,
/// settings, plus FTS5 search table/triggers and helpful indexes.
@DriftDatabase(tables: [Notes, Tags, NoteTags, OutboxEvents, SettingsEntries])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  static const int phase1SchemaVersion = 1;

  @override
  int get schemaVersion => phase1SchemaVersion;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (Migrator m) async {
        await m.createAll();
        for (final statement in _phase1ExtraStatements) {
          await customStatement(statement);
        }
      },
      beforeOpen: (OpeningDetails details) async {
        await customStatement('PRAGMA foreign_keys = ON');
      },
    );
  }

  /// Opens the on-device database file in a background isolate.
  static Future<AppDatabase> open() async {
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    final file = File(p.join(directory.path, 'local_ai_notes.sqlite'));
    return AppDatabase(NativeDatabase.createInBackground(file));
  }

  /// In-memory database for tests.
  static AppDatabase inMemory() => AppDatabase(NativeDatabase.memory());
}

const List<String> _phase1ExtraStatements = [
  '''
  CREATE VIRTUAL TABLE IF NOT EXISTS notes_fts USING fts5(
    title,
    body,
    content='notes',
    content_rowid='rowid',
    tokenize='unicode61'
  )
  ''',
  '''
  CREATE TRIGGER IF NOT EXISTS notes_fts_ai AFTER INSERT ON notes BEGIN
    INSERT INTO notes_fts(rowid, title, body)
    VALUES (new.rowid, new.title, new.body);
  END
  ''',
  '''
  CREATE TRIGGER IF NOT EXISTS notes_fts_ad AFTER DELETE ON notes BEGIN
    INSERT INTO notes_fts(notes_fts, rowid, title, body)
    VALUES ('delete', old.rowid, old.title, old.body);
  END
  ''',
  '''
  CREATE TRIGGER IF NOT EXISTS notes_fts_au AFTER UPDATE OF title, body ON notes BEGIN
    INSERT INTO notes_fts(notes_fts, rowid, title, body)
    VALUES ('delete', old.rowid, old.title, old.body);
    INSERT INTO notes_fts(rowid, title, body)
    VALUES (new.rowid, new.title, new.body);
  END
  ''',
  'CREATE INDEX IF NOT EXISTS idx_notes_updated_at ON notes(updated_at)',
  'CREATE INDEX IF NOT EXISTS idx_notes_deleted_at ON notes(deleted_at)',
  'CREATE INDEX IF NOT EXISTS idx_notes_pinned ON notes(is_pinned)',
  'CREATE INDEX IF NOT EXISTS idx_notes_archived ON notes(is_archived)',
  'CREATE INDEX IF NOT EXISTS idx_note_tags_note_id ON note_tags(note_id)',
  'CREATE INDEX IF NOT EXISTS idx_note_tags_tag_id ON note_tags(tag_id)',
  'CREATE INDEX IF NOT EXISTS idx_outbox_status ON outbox_events(status, created_at)',
];
