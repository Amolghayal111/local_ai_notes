import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/data/assistant/faq_repository.dart';
import 'package:local_ai_notes/domain/assistant/assistant_action.dart';
import 'package:local_ai_notes/domain/assistant/assistant_reply.dart';
import 'package:local_ai_notes/domain/assistant/faq_matcher.dart';
import 'package:local_ai_notes/domain/entities/note.dart';
import 'package:local_ai_notes/features/assistant/application/local_assistant_service.dart';

import '../../helpers/test_app.dart';

FaqMatcher _loadMatcher() {
  final source = File('assets/faq/faq_en.json').readAsStringSync();
  return FaqMatcher(parseFaqCatalog(source));
}

void main() {
  late TestHarness harness;
  late LocalAssistantService service;

  setUp(() {
    harness = createTestHarness();
    service = LocalAssistantService(
      repository: harness.repository,
      faqMatcher: _loadMatcher(),
    );
  });

  Future<Note> seedNote({required String title, String body = ''}) {
    return harness.repository.createNote(title: title, body: body);
  }

  group('LocalAssistantService FAQ and routing', () {
    test('answers bundled FAQ questions and falls back safely', () async {
      final privacy = await service.handle('Is my data private?');
      expect(privacy.kind, AssistantReplyKind.faq);
      expect(privacy.faqQuestion, 'Is my data private?');
      expect(privacy.text, contains("local storage on this device"));
      expect(privacy.action, isNull);
      expect(privacy.navigation, isNull);

      final backup = await service.handle('How do I back up my notes?');
      expect(backup.kind, AssistantReplyKind.faq);
      expect(backup.text, contains('Settings → Export notes'));

      final fallback = await service.handle('quantum flux capacitor');
      expect(fallback.kind, AssistantReplyKind.error);
      expect(fallback.text, contains("couldn't match"));
      expect(fallback.action, isNull);

      final explicitMiss = await service.handle('faq: quantum flux');
      expect(explicitMiss.kind, AssistantReplyKind.error);
      expect(explicitMiss.text, contains("couldn't find an offline guide"));
    });

    test(
      'bulk delete ask routes to the FAQ and never proposes an action',
      () async {
        for (final input in [
          'delete everything',
          'delete all my notes',
          'erase all data',
        ]) {
          final reply = await service.handle(input);
          expect(reply.kind, AssistantReplyKind.faq, reason: input);
          expect(reply.action, isNull, reason: input);
          expect(reply.text, contains('Settings → Delete all local data'));
        }
      },
    );

    test('greeting and help return plain guidance', () async {
      final greeting = await service.handle('hello');
      expect(greeting.kind, AssistantReplyKind.plain);
      expect(greeting.text, contains('offline assistant'));

      final help = await service.handle('help');
      expect(help.kind, AssistantReplyKind.plain);
      expect(help.text, contains('create note: <title>'));
      expect(help.text, contains('delete <note title>'));
      expect(help.text, contains('dial <number>'));
      expect(help.action, isNull);
    });

    test('blank input asks for a command or question', () async {
      final reply = await service.handle('   ');
      expect(reply.kind, AssistantReplyKind.error);
      expect(reply.text, contains('Type a command'));
    });
  });

  group('LocalAssistantService note actions', () {
    test(
      'create note proposes only and does not mutate until confirmed',
      () async {
        final reply = await service.handle('create note: Grocery list');
        expect(reply.kind, AssistantReplyKind.actionProposal);
        expect(reply.action!.type, AssistantActionType.createNote);
        expect(reply.action!.title, 'Grocery list');
        expect(reply.action!.requiresConfirmation, isTrue);
        expect(reply.action!.validated().title, 'Grocery list');
        expect(await harness.repository.watchNotes().first, isEmpty);

        final blank = await service.handle('create note:');
        expect(blank.kind, AssistantReplyKind.error);
        expect(blank.action, isNull);

        final tooLong = await service.handle(
          'create note: ${'x' * (AssistantAction.maxTitleLength + 1)}',
        );
        expect(tooLong.kind, AssistantReplyKind.error);
        expect(tooLong.action, isNull);
      },
    );

    test('search returns matching note cards with a safe query', () async {
      final doctor = await seedNote(title: 'Doctor visit', body: 'Checkup');
      final bills = await seedNote(
        title: 'Doctor bills',
        body: 'Insurance receipts',
      );
      await seedNote(title: 'Grocery list', body: 'Buy milk and eggs');

      final reply = await service.handle('search notes for doctor');
      expect(reply.kind, AssistantReplyKind.noteResults);
      expect(reply.text, contains('Found 2 notes for "doctor".'));
      expect(reply.highlightQuery, 'doctor');
      expect(reply.action, isNull);
      expect(reply.notes.map((entry) => entry.note.id).toSet(), {
        doctor.id,
        bills.id,
      });

      final none = await service.handle('search notes for zeppelin');
      expect(none.kind, AssistantReplyKind.plain);
      expect(none.text, contains('No notes matched "zeppelin".'));
      expect(none.notes, isEmpty);
      expect(none.highlightQuery, 'zeppelin');

      final emptyQuery = await service.handle('search notes for');
      expect(emptyQuery.kind, AssistantReplyKind.error);
      expect(emptyQuery.text, contains('What should I search for?'));

      final tooLong = await service.handle(
        'search notes for ${'a' * (AssistantAction.maxQueryLength + 1)}',
      );
      expect(tooLong.kind, AssistantReplyKind.error);
      expect(tooLong.text, contains('search is too long'));
    });

    test('search limits displayed results and reports the total', () async {
      for (var i = 0; i < 7; i += 1) {
        await seedNote(title: 'Project note $i', body: 'Shared project plan');
      }
      final reply = await service.handle('find notes for project');
      expect(reply.kind, AssistantReplyKind.noteResults);
      expect(reply.notes, hasLength(LocalAssistantService.maxResults));
      expect(reply.text, contains('Found 7 notes'));
      expect(reply.text, contains('Showing the first 5.'));
    });

    test('summarize returns an extractive summary and card', () async {
      final note = await seedNote(
        title: 'Doctor visit',
        body:
            'Annual checkup with Dr. Patel is on Friday. '
            'Bring your insurance card.\n'
            '[ ] Book blood test\n'
            'Insurance details are in the folder.',
      );

      final reply = await service.handle('summarize Doctor visit');
      expect(reply.kind, AssistantReplyKind.summary);
      expect(reply.action, isNull);
      expect(reply.text, contains('Quick summary of "Doctor visit"'));
      expect(reply.text, contains('Key points'));
      expect(reply.text, contains('Annual checkup with Dr. Patel'));
      expect(reply.text, contains('Action items'));
      expect(reply.text, contains('Book blood test'));
      expect(reply.text, contains('Keywords:'));
      expect(reply.notes.single.note.id, note.id);

      final empty = await seedNote(title: 'Empty note');
      final emptyReply = await service.handle('summarize Empty note');
      expect(emptyReply.kind, AssistantReplyKind.summary);
      expect(emptyReply.text, contains('does not have enough text'));
      expect(emptyReply.notes.single.note.id, empty.id);

      final missing = await service.handle('summarize Nonexistent');
      expect(missing.kind, AssistantReplyKind.error);
      expect(missing.text, contains('could not find an active note'));
    });

    test('open resolves one note, lists choices, and maps screens', () async {
      final doctor = await seedNote(title: 'Doctor visit');
      final single = await service.handle('open Doctor visit');
      expect(single.navigation, isA<OpenNoteNavigation>());
      expect((single.navigation! as OpenNoteNavigation).noteId, doctor.id);

      await seedNote(title: 'Grocery list');
      final emptyDefault = await service.handle('open note');
      expect(emptyDefault.kind, AssistantReplyKind.noteResults);
      expect(emptyDefault.notes, hasLength(2));
      expect(emptyDefault.text, contains('You have several notes'));

      await seedNote(title: 'Doctor bills');
      final ambiguous = await service.handle('open Doctor');
      expect(ambiguous.kind, AssistantReplyKind.noteResults);
      expect(ambiguous.notes, hasLength(2));
      expect(ambiguous.text, contains('several notes matching "Doctor"'));
      expect(ambiguous.action, isNull);
    });

    test('open screen maps every supported screen', () async {
      final notes = await service.handle('open notes');
      expect(notes.navigation, isA<OpenNotesTabNavigation>());
      final notesNav = notes.navigation! as OpenNotesTabNavigation;
      expect(notesNav.view, NotesView.active);
      expect(notesNav.query, '');

      final trash = await service.handle('open trash');
      expect(
        (trash.navigation! as OpenNotesTabNavigation).view,
        NotesView.trash,
      );
      final pinned = await service.handle('open pinned');
      expect(
        (pinned.navigation! as OpenNotesTabNavigation).view,
        NotesView.pinned,
      );
      final archived = await service.handle('open archived');
      expect(
        (archived.navigation! as OpenNotesTabNavigation).view,
        NotesView.archived,
      );

      final settings = await service.handle('open settings');
      expect(settings.navigation, isA<OpenSettingsNavigation>());
      expect(settings.text, 'Opening Settings.');

      final assistant = await service.handle('open assistant');
      expect(assistant.navigation, isA<OpenAssistantNavigation>());
      expect(assistant.text, contains('already in the Assistant'));
    });

    test('append, rename, and delete propose without changing notes', () async {
      final note = await seedNote(title: 'Grocery list', body: 'Milk');

      final append = await service.handle('add eggs to Grocery list');
      expect(append.kind, AssistantReplyKind.actionProposal);
      expect(append.action!.type, AssistantActionType.appendToNote);
      expect(append.action!.noteId, note.id);
      expect(append.action!.text, 'eggs');
      expect(append.action!.requiresConfirmation, isTrue);

      final rename = await service.handle(
        'rename Grocery list to Weekend shopping',
      );
      expect(rename.kind, AssistantReplyKind.actionProposal);
      expect(rename.action!.type, AssistantActionType.updateNote);
      expect(rename.action!.title, 'Weekend shopping');

      final delete = await service.handle('delete Grocery list');
      expect(delete.kind, AssistantReplyKind.actionProposal);
      expect(delete.action!.type, AssistantActionType.deleteNote);
      expect(delete.action!.isDestructive, isTrue);
      expect(delete.action!.requiresConfirmation, isTrue);

      final stored = await harness.repository.getNote(note.id);
      expect(stored!.title, 'Grocery list');
      expect(stored.body, 'Milk');
      expect(stored.isDeleted, isFalse);
    });

    test('ambiguous or missing targets do not create actions', () async {
      await seedNote(title: 'Grocery list');
      await seedNote(title: 'Grocery list two');

      final ambiguous = await service.handle('add eggs to Grocery');
      expect(ambiguous.kind, AssistantReplyKind.noteResults);
      expect(ambiguous.action, isNull);
      expect(ambiguous.notes, hasLength(2));

      final missing = await service.handle('delete Nonexistent');
      expect(missing.kind, AssistantReplyKind.error);
      expect(missing.action, isNull);
      expect(missing.text, contains('could not find an active note'));
    });

    test('no active notes gives a create hint for target commands', () async {
      final reply = await service.handle('summarize');
      expect(reply.kind, AssistantReplyKind.error);
      expect(reply.text, contains("don't have any active notes yet"));
      expect(reply.text, contains('create note: Grocery list'));
    });
  });

  group('LocalAssistantService dial', () {
    test('dial number proposes a confirmation-gated dial action', () async {
      final reply = await service.handle('dial 555-0100');
      expect(reply.kind, AssistantReplyKind.actionProposal);
      expect(reply.action!.type, AssistantActionType.dialPhone);
      expect(reply.action!.phoneNumber, '555-0100');
      expect(reply.action!.requiresConfirmation, isTrue);
      expect(reply.action!.isDestructive, isTrue);
      expect(reply.text, contains('555-0100'));
    });

    test('invalid phone number explains the valid format', () async {
      final reply = await service.handle('dial 12');
      expect(reply.kind, AssistantReplyKind.error);
      expect(reply.action, isNull);
      expect(reply.text, contains('does not look like a phone number'));
    });

    test('call help explains when no helpline is configured', () async {
      final reply = await service.handle('call help');
      expect(reply.kind, AssistantReplyKind.error);
      expect(reply.action, isNull);
      expect(reply.text, contains('No help phone line is configured'));
    });

    test('call help proposes the configured helpline', () async {
      final configured = LocalAssistantService(
        repository: harness.repository,
        faqMatcher: _loadMatcher(),
        helpPhoneNumber: ' +91 98765 43210 ',
      );
      final reply = await configured.handle('call help');
      expect(reply.kind, AssistantReplyKind.actionProposal);
      expect(reply.action!.type, AssistantActionType.dialPhone);
      expect(reply.action!.phoneNumber, '+91 98765 43210');
      expect(reply.text, contains('help line'));
      expect(reply.action!.requiresConfirmation, isTrue);
    });
  });
}
