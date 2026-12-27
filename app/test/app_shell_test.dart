import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/core/config/feature_flags.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/test_app.dart';
import 'helpers/voice_fakes.dart';

void main() {
  testWidgets('notes home shows brand, offline status, and empty state', (
    tester,
  ) async {
    await pumpTestApp(tester);

    expect(find.text('Local AI Notes'), findsOneWidget);
    expect(find.text('Works offline'), findsOneWidget);
    expect(find.text('Private by default'), findsOneWidget);
    expect(find.text('A quiet place for your thoughts'), findsOneWidget);
    expect(find.byKey(const ValueKey('new_note_fab')), findsOneWidget);
    expect(find.byKey(const ValueKey('notes_search_field')), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('new note editor autosaves and the note opens from the list', (
    tester,
  ) async {
    final harness = await pumpTestApp(tester);

    await tester.tap(find.byKey(const ValueKey('new_note_fab')));
    await tester.pumpAndSettle();

    expect(find.text('New note'), findsOneWidget);
    expect(find.byKey(const ValueKey('note_title_field')), findsOneWidget);
    expect(find.byKey(const ValueKey('note_body_field')), findsOneWidget);
    expect(find.byKey(const ValueKey('note_tags_field')), findsOneWidget);
    expect(
      find.text('Autosave is on. This note stays on this device.'),
      findsOneWidget,
    );
    expect(find.text('Draft not saved yet'), findsOneWidget);

    final saveButton = tester.widget<FilledButton>(
      find.byKey(const ValueKey('editor_save_button')),
    );
    expect(saveButton.onPressed, isNotNull);

    await tester.enterText(
      find.byKey(const ValueKey('note_title_field')),
      'Doctor visit',
    );
    await tester.enterText(
      find.byKey(const ValueKey('note_body_field')),
      'Annual checkup with Dr. Patel',
    );
    await tester.enterText(
      find.byKey(const ValueKey('note_tags_field')),
      'Health, checkup',
    );
    await tester.pump();
    expect(find.text('Unsaved changes'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);

    // The repository received the autosaved note.
    final saved = await harness.repository.watchNotes().first;
    expect(saved, hasLength(1));
    expect(saved.single.note.title, 'Doctor visit');
    expect(saved.single.note.body, 'Annual checkup with Dr. Patel');
    expect(saved.single.tags.map((tag) => tag.name), ['checkup', 'health']);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Doctor visit'), findsOneWidget);
    expect(find.text('Annual checkup with Dr. Patel'), findsOneWidget);
    // Once as the card tag, once as the tag filter chip.
    expect(find.text('#health'), findsWidgets);
    expect(find.text('A quiet place for your thoughts'), findsNothing);

    // Reopening the card loads the saved note into the editor.
    await tester.tap(find.text('Doctor visit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit note'), findsOneWidget);
    final titleField = tester.widget<TextField>(
      find.byKey(const ValueKey('note_title_field')),
    );
    final bodyField = tester.widget<TextField>(
      find.byKey(const ValueKey('note_body_field')),
    );
    expect(titleField.controller!.text, 'Doctor visit');
    expect(bodyField.controller!.text, 'Annual checkup with Dr. Patel');

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Doctor visit'), findsOneWidget);
  });

  testWidgets('bottom navigation reaches assistant and settings shells', (
    tester,
  ) async {
    await pumpTestApp(tester);

    await tester.tap(find.text('Assistant'));
    await tester.pumpAndSettle();
    expect(find.text('On-device rules + offline FAQ'), findsOneWidget);
    expect(find.byKey(const ValueKey('assistant_input_field')), findsOneWidget);
    expect(find.byKey(const ValueKey('assistant_send_button')), findsOneWidget);
    expect(
      find.textContaining('your notes stay on this device'),
      findsOneWidget,
    );

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('AI mode'), findsOneWidget);
    expect(find.text('Cloud AI'), findsOneWidget);
    expect(find.textContaining('Off in this build'), findsWidgets);

    final voiceSwitch = tester.widget<SwitchListTile>(
      find.byKey(const ValueKey('voice_input_switch')),
    );
    expect(voiceSwitch.onChanged, isNull);

    await tester.scrollUntilVisible(
      find.text('Version 1.0.0 • Local-first'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Version 1.0.0 • Local-first'), findsOneWidget);

    await tester.tap(find.text('Notes'));
    await tester.pumpAndSettle();
    expect(find.text('A quiet place for your thoughts'), findsOneWidget);
  });

  testWidgets('default feature flags show Voice and unlock the model manager', (
    tester,
  ) async {
    final store = FakeVoiceModelStore();
    await pumpTestApp(
      tester,
      features: const FeatureFlags(),
      modelStore: store,
    );

    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.text('Voice'), findsOneWidget);

    await tester.tap(find.text('Voice'));
    await tester.pumpAndSettle();
    expect(find.text('No speech model yet'), findsOneWidget);
    expect(find.text('Voice input is off'), findsNothing);
    expect(store.downloadRequests, isEmpty);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    final voiceSwitch = tester.widget<SwitchListTile>(
      find.byKey(const ValueKey('voice_input_switch')),
    );
    expect(voiceSwitch.value, isTrue);
    expect(voiceSwitch.onChanged, isNotNull);

    final modelsTile = find.byKey(const ValueKey('on_device_models_tile'));
    await tester.scrollUntilVisible(
      modelsTile,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('Soon'), findsNothing);
    await tester.tap(modelsTile);
    await tester.pumpAndSettle();
    expect(find.text('On-device models'), findsOneWidget);
    expect(store.downloadRequests, isEmpty);
  });

  testWidgets('feature flags unlock gated settings controls', (tester) async {
    await pumpTestApp(
      tester,
      features: const FeatureFlags(voice: true, cloudAi: true),
    );

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Allowed for selected text only'),
      findsOneWidget,
    );

    final voiceSwitchFinder = find.byKey(const ValueKey('voice_input_switch'));
    final voiceSwitch = tester.widget<SwitchListTile>(voiceSwitchFinder);
    expect(voiceSwitch.onChanged, isNotNull);
    expect(voiceSwitch.value, isTrue);

    await tester.tap(voiceSwitchFinder);
    await tester.pumpAndSettle();

    final updated = tester.widget<SwitchListTile>(voiceSwitchFinder);
    expect(updated.value, isFalse);
  });
}
