import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/features/settings/presentation/settings_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_app.dart';

Future<void> _scrollTo(WidgetTester tester, Key key) async {
  await tester.scrollUntilVisible(
    find.byKey(key),
    150,
    scrollable: find
        .descendant(
          of: find.byType(SettingsPage),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('export, invalid import, skipped import, and delete all', (
    tester,
  ) async {
    final harness = createTestHarness();
    await harness.repository.createNote(
      title: 'Backup note',
      body: 'Keep this safe',
      tags: const ['backup'],
    );
    await pumpTestApp(tester, harness: harness);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    // Export shows a copyable JSON backup.
    await _scrollTo(tester, const ValueKey('export_notes_tile'));
    await tester.tap(find.byKey(const ValueKey('export_notes_tile')));
    await tester.pumpAndSettle();
    final selectable = tester.widget<SelectableText>(
      find.byKey(const ValueKey('export_json_text')),
    );
    final exportedJson = selectable.data!;
    final decoded = jsonDecode(exportedJson) as Map<String, dynamic>;
    expect(decoded['format'], 'local_ai_notes.backup');
    expect((decoded['notes'] as List), hasLength(1));
    expect((decoded['notes'] as List).first['title'], 'Backup note');

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('export_json_text')), findsNothing);

    // Invalid JSON is rejected with a friendly message and no data loss.
    await _scrollTo(tester, const ValueKey('import_backup_tile'));
    await tester.tap(find.byKey(const ValueKey('import_backup_tile')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('import_json_field')),
      'not valid json',
    );
    await tester.tap(find.byKey(const ValueKey('import_confirm_button')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Could not import backup: Backup is not valid JSON.'),
      findsOneWidget,
    );
    expect(await harness.repository.getNote('anything'), isNull);

    // Importing the exported backup skips the existing note by default.
    await _scrollTo(tester, const ValueKey('import_backup_tile'));
    await tester.tap(find.byKey(const ValueKey('import_backup_tile')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('import_json_field')),
      exportedJson,
    );
    await tester.tap(find.byKey(const ValueKey('import_confirm_button')));
    await tester.pumpAndSettle();
    expect(
      find.text('Imported 0 notes (0 updated, 1 skipped).'),
      findsOneWidget,
    );

    // Delete all local data after confirmation.
    await _scrollTo(tester, const ValueKey('delete_all_data_tile'));
    await tester.tap(find.byKey(const ValueKey('delete_all_data_tile')));
    await tester.pumpAndSettle();
    expect(find.text('Delete all local data?'), findsOneWidget);

    // Cancel keeps everything.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await harness.repository.watchNotes().first, hasLength(1));

    await tester.tap(find.byKey(const ValueKey('delete_all_data_tile')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm_delete_all_button')));
    await tester.pumpAndSettle();
    expect(find.text('All local data deleted'), findsOneWidget);
    expect(await harness.repository.watchNotes().first, isEmpty);
    expect(await harness.repository.watchTags().first, isEmpty);

    // Notes tab reflects the deletion through the live stream.
    await tester.tap(find.text('Notes'));
    await tester.pumpAndSettle();
    expect(find.text('A quiet place for your thoughts'), findsOneWidget);
  });
}
