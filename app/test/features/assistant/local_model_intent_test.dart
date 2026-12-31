import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/data/assistant/faq_repository.dart';
import 'package:local_ai_notes/domain/assistant/assistant_action.dart';
import 'package:local_ai_notes/domain/assistant/assistant_reply.dart';
import 'package:local_ai_notes/domain/assistant/faq_matcher.dart';
import 'package:local_ai_notes/features/assistant/application/local_assistant_service.dart';

import '../../helpers/local_model_fakes.dart';
import '../../helpers/test_app.dart';

FaqMatcher _loadMatcher() {
  final source = File('assets/faq/faq_en.json').readAsStringSync();
  return FaqMatcher(parseFaqCatalog(source));
}

void main() {
  late TestHarness harness;
  late FakeIntentModelService intent;

  LocalAssistantService buildService() => LocalAssistantService(
    repository: harness.repository,
    faqMatcher: _loadMatcher(),
    intentService: intent,
  );

  setUp(() {
    harness = createTestHarness();
    intent = FakeIntentModelService();
  });

  const unmatched = 'flux capacitor banana smoothie orbit';

  test('intent model create_note becomes a confirmation proposal', () async {
    intent.result = AssistantAction.createNote(
      title: 'Water plants',
      body: 'Tomorrow morning',
      tags: const ['home'],
    );

    final reply = await buildService().handle(unmatched);

    expect(intent.calls, 1);
    expect(reply.kind, AssistantReplyKind.actionProposal);
    expect(reply.action?.type, AssistantActionType.createNote);
    expect(reply.action?.title, 'Water plants');
    expect(reply.text, contains('confirm'));
  });

  test('intent model search_notes runs immediately like a command', () async {
    await harness.repository.createNote(
      title: 'Doctor visit',
      body: 'Bring insurance card',
    );
    intent.result = AssistantAction.searchNotes(query: 'insurance');

    final reply = await buildService().handle(unmatched);

    expect(reply.kind, AssistantReplyKind.noteResults);
    expect(reply.notes.map((n) => n.note.title), contains('Doctor visit'));
  });

  test(
    'intent model dial_phone becomes a confirm-before-dial proposal',
    () async {
      intent.result = AssistantAction.dialPhone(phoneNumber: '+91 98765 43210');

      final reply = await buildService().handle(unmatched);

      expect(reply.kind, AssistantReplyKind.actionProposal);
      expect(reply.action?.type, AssistantActionType.dialPhone);
    },
  );

  test('id-bearing intent actions are ignored and fall back safely', () async {
    intent.result = AssistantAction.deleteNote(noteId: 'some-note-id');

    final reply = await buildService().handle(unmatched);

    expect(reply.kind, AssistantReplyKind.error);
    expect(reply.action, isNull);
    expect(reply.text, contains("couldn't match"));
  });

  test('intent model failure falls back to the deterministic error', () async {
    intent.error = StateError('engine exploded');

    final reply = await buildService().handle(unmatched);

    expect(reply.kind, AssistantReplyKind.error);
    expect(reply.text, contains("couldn't match"));
  });

  test('no proposal from the model also falls back', () async {
    intent.result = null;

    final reply = await buildService().handle(unmatched);

    expect(intent.calls, 1);
    expect(reply.kind, AssistantReplyKind.error);
  });

  test('rules and FAQ take precedence over the intent model', () async {
    intent.result = AssistantAction.createNote(title: 'Should not appear');

    final help = await buildService().handle('help');
    expect(help.kind, AssistantReplyKind.plain);
    expect(intent.calls, 0);

    final faq = await buildService().handle('Is my data private?');
    expect(faq.kind, AssistantReplyKind.faq);
    expect(intent.calls, 0);
  });

  test(
    'semantic FAQ backstop matches a typo question without a model',
    () async {
      final reply = await buildService().handle('How do I bakup my notes?');

      expect(reply.kind, AssistantReplyKind.faq);
      expect(reply.faqQuestion, contains('back up'));
      expect(intent.calls, 0);
    },
  );

  test('model summary is used for summarize commands when installed', () async {
    intent.summarizeResult =
        '- Annual checkup is on Friday\nAction items: Book blood test';
    await harness.repository.createNote(
      title: 'Doctor visit',
      body: 'Annual checkup is on Friday. Book blood test today.',
    );

    final reply = await buildService().handle('summarize Doctor visit');

    expect(intent.summarizeCalls, 1);
    expect(reply.kind, AssistantReplyKind.summary);
    expect(reply.text, contains('AI summary of "Doctor visit"'));
    expect(reply.text, contains('Annual checkup is on Friday'));
  });

  test(
    'model summarize failure falls back to the extractive summary',
    () async {
      intent.summarizeError = StateError('engine busy');
      await harness.repository.createNote(
        title: 'Doctor visit',
        body:
            'Annual checkup with Dr. Patel is on Friday. Bring insurance card.',
      );

      final reply = await buildService().handle('summarize Doctor visit');

      expect(reply.kind, AssistantReplyKind.summary);
      expect(reply.text, contains('Quick summary of "Doctor visit"'));
      expect(reply.text, contains('Annual checkup'));
    },
  );

  test('intent summarize_note action resolves its query to a note', () async {
    intent.result = AssistantAction.summarizeNote(noteId: 'insurance');
    intent.summarizeResult = '- Bring the insurance card';
    await harness.repository.createNote(
      title: 'Doctor visit',
      body: 'Bring your insurance card and reports.',
    );

    final reply = await buildService().handle(unmatched);

    expect(reply.kind, AssistantReplyKind.summary);
    expect(intent.summarizeCalls, 1);
    expect(reply.text, contains('Bring the insurance card'));
  });

  test(
    'semantic note lookup finds a note despite a typo in the query',
    () async {
      final saved = await harness.repository.createNote(
        title: 'Doctor visit',
        body: 'Bring insurance card and reports',
      );
      await harness.repository.createNote(
        title: 'Grocery list',
        body: 'Milk eggs bread',
      );

      final reply = await buildService().handle('open insurence card note');

      final openedId = switch (reply.navigation) {
        OpenNoteNavigation(:final noteId) => noteId,
        _ => null,
      };
      final found =
          reply.text.contains('Doctor visit') && openedId == saved.id ||
          reply.notes.any((n) => n.note.id == saved.id);
      expect(found, isTrue, reason: 'typo query still resolves to the note');
    },
  );
}
