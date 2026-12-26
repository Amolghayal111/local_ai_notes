import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/core/config/app_config.dart';
import 'package:local_ai_notes/core/config/feature_flags.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_app.dart';

Future<void> _openAssistant(WidgetTester tester) async {
  await tester.tap(find.text('Assistant'));
  await tester.pumpAndSettle();
}

/// Pumps enough frames for asset loading, the local database stream, and the
/// short scroll animation to finish.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i += 1) {
    await tester.pump(const Duration(milliseconds: 40));
  }
  await tester.pumpAndSettle();
}

Future<void> _send(WidgetTester tester, String text) async {
  final field = find.byKey(const ValueKey('assistant_input_field'));
  await tester.enterText(field, text);
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('assistant_send_button')));
  await tester.pump();
  await _settle(tester);
}

Future<void> _tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pump();
  await _settle(tester);
}

void main() {
  testWidgets('assistant answers bundled FAQs, help, and fallback offline', (
    tester,
  ) async {
    await pumpTestApp(tester);
    await _openAssistant(tester);

    expect(find.text('On-device rules + offline FAQ'), findsOneWidget);
    expect(
      find.textContaining('your notes stay on this device'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('assistant_input_field')), findsOneWidget);
    expect(find.byKey(const ValueKey('assistant_send_button')), findsOneWidget);
    expect(
      find.textContaining('Hi! I am your offline assistant.'),
      findsOneWidget,
    );

    await _send(tester, 'Is my data private?');
    expect(find.text('Offline FAQ'), findsOneWidget);
    expect(find.textContaining('stored only in this app'), findsOneWidget);

    await _send(tester, 'How do I back up my notes?');
    expect(find.textContaining('Settings → Export notes'), findsOneWidget);

    await _send(tester, 'quantum flux capacitor');
    expect(find.textContaining("couldn't match that"), findsOneWidget);

    await _send(tester, 'call help');
    expect(
      find.textContaining('No help phone line is configured in this build.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('assistant_confirm_button')),
      findsNothing,
    );

    await _tapAndSettle(
      tester,
      find.byKey(const ValueKey('assistant_suggestion_0')),
    );
    expect(
      find.textContaining('Here is what I can do offline:'),
      findsOneWidget,
    );
  });

  testWidgets('create note waits for confirmation, saves, and opens', (
    tester,
  ) async {
    final harness = await pumpTestApp(tester);
    await _openAssistant(tester);

    await _send(tester, 'create note: Grocery list');
    expect(find.text('Create note'), findsOneWidget);
    expect(find.text('Title'), findsOneWidget);
    expect(find.text('Grocery list'), findsWidgets);
    expect(
      find.byKey(const ValueKey('assistant_confirm_button')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('assistant_cancel_button')),
      findsOneWidget,
    );
    expect(await harness.repository.watchNotes().first, isEmpty);

    await _tapAndSettle(
      tester,
      find.byKey(const ValueKey('assistant_confirm_button')),
    );
    expect(find.text('Created note "Grocery list".'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('assistant_confirm_button')),
      findsNothing,
    );

    final saved = await harness.repository.watchNotes().first;
    expect(saved, hasLength(1));
    expect(saved.single.note.title, 'Grocery list');

    await _tapAndSettle(tester, find.widgetWithText(TextButton, 'Open'));
    expect(find.text('Edit note'), findsOneWidget);
    final titleField = tester.widget<TextField>(
      find.byKey(const ValueKey('note_title_field')),
    );
    expect(titleField.controller!.text, 'Grocery list');
  });

  testWidgets('cancel and superseding messages never run a proposed action', (
    tester,
  ) async {
    final harness = await pumpTestApp(tester);
    await _openAssistant(tester);

    await _send(tester, 'create note: Never created');
    expect(
      find.byKey(const ValueKey('assistant_confirm_button')),
      findsOneWidget,
    );
    await _tapAndSettle(
      tester,
      find.byKey(const ValueKey('assistant_cancel_button')),
    );
    expect(find.text('Cancelled. Nothing was changed.'), findsOneWidget);
    expect(find.text('Cancelled — nothing changed.'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('assistant_confirm_button')),
      findsNothing,
    );
    expect(await harness.repository.watchNotes().first, isEmpty);

    await _send(tester, 'create note: Superseded note');
    expect(
      find.byKey(const ValueKey('assistant_confirm_button')),
      findsOneWidget,
    );
    await _send(tester, 'help');
    expect(
      find.textContaining('Here is what I can do offline:'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('assistant_confirm_button')),
      findsNothing,
    );
    expect(await harness.repository.watchNotes().first, isEmpty);
  });

  testWidgets('append and rename edit the note only after confirmation', (
    tester,
  ) async {
    final harness = createTestHarness();
    final note = await harness.repository.createNote(
      title: 'Grocery list',
      body: 'Milk',
    );
    await pumpTestApp(tester, harness: harness);
    await _openAssistant(tester);

    await _send(tester, 'add eggs to Grocery list');
    expect(find.text('Add to note'), findsOneWidget);
    expect(find.text('Text to add'), findsOneWidget);
    expect(find.text('eggs'), findsOneWidget);
    expect(find.text('Add text'), findsOneWidget);
    expect((await harness.repository.getNote(note.id))!.body, 'Milk');

    await _tapAndSettle(
      tester,
      find.byKey(const ValueKey('assistant_confirm_button')),
    );
    expect(find.text('Added that text to "Grocery list".'), findsOneWidget);
    expect((await harness.repository.getNote(note.id))!.body, 'Milk\n\neggs');

    await _send(tester, 'rename Grocery list to Weekend shopping');
    expect(find.text('Update note'), findsOneWidget);
    expect(find.text('New title'), findsOneWidget);
    expect(find.text('Weekend shopping'), findsOneWidget);
    expect(find.text('Save changes'), findsOneWidget);
    expect((await harness.repository.getNote(note.id))!.title, 'Grocery list');

    await _tapAndSettle(
      tester,
      find.byKey(const ValueKey('assistant_confirm_button')),
    );
    expect(
      find.text('Renamed the note to "Weekend shopping".'),
      findsOneWidget,
    );
    expect(
      (await harness.repository.getNote(note.id))!.title,
      'Weekend shopping',
    );
  });

  testWidgets('delete requires confirmation and offers immediate undo', (
    tester,
  ) async {
    final harness = createTestHarness();
    final note = await harness.repository.createNote(
      title: 'Old bill',
      body: 'Pay by Friday',
    );
    await pumpTestApp(tester, harness: harness);
    await _openAssistant(tester);

    await _send(tester, 'delete Old bill');
    expect(find.text('Move to trash'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('assistant_undo_button')), findsNothing);
    expect((await harness.repository.getNote(note.id))!.isDeleted, isFalse);

    await _tapAndSettle(
      tester,
      find.byKey(const ValueKey('assistant_confirm_button')),
    );
    expect(find.textContaining('Moved "Old bill" to Trash.'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.byKey(const ValueKey('assistant_undo_button')), findsOneWidget);
    expect((await harness.repository.getNote(note.id))!.isDeleted, isTrue);
    expect(await harness.repository.watchNotes().first, isEmpty);

    await _tapAndSettle(
      tester,
      find.byKey(const ValueKey('assistant_undo_button')),
    );
    expect(find.text('Restored "Old bill".'), findsOneWidget);
    expect(find.byKey(const ValueKey('assistant_undo_button')), findsNothing);
    expect((await harness.repository.getNote(note.id))!.isDeleted, isFalse);
    expect(await harness.repository.watchNotes().first, hasLength(1));
  });

  testWidgets('search results show in Notes and summarize opens the note', (
    tester,
  ) async {
    final harness = createTestHarness();
    final doctor = await harness.repository.createNote(
      title: 'Doctor visit',
      body:
          'Annual checkup with Dr. Patel is on Friday. '
          'Bring your insurance card.\n'
          '[ ] Book blood test\n'
          'Insurance details are in the folder.',
    );
    await harness.repository.createNote(
      title: 'Grocery list',
      body: 'Milk and eggs',
    );
    await pumpTestApp(tester, harness: harness);
    await _openAssistant(tester);

    await _send(tester, 'search notes for doctor');
    expect(find.text('Found 1 note for "doctor".'), findsOneWidget);
    expect(find.text('Doctor visit'), findsOneWidget);
    expect(find.text('Show in Notes'), findsOneWidget);

    await _tapAndSettle(tester, find.text('Show in Notes'));
    expect(find.text('Local AI Notes'), findsOneWidget);
    final searchField = tester.widget<TextField>(
      find.byKey(const ValueKey('notes_search_field')),
    );
    expect(searchField.controller!.text, 'doctor');
    expect(find.text('Doctor visit'), findsOneWidget);
    expect(find.text('Grocery list'), findsNothing);

    await tester.tap(find.text('Assistant'));
    await tester.pumpAndSettle();
    await _send(tester, 'summarize Doctor visit');
    expect(find.text('Quick summary · extractive, on-device'), findsOneWidget);
    expect(
      find.textContaining('Quick summary of "Doctor visit"'),
      findsOneWidget,
    );
    expect(find.textContaining('Annual checkup with Dr. Patel'), findsWidgets);
    expect(find.textContaining('Action items'), findsOneWidget);
    expect(find.textContaining('Book blood test'), findsWidgets);
    expect(find.textContaining('Keywords:'), findsOneWidget);

    await _tapAndSettle(tester, find.widgetWithText(TextButton, 'Open').last);
    expect(find.text('Edit note'), findsOneWidget);
    final titleField = tester.widget<TextField>(
      find.byKey(const ValueKey('note_title_field')),
    );
    expect(titleField.controller!.text, 'Doctor visit');
    final bodyField = tester.widget<TextField>(
      find.byKey(const ValueKey('note_body_field')),
    );
    expect(bodyField.controller!.text, contains('Book blood test'));
    expect(
      (await harness.repository.getNote(doctor.id))!.body,
      contains('[ ] Book blood test'),
    );
  });

  testWidgets('open note and open screen commands navigate from chat', (
    tester,
  ) async {
    final harness = createTestHarness();
    await harness.repository.createNote(
      title: 'Doctor visit',
      body: 'Bring insurance card',
    );
    await pumpTestApp(tester, harness: harness);
    await _openAssistant(tester);

    await _send(tester, 'open Doctor visit');
    expect(find.text('Edit note'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('note_title_field')))
          .controller!
          .text,
      'Doctor visit',
    );

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Opening "Doctor visit".'), findsOneWidget);

    await _send(tester, 'open settings');
    expect(find.text('AI mode'), findsOneWidget);

    await tester.tap(find.text('Assistant'));
    await tester.pumpAndSettle();
    await _send(tester, 'open trash');
    expect(find.text('Trash is empty'), findsOneWidget);
    final trashChip = tester.widget<ChoiceChip>(
      find.byKey(const ValueKey('view_chip_trash')),
    );
    expect(trashChip.selected, isTrue);
  });

  testWidgets('dial opens the dialer only after confirm and not on cancel', (
    tester,
  ) async {
    final dialer = FakePhoneDialer();
    const config = AppConfig(
      environment: AppEnvironment.dev,
      features: FeatureFlags.disabled,
      helpPhoneNumber: '+91 98765 43210',
    );
    await pumpTestApp(tester, dialer: dialer, config: config);
    await _openAssistant(tester);

    await _send(tester, 'dial 555-0100');
    expect(find.text('Number'), findsOneWidget);
    expect(find.text('555-0100'), findsOneWidget);
    expect(find.text('Open dialer'), findsWidgets);
    expect(dialer.dialed, isEmpty);

    await _tapAndSettle(
      tester,
      find.byKey(const ValueKey('assistant_confirm_button')),
    );
    expect(dialer.dialed, ['555-0100']);
    expect(find.text('Done'), findsOneWidget);
    expect(
      find.textContaining('Opened the dialer for 555-0100.'),
      findsOneWidget,
    );

    await _send(tester, 'call help');
    await _tapAndSettle(
      tester,
      find.byKey(const ValueKey('assistant_confirm_button')),
    );
    expect(dialer.dialed, ['555-0100', '+91 98765 43210']);
    expect(
      find.textContaining('Opened the dialer for +91 98765 43210.'),
      findsOneWidget,
    );

    await _send(tester, 'dial 555-0199');
    await _tapAndSettle(
      tester,
      find.byKey(const ValueKey('assistant_cancel_button')),
    );
    expect(dialer.dialed, ['555-0100', '+91 98765 43210']);
    expect(find.text('Cancelled. Nothing was changed.'), findsWidgets);
  });
}
