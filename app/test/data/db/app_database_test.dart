import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/data/db/app_database.dart';

Future<Set<String>> _schemaObjects(AppDatabase db) async {
  final rows = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'",
      )
      .get();
  return rows.map((row) => row.read<String>('name')).toSet();
}

Future<int> _countFts(AppDatabase db, String match) async {
  final rows = await db
      .customSelect(
        'SELECT n.id AS id FROM notes_fts f '
        'JOIN notes n ON n.rowid = f.rowid '
        'WHERE notes_fts MATCH ?',
        variables: [Variable<String>(match)],
      )
      .get();
  return rows.length;
}

void main() {
  group('AppDatabase schema v2 (migration smoke test)', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.inMemory();
    });

    tearDown(() async {
      await db.close();
    });

    test('reports schema version 2 and enables foreign keys', () async {
      expect(db.schemaVersion, 2);
      final version = await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.data.values.first, 2);

      await db.customSelect('SELECT 1').get();
      final fk = await db.customSelect('PRAGMA foreign_keys').getSingle();
      expect(fk.data.values.first, 1);
    });

    test('creates all tables, indexes, triggers and FTS5', () async {
      final objects = await _schemaObjects(db);
      for (final table in [
        'notes',
        'tags',
        'note_tags',
        'outbox_events',
        'settings',
        'usage_ledger',
      ]) {
        expect(objects, contains(table), reason: 'missing table $table');
      }
      expect(objects, contains('notes_fts'));
      for (final trigger in ['notes_fts_ai', 'notes_fts_ad', 'notes_fts_au']) {
        expect(objects, contains(trigger), reason: 'missing trigger $trigger');
      }
      for (final index in [
        'idx_notes_updated_at',
        'idx_notes_deleted_at',
        'idx_notes_pinned',
        'idx_notes_archived',
        'idx_note_tags_note_id',
        'idx_note_tags_tag_id',
        'idx_outbox_status',
      ]) {
        expect(objects, contains(index), reason: 'missing index $index');
      }
    });

    test('FTS5 triggers keep the search index in sync', () async {
      await db.customStatement(
        "INSERT INTO notes (id, title, body, created_at, updated_at) "
        "VALUES ('n1', 'Doctor visit', 'Annual checkup notes', 1, 1)",
      );
      expect(await _countFts(db, '"doctor"*'), 1);

      await db.customStatement(
        "UPDATE notes SET title = 'Groceries', body = 'milk and eggs' "
        "WHERE id = 'n1'",
      );
      expect(await _countFts(db, '"doctor"*'), 0);
      expect(await _countFts(db, '"milk"*'), 1);

      await db.customStatement("DELETE FROM notes WHERE id = 'n1'");
      expect(await _countFts(db, '"milk"*'), 0);

      await db.customStatement(
        "INSERT INTO notes_fts(notes_fts) VALUES('integrity-check')",
      );
    });
  });
}
