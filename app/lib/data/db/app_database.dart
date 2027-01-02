import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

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

/// Local mirror of cloud-AI credit movements (Phase 5, schema v2).
/// Metadata only (reason + amounts) — never note text or results.
@DataClassName('UsageLedgerRow')
class UsageLedgerEntries extends Table {
  @override
  String get tableName => 'usage_ledger';

  TextColumn get id => text()();
  TextColumn get reason => text()();
  IntColumn get creditsDelta => integer()();
  IntColumn get balanceAfter => integer()();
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
/// Schema version 2 (Phase 5) adds the metadata-only cloud usage ledger.
@DriftDatabase(
  tables: [
    Notes,
    Tags,
    NoteTags,
    OutboxEvents,
    SettingsEntries,
    UsageLedgerEntries,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  static const int phase1SchemaVersion = 1;
  static const int currentSchemaVersion = 2;

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (Migrator m) async {
        await m.createAll();
        for (final statement in _phase1ExtraStatements) {
          await customStatement(statement);
        }
      },
      onUpgrade: (Migrator m, int from, int to) async {
        if (from < 2) {
          await m.createTable(usageLedgerEntries);
        }
      },
      beforeOpen: (OpeningDetails details) async {
        await customStatement('PRAGMA foreign_keys = ON');
      },
    );
  }

  /// Opens the on-device database file in a background isolate.
  ///
  /// The file is encrypted at rest with SQLCipher (see the `sqlite3`
  /// build hook in pubspec.yaml) using a random 32-byte key held in
  /// secure storage. Existing plaintext databases are migrated in
  /// place (verified before the original is replaced). If secure
  /// storage is unavailable (e.g. desktop dev), falls back to a plain
  /// file so the app still starts.
  static Future<AppDatabase> open() async {
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    final file = File(p.join(directory.path, 'local_ai_notes.sqlite'));
    String? key;
    try {
      key = await _loadOrCreateEncryptionKey();
      await migratePlaintextToEncrypted(file, key);
    } catch (_) {
      key = null;
    }
    final encryptionKey = key;
    return AppDatabase(
      NativeDatabase.createInBackground(
        file,
        setup: encryptionKey == null
            ? null
            : (database) {
                database.execute("PRAGMA key = \"x'$encryptionKey\"");
              },
      ),
    );
  }

  static const String _encryptionKeyStorageKey = 'notes_db_key_v1';

  static Future<String> _loadOrCreateEncryptionKey() async {
    const storage = FlutterSecureStorage();
    final existing = await storage.read(key: _encryptionKeyStorageKey);
    if (existing != null && existing.length == 64) {
      return existing;
    }
    final random = Random.secure();
    final key = List<int>.generate(
      32,
      (_) => random.nextInt(256),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    await storage.write(key: _encryptionKeyStorageKey, value: key);
    return key;
  }

  /// Migrates a plaintext SQLite [file] to an encrypted copy in place
  /// using SQLCipher export. No-op when the file is missing or already
  /// encrypted. The original is kept until the encrypted copy verifies.
  @visibleForTesting
  static Future<void> migratePlaintextToEncrypted(
    File file,
    String hexKey,
  ) async {
    if (!await file.exists()) {
      return;
    }
    final raf = await file.open();
    final List<int> header;
    try {
      header = await raf.read(16);
    } finally {
      await raf.close();
    }
    const plainHeader = 'SQLite format 3';
    final isPlain =
        header.length >= plainHeader.length &&
        String.fromCharCodes(header.sublist(0, plainHeader.length)) ==
            plainHeader;
    if (!isPlain) {
      return;
    }
    final tmp = File('${file.path}.encrypted.tmp');
    if (await tmp.exists()) {
      await tmp.delete();
    }
    String literal(String value) => value.replaceAll("'", "''");
    final db = sqlite3.open(file.path);
    try {
      db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      db.execute(
        "ATTACH DATABASE '${literal(tmp.path)}' AS encrypted "
        "KEY \"x'$hexKey\"",
      );
      db.execute("SELECT sqlcipher_export('encrypted')");
      db.execute('DETACH DATABASE encrypted');
    } finally {
      db.close();
    }
    // Verify the encrypted copy opens with the key before swapping it in.
    final check = sqlite3.open(tmp.path);
    try {
      check.execute("PRAGMA key = \"x'$hexKey\"");
      final rows = check.select(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'notes'",
      );
      if (rows.isEmpty) {
        throw StateError('Encrypted database verification failed');
      }
    } finally {
      check.close();
    }
    final backup = File('${file.path}.plain.bak');
    if (await backup.exists()) {
      await backup.delete();
    }
    await file.rename(backup.path);
    await tmp.rename(file.path);
    await backup.delete();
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
