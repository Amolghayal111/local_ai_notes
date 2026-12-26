import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/data/db/app_database.dart';
import 'package:local_ai_notes/data/repositories/drift_notes_repository.dart';
import 'package:local_ai_notes/domain/entities/backup.dart';
import 'package:local_ai_notes/domain/entities/note.dart';
import 'package:local_ai_notes/domain/repositories/notes_repository.dart';

typedef _MemoryFixture = ({
  AppDatabase db,
  DriftNotesRepository repo,
  void Function(Duration) advance,
});

_MemoryFixture _memoryFixture() {
  final db = AppDatabase.inMemory();
  addTearDown(db.close);
  var now = DateTime.utc(2026, 3, 1, 10);
  final repo = DriftNotesRepository(database: db, clock: () => now);
  void advance(Duration duration) {
    now = now.add(duration);
  }

  return (db: db, repo: repo, advance: advance);
}

Future<int> _outboxCount(AppDatabase db) async {
  final rows = await db
      .customSelect('SELECT COUNT(*) AS c FROM outbox_events')
      .get();
  return rows.single.read<int>('c');
}

Future<List<Map<String, Object?>>> _outboxRows(AppDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT * FROM outbox_events ORDER BY created_at ASC, rowid ASC',
      )
      .get();
  return rows.map((row) => Map<String, Object?>.from(row.data)).toList();
}

void main() {
  group('create and read', () {
    test(
      'creates a note with normalized tags and a single outbox event',
      () async {
        final f = _memoryFixture();
        final note = await f.repo.createNote(
          title: 'Doctor visit',
          body: 'Bring insurance card',
          tags: const [' Work ', '#Ideas', 'work', '', '  ', 'Ideas'],
        );

        expect(note.id, isNotEmpty);
        expect(note.version, 1);
        expect(note.source, NoteSource.manual);
        expect(note.createdAt, DateTime.utc(2026, 3, 1, 10));
        expect(note.updatedAt, note.createdAt);
        expect(note.isPinned, isFalse);
        expect(note.isArchived, isFalse);
        expect(note.deletedAt, isNull);

        final stored = await f.repo.getNote(note.id);
        expect(stored, isNotNull);
        expect(stored!.title, 'Doctor visit');

        final listed = await f.repo.watchNotes().first;
        expect(listed, hasLength(1));
        expect(listed.single.tags.map((tag) => tag.name), ['ideas', 'work']);

        final tags = await f.repo.watchTags().first;
        expect(tags.map((tag) => tag.name), ['ideas', 'work']);

        final outbox = await _outboxRows(f.db);
        expect(outbox, hasLength(1));
        expect(outbox.single['operation'], 'create');
        expect(outbox.single['entity_type'], 'note');
        expect(outbox.single['entity_id'], note.id);
        expect(outbox.single['base_version'], 0);
        expect(outbox.single['status'], 'pending');
      },
    );

    test('untitled notes fall back to a display title', () async {
      final f = _memoryFixture();
      final note = await f.repo.createNote(body: 'Just a thought');
      expect(note.title, '');
      expect(note.displayTitle, 'Untitled note');
    });

    test('getNote returns null for unknown ids', () async {
      final f = _memoryFixture();
      expect(await f.repo.getNote('missing'), isNull);
    });

    test('tag normalization handles case, hashes, whitespace and length', () {
      final long = 'a' * 60;
      expect(
        DriftNotesRepository.normalizeTagNames([
          '  #Home  ',
          'HOME',
          'two   words',
          '',
          '#',
          long,
        ]),
        ['home', 'two words', 'a' * DriftNotesRepository.maxTagLength],
      );
    });
  });

  group('update, pin, archive', () {
    test('updates text, tags, timestamp and version', () async {
      final f = _memoryFixture();
      final created = await f.repo.createNote(
        title: 'Draft',
        body: 'First',
        tags: const ['old'],
      );
      f.advance(const Duration(minutes: 5));

      final updated = await f.repo.updateNote(
        created.id,
        title: 'Final',
        body: 'Second',
        tags: const ['new', 'other'],
      );

      expect(updated.title, 'Final');
      expect(updated.body, 'Second');
      expect(updated.version, 2);
      expect(updated.updatedAt, DateTime.utc(2026, 3, 1, 10, 5));
      expect(updated.createdAt, created.createdAt);

      final listed = await f.repo.watchNotes().first;
      expect(listed.single.tags.map((tag) => tag.name), ['new', 'other']);
      final tags = await f.repo.watchTags().first;
      expect(tags.map((tag) => tag.name), contains('old'));

      // Omitting tags leaves the existing tags in place.
      final again = await f.repo.updateNote(created.id, body: 'Third');
      expect(again.version, 3);
      final listedAgain = await f.repo.watchNotes().first;
      expect(listedAgain.single.tags.map((tag) => tag.name), ['new', 'other']);

      // Passing an empty list clears the note's tags.
      await f.repo.updateNote(created.id, tags: const []);
      final cleared = await f.repo.watchNotes().first;
      expect(cleared.single.tags, isEmpty);
    });

    test('throws NoteNotFoundException when updating a missing note', () async {
      final f = _memoryFixture();
      await expectLater(
        f.repo.updateNote('missing', title: 'x'),
        throwsA(isA<NoteNotFoundException>()),
      );
      expect(await _outboxCount(f.db), 0);
    });

    test(
      'pinned notes stay in Notes at the top and appear in Pinned',
      () async {
        final f = _memoryFixture();
        final first = await f.repo.createNote(title: 'First');
        f.advance(const Duration(minutes: 1));
        final second = await f.repo.createNote(title: 'Second');
        f.advance(const Duration(minutes: 1));

        await f.repo.updateNote(first.id, isPinned: true);
        final active = await f.repo.watchNotes().first;
        expect(active.map((e) => e.note.id), [first.id, second.id]);

        final pinned = await f.repo.watchNotes(view: NotesView.pinned).first;
        expect(pinned.map((e) => e.note.id), [first.id]);

        final unpinned = await f.repo.updateNote(first.id, isPinned: false);
        expect(unpinned.isPinned, isFalse);
        expect(await f.repo.watchNotes(view: NotesView.pinned).first, isEmpty);
      },
    );

    test('archiving moves a note out of Notes into Archived', () async {
      final f = _memoryFixture();
      final note = await f.repo.createNote(title: 'Old project');
      await f.repo.updateNote(note.id, isArchived: true);

      expect(await f.repo.watchNotes().first, isEmpty);
      expect(await f.repo.watchNotes(view: NotesView.pinned).first, isEmpty);
      final archived = await f.repo.watchNotes(view: NotesView.archived).first;
      expect(archived.single.note.id, note.id);
      expect(archived.single.note.isArchived, isTrue);

      await f.repo.updateNote(note.id, isArchived: false);
      final active = await f.repo.watchNotes().first;
      expect(active.single.note.id, note.id);
      expect(await f.repo.watchNotes(view: NotesView.archived).first, isEmpty);
    });

    test('watchNotes emits again after a mutation', () async {
      final f = _memoryFixture();
      final created = await f.repo.createNote(title: 'First');
      final refreshed = f.repo.watchNotes().firstWhere(
        (items) => items.any((entry) => entry.note.title == 'Updated'),
      );
      await f.repo.updateNote(created.id, title: 'Updated');
      final items = await refreshed.timeout(const Duration(seconds: 5));
      expect(items.single.note.title, 'Updated');
    });

    test('watchTags emits again after a tag is added', () async {
      final f = _memoryFixture();
      final created = await f.repo.createNote(title: 'First');
      final refreshed = f.repo.watchTags().firstWhere(
        (tags) => tags.any((tag) => tag.name == 'later'),
      );
      await f.repo.updateNote(created.id, tags: const ['later']);
      final tags = await refreshed.timeout(const Duration(seconds: 5));
      expect(tags.map((tag) => tag.name), ['later']);
    });
  });

  group('search and tag filter', () {
    test('FTS finds notes by title and body, including prefixes', () async {
      final f = _memoryFixture();
      final doctor = await f.repo.createNote(
        title: 'Doctor visit',
        body: 'Annual checkup with Dr. Patel',
        tags: const ['health'],
      );
      f.advance(const Duration(minutes: 1));
      final shopping = await f.repo.createNote(
        title: 'Groceries',
        body: 'Milk, eggs, and bread',
        tags: const ['home'],
      );

      Future<List<String>> ids(
        String query, {
        NotesView view = NotesView.active,
      }) async {
        final result = await f.repo.watchNotes(query: query, view: view).first;
        return result.map((entry) => entry.note.id).toList();
      }

      expect(await ids('doctor'), [doctor.id]);
      expect(await ids('DOCTOR'), [doctor.id]);
      expect(await ids('ann'), [doctor.id]);
      expect(await ids('patel'), [doctor.id]);
      expect(await ids('milk'), [shopping.id]);
      expect(await ids('annual checkup'), [doctor.id]);
      expect(await ids('annual eggs'), isEmpty);
      expect(await ids('zzz'), isEmpty);
      // A whitespace-only query is treated as no search: newest first.
      expect(await ids('   '), [shopping.id, doctor.id]);
    });

    test('FTS syntax typed by the user cannot break the query', () async {
      final f = _memoryFixture();
      final note = await f.repo.createNote(
        title: 'Milk and eggs',
        body: 'Notes about "bread" (and butter) OR cheese*',
      );

      for (final query in [
        'milk AND (eggs) OR "bread"*',
        'butter -cheese',
        'milk: (eggs)',
      ]) {
        final result = await f.repo.watchNotes(query: query).first;
        expect(
          result.map((entry) => entry.note.id),
          contains(note.id),
          reason: 'query "$query" should still match safely',
        );
      }

      // Queries with only punctuation produce no searchable tokens.
      for (final query in ['"""', 'NEAR(', '***']) {
        expect(await f.repo.watchNotes(query: query).first, isEmpty);
      }

      final noMatch = await f.repo.watchNotes(query: 'milk zzz').first;
      expect(noMatch, isEmpty);
    });

    test(
      'trashed notes are excluded from active search but searchable in trash',
      () async {
        final f = _memoryFixture();
        final note = await f.repo.createNote(
          title: 'Milk run',
          body: 'Buy milk',
        );
        await f.repo.softDeleteNote(note.id);

        expect(await f.repo.watchNotes(query: 'milk').first, isEmpty);
        final trash = await f.repo
            .watchNotes(query: 'milk', view: NotesView.trash)
            .first;
        expect(trash.single.note.id, note.id);
      },
    );

    test('tag filter narrows notes by tag id', () async {
      final f = _memoryFixture();
      await f.repo.createNote(title: 'One', tags: const ['alpha']);
      await f.repo.createNote(title: 'Two', tags: const ['beta', 'alpha']);
      final tags = await f.repo.watchTags().first;
      final alpha = tags.firstWhere((tag) => tag.name == 'alpha');

      final filtered = await f.repo.watchNotes(tagId: alpha.id).first;
      expect(
        filtered.map((entry) => entry.note.title),
        containsAll(['One', 'Two']),
      );

      final beta = tags.firstWhere((tag) => tag.name == 'beta');
      final betaNotes = await f.repo.watchNotes(tagId: beta.id).first;
      expect(betaNotes.map((entry) => entry.note.title), ['Two']);
    });
  });

  group('trash, restore and purge', () {
    test('soft delete, restore, permanent delete and cascade', () async {
      final f = _memoryFixture();
      final note = await f.repo.createNote(
        title: 'Temporary',
        tags: const ['cleanup'],
      );

      await f.repo.softDeleteNote(note.id);
      expect(await f.repo.watchNotes().first, isEmpty);
      final trashed = await f.repo.watchNotes(view: NotesView.trash).first;
      expect(trashed.single.note.id, note.id);
      expect(trashed.single.note.deletedAt, isNotNull);
      expect(trashed.single.note.version, 2);

      // Soft delete is idempotent.
      await f.repo.softDeleteNote(note.id);
      expect((await f.repo.getNote(note.id))!.version, 2);

      await f.repo.restoreNote(note.id);
      final restored = await f.repo.getNote(note.id);
      expect(restored!.deletedAt, isNull);
      expect(restored.version, 3);
      expect(await f.repo.watchNotes().first, hasLength(1));

      // Restore is idempotent too.
      await f.repo.restoreNote(note.id);
      expect((await f.repo.getNote(note.id))!.version, 3);

      await f.repo.softDeleteNote(note.id);
      await f.repo.permanentlyDeleteNote(note.id);
      expect(await f.repo.getNote(note.id), isNull);
      expect(await f.repo.watchNotes(view: NotesView.trash).first, isEmpty);

      final links = await f.db
          .customSelect('SELECT COUNT(*) AS c FROM note_tags')
          .get();
      expect(links.single.read<int>('c'), 0);
      // The tag itself remains available until data is cleared.
      expect((await f.repo.watchTags().first).map((tag) => tag.name), [
        'cleanup',
      ]);

      // Purging a missing note is a no-op.
      await f.repo.permanentlyDeleteNote('missing');
    });

    test('throws for missing notes on trash and restore', () async {
      final f = _memoryFixture();
      await expectLater(
        f.repo.softDeleteNote('missing'),
        throwsA(isA<NoteNotFoundException>()),
      );
      await expectLater(
        f.repo.restoreNote('missing'),
        throwsA(isA<NoteNotFoundException>()),
      );
    });

    test('emptyTrash permanently removes only trashed notes', () async {
      final f = _memoryFixture();
      final keep = await f.repo.createNote(title: 'Keep');
      final t1 = await f.repo.createNote(title: 'T1', tags: const ['x']);
      final t2 = await f.repo.createNote(title: 'T2');
      await f.repo.softDeleteNote(t1.id);
      await f.repo.softDeleteNote(t2.id);

      await f.repo.emptyTrash();
      expect(await f.repo.getNote(t1.id), isNull);
      expect(await f.repo.getNote(t2.id), isNull);
      expect(await f.repo.getNote(keep.id), isNotNull);
      expect((await f.repo.watchNotes().first).map((e) => e.note.id), [
        keep.id,
      ]);
    });

    test(
      'deleteAllLocalData clears notes, tags, outbox and settings',
      () async {
        final f = _memoryFixture();
        await f.repo.createNote(title: 'One', tags: const ['a']);
        await f.repo.createNote(title: 'Two', tags: const ['b']);
        await f.db.customStatement(
          "INSERT INTO settings (key, value_json, updated_at) VALUES ('k', '{}', 1)",
        );

        await f.repo.deleteAllLocalData();

        for (final table in [
          'notes',
          'tags',
          'note_tags',
          'outbox_events',
          'settings',
        ]) {
          final row = await f.db
              .customSelect('SELECT COUNT(*) AS c FROM $table')
              .getSingle();
          expect(row.read<int>('c'), 0, reason: '$table should be empty');
        }
        expect(await f.repo.watchNotes(view: NotesView.trash).first, isEmpty);
        expect(await f.repo.watchTags().first, isEmpty);
      },
    );
  });

  group('outbox', () {
    test(
      'records one event per mutation with base version and payload',
      () async {
        final f = _memoryFixture();
        final note = await f.repo.createNote(title: 'One');
        await f.repo.updateNote(note.id, title: 'Two');
        await f.repo.softDeleteNote(note.id);
        await f.repo.restoreNote(note.id);
        await f.repo.permanentlyDeleteNote(note.id);

        final rows = await _outboxRows(f.db);
        expect(rows.map((row) => row['operation']), [
          'create',
          'update',
          'delete',
          'restore',
          'purge',
        ]);
        expect(rows.map((row) => row['base_version']), [0, 1, 2, 3, 4]);
        for (final row in rows) {
          expect(row['entity_type'], 'note');
          expect(row['entity_id'], note.id);
          expect(row['status'], 'pending');
          expect(row['retry_count'], 0);
          expect(
            () => jsonDecode(row['payload_json']! as String),
            returnsNormally,
          );
        }
        final updatePayload = jsonDecode(
          rows[1]['payload_json']! as String,
        ) as Map<String, dynamic>;
        expect(updatePayload['title'], 'Two');
        expect(updatePayload['version'], 2);
      },
    );

    test('a failed mutation adds no outbox event', () async {
      final f = _memoryFixture();
      final note = await f.repo.createNote(title: 'One');
      expect(await _outboxCount(f.db), 1);
      await expectLater(
        f.repo.updateNote('missing', title: 'x'),
        throwsA(isA<NoteNotFoundException>()),
      );
      expect(await _outboxCount(f.db), 1);
      expect((await f.repo.getNote(note.id))!.title, 'One');
    });
  });

  group('backup export/import', () {
    test(
      'exports a versioned JSON document with all notes and state',
      () async {
        final f = _memoryFixture();
        final active = await f.repo.createNote(
          title: 'Active',
          body: 'Body',
          tags: const ['work'],
        );
        final pinned = await f.repo.createNote(title: 'Pinned');
        await f.repo.updateNote(pinned.id, isPinned: true);
        final archived = await f.repo.createNote(title: 'Archived');
        await f.repo.updateNote(archived.id, isArchived: true);
        final trashed = await f.repo.createNote(
          title: 'Trashed',
          tags: const ['old'],
        );
        await f.repo.softDeleteNote(trashed.id);

        final json = await f.repo.exportBackupJson();
        final decoded = jsonDecode(json) as Map<String, dynamic>;
        expect(decoded['format'], BackupPayload.formatId);
        expect(decoded['version'], BackupPayload.currentVersion);
        expect((decoded['notes'] as List), hasLength(4));

        final notes = (decoded['notes'] as List).cast<Map<String, dynamic>>();
        final trashedJson = notes.firstWhere((n) => n['id'] == trashed.id);
        expect(trashedJson['deletedAt'], isNotNull);
        expect(trashedJson['tags'], ['old']);
        final pinnedJson = notes.firstWhere((n) => n['id'] == pinned.id);
        expect(pinnedJson['isPinned'], isTrue);
        expect(
          notes.firstWhere((n) => n['id'] == archived.id)['isArchived'],
          isTrue,
        );
        expect(notes.firstWhere((n) => n['id'] == active.id)['body'], 'Body');
      },
    );

    test(
      'round-trips into a new database and can skip or replace existing',
      () async {
        final source = _memoryFixture();
        final keep = await source.repo.createNote(
          title: 'Keep',
          body: 'Persisted body',
          tags: const ['work', 'ideas'],
        );
        final pinned = await source.repo.createNote(
          title: 'Pinned',
          body: 'Top',
        );
        await source.repo.updateNote(pinned.id, isPinned: true);
        final trashed = await source.repo.createNote(
          title: 'Trashed',
          tags: const ['old'],
        );
        await source.repo.softDeleteNote(trashed.id);
        source.advance(const Duration(days: 1));
        final backup = await source.repo.exportBackupJson();

        final target = _memoryFixture();
        final firstImport = await target.repo.importBackupJson(backup);
        expect(firstImport.imported, 3);
        expect(firstImport.updated, 0);
        expect(firstImport.skipped, 0);

        final restored = await target.repo.getNote(keep.id);
        expect(restored, isNotNull);
        expect(restored!.title, 'Keep');
        expect(restored.createdAt, keep.createdAt);
        expect(restored.version, 1);
        expect(
          (await target.repo.watchNotes(view: NotesView.trash).first)
              .single
              .note
              .id,
          trashed.id,
        );
        final targetTags = await target.repo.watchTags().first;
        expect(
          targetTags.map((t) => t.name),
          containsAll(['work', 'ideas', 'old']),
        );

        // Importing the same backup again skips every existing note.
        final secondImport = await target.repo.importBackupJson(backup);
        expect(secondImport.imported, 0);
        expect(secondImport.updated, 0);
        expect(secondImport.skipped, 3);

        // Local edit is preserved when replace is off.
        final edited = await target.repo.updateNote(
          keep.id,
          title: 'Edited locally',
        );
        expect(edited.version, 2);
        final thirdImport = await target.repo.importBackupJson(backup);
        expect(thirdImport.skipped, 3);
        expect((await target.repo.getNote(keep.id))!.title, 'Edited locally');

        // Replace overwrites content and bumps the local version.
        final replaced = await target.repo.importBackupJson(
          backup,
          replaceExisting: true,
        );
        expect(replaced.imported, 0);
        expect(replaced.updated, 3);
        expect(replaced.skipped, 0);
        final finalKeep = await target.repo.getNote(keep.id);
        expect(finalKeep!.title, 'Keep');
        expect(finalKeep.version, 3);

        // Imported mutations also produce outbox events.
        final outbox = await _outboxRows(target.db);
        expect(
          outbox.where((row) => row['operation'] == 'import.create'),
          hasLength(3),
        );
        expect(
          outbox.where((row) => row['operation'] == 'import.update'),
          hasLength(3),
        );
      },
    );

    test('rejects malformed or unsupported backups without touching data', () async {
      final f = _memoryFixture();
      await f.repo.createNote(title: 'Existing');

      final invalid = <String>[
        'not json',
        '[]',
        '{}',
        '{"format":"other","version":1,"notes":[]}',
        '{"format":"${BackupPayload.formatId}","version":99,"notes":[]}',
        '{"format":"${BackupPayload.formatId}","version":1,"notes":"nope"}',
        '{"format":"${BackupPayload.formatId}","version":1,"notes":[{"id":"x"}]}',
        '{"format":"${BackupPayload.formatId}","version":1,"notes":[{"id":"x","title":"t","body":"b","createdAt":"bad","updatedAt":"2026-01-01T00:00:00Z"}]}',
      ];
      for (final json in invalid) {
        await expectLater(
          f.repo.importBackupJson(json),
          throwsA(isA<BackupFormatException>()),
          reason: 'input: $json',
        );
      }

      final listed = await f.repo.watchNotes().first;
      expect(listed.map((e) => e.note.title), ['Existing']);
    });
  });

  group('on-device persistence', () {
    test(
      'notes, tags and FTS survive closing and reopening the database file',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'local_ai_notes_test_',
        );
        addTearDown(() async {
          if (await directory.exists()) {
            await directory.delete(recursive: true);
          }
        });
        final file = File('${directory.path}/notes.sqlite');

        final db1 = AppDatabase(NativeDatabase(file));
        final repo1 = DriftNotesRepository(database: db1);
        final note = await repo1.createNote(
          title: 'Persistent note',
          body: 'Survives restart with milk',
          tags: const ['saved'],
        );
        await db1.close();
        expect(await file.exists(), isTrue);

        final db2 = AppDatabase(NativeDatabase(file));
        addTearDown(db2.close);
        final repo2 = DriftNotesRepository(database: db2);
        final reloaded = await repo2.getNote(note.id);
        expect(reloaded, isNotNull);
        expect(reloaded!.title, 'Persistent note');
        final listed = await repo2.watchNotes(query: 'milk').first;
        expect(listed.single.note.id, note.id);
        expect(listed.single.tags.map((t) => t.name), ['saved']);
        expect((await _outboxRows(db2)).single['operation'], 'create');
      },
    );
  });
}
