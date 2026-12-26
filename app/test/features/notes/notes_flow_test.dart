import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_app.dart';

Future<void> _openMenu(
  WidgetTester tester,
  String noteId,
  String actionKey,
) async {
  await tester.tap(find.byKey(ValueKey('note_menu_$noteId')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(actionKey)));
  await tester.pumpAndSettle();
}

Future<void> _tapView(WidgetTester tester, String view) async {
  await tester.tap(find.byKey(ValueKey('view_chip_$view')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('search, tag filter, and chips narrow the notes list', (
    tester,
  ) async {
    final harness = createTestHarness();
    await harness.repository.createNote(
      title: 'Doctor visit',
      body: 'Annual checkup with Dr. Patel',
      tags: const ['health'],
    );
    await harness.repository.createNote(
      title: 'Groceries',
      body: 'Milk, eggs, and bread',
      tags: const ['home'],
    );
    await pumpTestApp(tester, harness: harness);

    expect(find.text('Doctor visit'), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);
    expect(find.byKey(const ValueKey('tag_filter_health')), findsOneWidget);
    expect(find.byKey(const ValueKey('tag_filter_home')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('notes_search_field')),
      'milk',
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('Doctor visit'), findsNothing);

    // Search is FTS prefix matching too.
    await tester.enterText(
      find.byKey(const ValueKey('notes_search_field')),
      'ann',
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Doctor visit'), findsOneWidget);
    expect(find.text('Groceries'), findsNothing);

    // A query with no hits shows the search empty state, and clearing restores.
    await tester.enterText(
      find.byKey(const ValueKey('notes_search_field')),
      'zzz',
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('No notes found'), findsOneWidget);
    final clearButton = find.byKey(const ValueKey('empty_clear_search_button'));
    await tester.ensureVisible(clearButton);
    await tester.pumpAndSettle();
    await tester.tap(clearButton);
    await tester.pumpAndSettle();
    expect(find.text('Doctor visit'), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);

    // Tag chips filter by tag and toggle off again.
    await tester.tap(find.byKey(const ValueKey('tag_filter_health')));
    await tester.pumpAndSettle();
    expect(find.text('Doctor visit'), findsOneWidget);
    expect(find.text('Groceries'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('tag_filter_health')));
    await tester.pumpAndSettle();
    expect(find.text('Groceries'), findsOneWidget);

    // Empty views explain themselves.
    await _tapView(tester, 'pinned');
    expect(find.text('No pinned notes'), findsOneWidget);
    await _tapView(tester, 'archived');
    expect(find.text('Nothing archived'), findsOneWidget);
    await _tapView(tester, 'trash');
    expect(find.text('Trash is empty'), findsOneWidget);
    await _tapView(tester, 'active');
    expect(find.text('Doctor visit'), findsOneWidget);
  });

  testWidgets(
    'pin, archive, trash with undo, restore, delete forever, and empty trash',
    (tester) async {
      final harness = createTestHarness();
      final trip = await harness.repository.createNote(
        title: 'Trip plan',
        body: 'Pack passport',
      );
      final second = await harness.repository.createNote(title: 'Second note');
      await pumpTestApp(tester, harness: harness);

      // Pin -> appears in Pinned; unpin -> Pinned is empty again.
      await _openMenu(tester, trip.id, 'action_pin');
      expect(find.text('Note pinned'), findsOneWidget);
      expect(find.text('Trip plan'), findsOneWidget);
      await _tapView(tester, 'pinned');
      expect(find.text('Trip plan'), findsOneWidget);
      expect(find.text('Second note'), findsNothing);

      await _openMenu(tester, trip.id, 'action_unpin');
      expect(find.text('No pinned notes'), findsOneWidget);

      // Archive -> leaves Notes, appears in Archived; unarchive restores it.
      await _tapView(tester, 'active');
      await _openMenu(tester, trip.id, 'action_archive');
      expect(find.text('Trip plan'), findsNothing);
      await _tapView(tester, 'archived');
      expect(find.text('Trip plan'), findsOneWidget);
      await _openMenu(tester, trip.id, 'action_unarchive');
      expect(find.text('Nothing archived'), findsOneWidget);

      await _tapView(tester, 'active');
      expect(find.text('Trip plan'), findsOneWidget);

      // Move to trash and immediately undo from the snackbar.
      await _openMenu(tester, trip.id, 'action_trash');
      expect(find.text('Trip plan'), findsNothing);
      expect(find.text('Note moved to trash'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Trip plan'), findsOneWidget);
      expect(find.text('Note restored'), findsOneWidget);

      // Trash -> restore from the trash view.
      await _openMenu(tester, trip.id, 'action_trash');
      await _tapView(tester, 'trash');
      expect(find.text('Trip plan'), findsOneWidget);
      expect(find.byKey(const ValueKey('new_note_fab')), findsNothing);
      expect(find.byKey(const ValueKey('empty_trash_button')), findsOneWidget);
      await _openMenu(tester, trip.id, 'action_restore');
      expect(find.text('Trash is empty'), findsOneWidget);

      // Trash -> delete forever with confirmation.
      await _tapView(tester, 'active');
      await _openMenu(tester, trip.id, 'action_trash');
      await _tapView(tester, 'trash');
      await _openMenu(tester, trip.id, 'action_delete_forever');
      expect(find.text('Delete forever?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('confirm_delete_button')));
      await tester.pumpAndSettle();
      expect(find.text('Trash is empty'), findsOneWidget);
      expect(find.text('Note deleted forever'), findsOneWidget);
      expect(await harness.repository.getNote(trip.id), isNull);

      // Empty trash permanently removes everything else in trash.
      await _tapView(tester, 'active');
      await _openMenu(tester, second.id, 'action_trash');
      await _tapView(tester, 'trash');
      await tester.tap(find.byKey(const ValueKey('empty_trash_button')));
      await tester.pumpAndSettle();
      expect(find.text('Empty trash?'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('confirm_empty_trash_button')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Trash is empty'), findsOneWidget);
      expect(find.text('Trash emptied'), findsOneWidget);
      expect(await harness.repository.getNote(second.id), isNull);

      await _tapView(tester, 'active');
      expect(find.text('A quiet place for your thoughts'), findsOneWidget);
    },
  );

  testWidgets('editing an existing note autosaves text and tags', (
    tester,
  ) async {
    final harness = createTestHarness();
    final shopping = await harness.repository.createNote(
      title: 'Shopping',
      body: 'Milk',
      tags: const ['home'],
    );
    await pumpTestApp(tester, harness: harness);

    await tester.tap(find.text('Shopping'));
    await tester.pumpAndSettle();
    expect(find.text('Edit note'), findsOneWidget);
    expect(find.text('Saved'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('note_body_field')),
      'Milk and eggs',
    );
    await tester.enterText(
      find.byKey(const ValueKey('note_tags_field')),
      'home, Weekend',
    );
    await tester.enterText(
      find.byKey(const ValueKey('note_title_field')),
      'Weekend shopping',
    );
    expect(find.text('Unsaved changes'), findsOneWidget);

    // Save button flushes immediately, before the autosave timer.
    await tester.tap(find.byKey(const ValueKey('editor_save_button')));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);

    final saved = await harness.repository.getNote(shopping.id);
    expect(saved!.title, 'Weekend shopping');
    expect(saved.body, 'Milk and eggs');
    final tags = await harness.repository.getTagsForNote(shopping.id);
    expect(tags.map((tag) => tag.name), ['home', 'weekend']);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Weekend shopping'), findsOneWidget);
    expect(find.text('Milk and eggs'), findsOneWidget);
    // Tag chip on the card and in the filter row.
    expect(find.text('#weekend'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('tag_filter_weekend')));
    await tester.pumpAndSettle();
    expect(find.text('Weekend shopping'), findsOneWidget);
  });

  testWidgets('new note is saved when leaving before the autosave timer', (
    tester,
  ) async {
    final harness = await pumpTestApp(tester);

    await tester.tap(find.byKey(const ValueKey('new_note_fab')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('note_title_field')),
      'Quick thought',
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    final notes = await harness.repository.watchNotes().first;
    expect(notes.map((entry) => entry.note.title), ['Quick thought']);
    expect(find.text('Quick thought'), findsOneWidget);
  });

  testWidgets('new note autosaves after the debounce delay', (tester) async {
    final harness = await pumpTestApp(tester);

    await tester.tap(find.byKey(const ValueKey('new_note_fab')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('note_title_field')),
      'Keep me',
    );
    await tester.pump();
    expect(find.text('Unsaved changes'), findsOneWidget);
    expect(await harness.repository.watchNotes().first, isEmpty);

    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    final notes = await harness.repository.watchNotes().first;
    expect(notes.map((entry) => entry.note.title), ['Keep me']);
  });
}
