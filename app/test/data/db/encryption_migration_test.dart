import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/data/db/app_database.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('plaintext database migrates to an encrypted file in place', () async {
    final dir = await Directory.systemTemp.createTemp('enc_migration');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'notes.sqlite'));
    const key =
        '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';

    final plain = sqlite3.open(file.path);
    plain.execute('CREATE TABLE notes (id TEXT PRIMARY KEY, title TEXT)');
    plain.execute("INSERT INTO notes VALUES ('1', 'Doctor visit')");
    plain.close();
    expect(await file.readAsString().catchError((_) => ''), isNotNull);
    final headerBefore = await _header(file);
    expect(headerBefore, startsWith('SQLite format 3'));

    await AppDatabase.migratePlaintextToEncrypted(file, key);

    final headerAfter = await _header(file);
    expect(headerAfter, isNot(startsWith('SQLite format 3')));

    final encrypted = sqlite3.open(file.path);
    encrypted.execute("PRAGMA key = \"x'$key\"");
    final rows = encrypted.select('SELECT title FROM notes');
    encrypted.close();
    expect(rows.length, 1);
    expect(rows.first['title'], 'Doctor visit');

    // Migrating again is a no-op (already encrypted).
    await AppDatabase.migratePlaintextToEncrypted(file, key);
    final again = sqlite3.open(file.path);
    again.execute("PRAGMA key = \"x'$key\"");
    expect(again.select('SELECT COUNT(*) AS c FROM notes').first['c'], 1);
    again.close();
  });

  test('migration is a no-op for a missing file', () async {
    final dir = await Directory.systemTemp.createTemp('enc_missing');
    addTearDown(() => dir.delete(recursive: true));
    await AppDatabase.migratePlaintextToEncrypted(
      File(p.join(dir.path, 'absent.sqlite')),
      '00' * 32,
    );
    expect(await File(p.join(dir.path, 'absent.sqlite')).exists(), isFalse);
  });
}

Future<String> _header(File file) async {
  final raf = await file.open();
  try {
    return String.fromCharCodes(await raf.read(15));
  } finally {
    await raf.close();
  }
}
