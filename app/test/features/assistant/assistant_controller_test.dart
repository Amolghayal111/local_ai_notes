import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/core/config/app_config.dart';
import 'package:local_ai_notes/core/config/feature_flags.dart';
import 'package:local_ai_notes/core/logging/app_logger.dart';
import 'package:local_ai_notes/core/providers/app_providers.dart';
import 'package:local_ai_notes/core/services/phone_dialer.dart';
import 'package:local_ai_notes/data/assistant/faq_repository.dart';
import 'package:local_ai_notes/data/providers/notes_providers.dart';
import 'package:local_ai_notes/domain/assistant/assistant_action.dart';
import 'package:local_ai_notes/domain/assistant/assistant_reply.dart';
import 'package:local_ai_notes/domain/assistant/faq_item.dart';
import 'package:local_ai_notes/domain/assistant/faq_matcher.dart';
import 'package:local_ai_notes/domain/entities/note.dart';
import 'package:local_ai_notes/features/assistant/application/assistant_controller.dart';
import 'package:local_ai_notes/features/assistant/application/assistant_providers.dart';
import 'package:local_ai_notes/features/assistant/application/assistant_state.dart';
import 'package:local_ai_notes/features/assistant/application/local_assistant_service.dart';

import '../../helpers/test_app.dart';

const Set<String> _allowedLogKeys = {
  'environment',
  'route',
  'screen',
  'feature',
  'mode',
  'status',
  'phase',
  'count',
  'duration_ms',
};

List<FaqItem> _faqItems() {
  final source = File('assets/faq/faq_en.json').readAsStringSync();
  return parseFaqCatalog(source);
}

FaqMatcher _matcher() => FaqMatcher(_faqItems());

class _StaticFaqRepository implements FaqRepository {
  _StaticFaqRepository(this.items);

  final List<FaqItem> items;

  @override
  Future<List<FaqItem>> load() async => items;
}

/// Test double that bypasses the service's own validation so the controller's
/// pre-execution schema re-check can be exercised.
class _InvalidActionService extends LocalAssistantService {
  _InvalidActionService({required super.repository, required super.faqMatcher});

  @override
  Future<AssistantReply> handle(String input) async {
    return AssistantReply(
      text: 'Invalid proposal for testing.',
      kind: AssistantReplyKind.actionProposal,
      action: AssistantAction.createNote(title: ''),
    );
  }
}

ProviderContainer _makeContainer(
  TestHarness harness, {
  List<LogRecord>? logs,
  AppConfig? config,
  PhoneDialer? dialer,
  LocalAssistantService? service,
}) {
  final container = ProviderContainer(
    overrides: [
      appConfigProvider.overrideWithValue(
        config ??
            const AppConfig(
              environment: AppEnvironment.dev,
              features: FeatureFlags.disabled,
            ),
      ),
      appLoggerProvider.overrideWithValue(
        AppLogger(name: 'test', sink: logs?.add),
      ),
      notesRepositoryProvider.overrideWith((ref) async => harness.repository),
      faqRepositoryProvider.overrideWithValue(
        _StaticFaqRepository(_faqItems()),
      ),
      if (dialer != null) phoneDialerProvider.overrideWithValue(dialer),
      if (service != null)
        localAssistantServiceProvider.overrideWith((ref) async => service),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

AssistantController _controller(ProviderContainer container) {
  return container.read(assistantControllerProvider.notifier);
}

AssistantState _state(ProviderContainer container) {
  return container.read(assistantControllerProvider);
}

Future<AssistantMessage> _send(ProviderContainer container, String text) async {
  await _controller(container).send(text);
  return _state(container).messages.last;
}

void _expectNoSensitiveLogData(List<LogRecord> logs, List<String> secrets) {
  for (final record in logs) {
    expect(record.data.keys, everyElement(isIn(_allowedLogKeys)));
    for (final secret in secrets) {
      expect(record.event, isNot(contains(secret)));
      expect(record.errorType ?? '', isNot(contains(secret)));
      for (final value in record.data.values) {
        expect('$value', isNot(contains(secret)));
      }
    }
  }
}

void main() {
  late TestHarness harness;

  setUp(() {
    harness = createTestHarness();
  });

  test(
    'create note waits for confirmation, then saves and logs safely',
    () async {
      final logs = <LogRecord>[];
      final container = _makeContainer(harness, logs: logs);
      final controller = _controller(container);

      final proposal = await _send(container, 'create note: Secret Project');
      expect(proposal.action!.type, AssistantActionType.createNote);
      expect(proposal.actionStatus, AssistantActionStatus.pending);
      expect(proposal.hasPendingAction, isTrue);
      expect(await harness.repository.watchNotes().first, isEmpty);
      expect(_state(container).busy, isFalse);

      await controller.confirmAction(proposal.id);
      final state = _state(container);
      expect(state.busy, isFalse);
      expect(
        state.messages
            .singleWhere((message) => message.id == proposal.id)
            .actionStatus,
        AssistantActionStatus.confirmed,
      );
      final reply = state.messages.last;
      expect(reply.text, 'Created note "Secret Project".');
      expect(reply.notes.single.note.title, 'Secret Project');
      expect(reply.kind, AssistantReplyKind.noteResults);

      final active = await harness.repository.watchNotes().first;
      expect(active, hasLength(1));
      expect(active.single.note.title, 'Secret Project');

      final events = logs.map((record) => record.event).toList();
      expect(
        events,
        containsAll([
          'assistant.message_handled',
          'assistant.action_proposed',
          'assistant.action_confirmed',
        ]),
      );
      _expectNoSensitiveLogData(logs, ['Secret Project', 'create note']);
      expect(logs.where((record) => record.errorType != null), isEmpty);
    },
  );

  test('cancelling leaves notes untouched; a new message supersedes pending actions', () async {
    final logs = <LogRecord>[];
    final container = _makeContainer(harness, logs: logs);
    final controller = _controller(container);

    final first = await _send(container, 'create note: Never created');
    controller.cancelAction(first.id);
    var state = _state(container);
    expect(
      state.messages
          .singleWhere((message) => message.id == first.id)
          .actionStatus,
      AssistantActionStatus.cancelled,
    );
    expect(state.messages.last.text, 'Cancelled. Nothing was changed.');
    expect(state.messages.any((message) => message.hasPendingAction), isFalse);
    expect(await harness.repository.watchNotes().first, isEmpty);
    expect(logs.last.event, 'assistant.action_cancelled');
    expect(logs.last.data, {'mode': 'create_note', 'status': 'cancelled'});

    final second = await _send(container, 'delete everything');
    expect(second.kind, AssistantReplyKind.faq);
    expect(second.action, isNull);
    final third = await _send(container, 'create note: Still not created');
    await _send(container, 'help');
    state = _state(container);
    expect(
      state.messages
          .singleWhere((message) => message.id == third.id)
          .actionStatus,
      AssistantActionStatus.cancelled,
    );
    expect(state.messages.any((message) => message.hasPendingAction), isFalse);
    expect(await harness.repository.watchNotes().first, isEmpty);
    expect(
      logs.where((record) => record.data['status'] == 'superseded'),
      isNotEmpty,
    );
    _expectNoSensitiveLogData(logs, ['Never created', 'Still not created']);
  });

  test(
    'search, summarize, and open commands return replies and navigation',
    () async {
      final doctor = await harness.repository.createNote(
        title: 'Doctor visit',
        body: 'Annual checkup on Friday. Bring insurance card.',
      );
      final grocery = await harness.repository.createNote(
        title: 'Grocery list',
        body: 'Milk and eggs',
      );
      final logs = <LogRecord>[];
      final container = _makeContainer(harness, logs: logs);

      final search = await _controller(container)
          .send('search notes for doctor');
      expect(search, isNull);
      final searchReply = _state(container).messages.last;
      expect(searchReply.kind, AssistantReplyKind.noteResults);
      expect(searchReply.notes.single.note.id, doctor.id);
      expect(searchReply.highlightQuery, 'doctor');
      expect(searchReply.action, isNull);

      final summarize = await _controller(container)
          .send('summarize Doctor visit');
      expect(summarize, isNull);
      final summaryReply = _state(container).messages.last;
      expect(summaryReply.kind, AssistantReplyKind.summary);
      expect(summaryReply.text, contains('Annual checkup on Friday.'));
      expect(summaryReply.notes.single.note.id, doctor.id);
      final storedDoctor = await harness.repository.getNote(doctor.id);
      expect(
        storedDoctor!.body,
        'Annual checkup on Friday. Bring insurance card.',
      );

      final openNote = await _controller(container).send('open Doctor visit');
      expect(openNote, isA<OpenNoteNavigation>());
      expect((openNote! as OpenNoteNavigation).noteId, doctor.id);

      final openGrocery = await _controller(container)
          .send('open Grocery list');
      expect((openGrocery! as OpenNoteNavigation).noteId, grocery.id);

      final openSettings = await _controller(container).send('open settings');
      expect(openSettings, isA<OpenSettingsNavigation>());

      final openTrash = await _controller(container).send('open trash');
      expect(openTrash, isA<OpenNotesTabNavigation>());
      expect((openTrash! as OpenNotesTabNavigation).view, NotesView.trash);

      final faq = await _controller(container).send('Is my data private?');
      expect(faq, isNull);
      expect(_state(container).messages.last.kind, AssistantReplyKind.faq);
      _expectNoSensitiveLogData(logs, [
        'Doctor visit',
        'Grocery list',
        'insurance',
        'doctor',
      ]);
    },
  );

  test(
    'append, rename, delete, and undo execute only after confirmation',
    () async {
      final note = await harness.repository.createNote(
        title: 'Grocery list',
        body: 'Milk',
      );
      final logs = <LogRecord>[];
      final container = _makeContainer(harness, logs: logs);
      final controller = _controller(container);

      final append = await _send(container, 'add eggs to Grocery list');
      expect(append.action!.type, AssistantActionType.appendToNote);
      expect((await harness.repository.getNote(note.id))!.body, 'Milk');
      await controller.confirmAction(append.id);
      expect((await harness.repository.getNote(note.id))!.body, 'Milk\n\neggs');
      expect(
        _state(container).messages.last.text,
        'Added that text to "Grocery list".',
      );

      final rename = await _send(
        container,
        'rename Grocery list to Weekend shopping',
      );
      await controller.confirmAction(rename.id);
      expect(
        (await harness.repository.getNote(note.id))!.title,
        'Weekend shopping',
      );
      expect(
        _state(container).messages.last.text,
        'Renamed the note to "Weekend shopping".',
      );

      final empty = await harness.repository.createNote(title: 'Empty note');
      final appendEmpty = await _send(
        container,
        'add first line to Empty note',
      );
      await controller.confirmAction(appendEmpty.id);
      expect((await harness.repository.getNote(empty.id))!.body, 'first line');

      final delete = await _send(container, 'delete Weekend shopping');
      expect(delete.action!.type, AssistantActionType.deleteNote);
      expect(delete.action!.isDestructive, isTrue);
      expect((await harness.repository.getNote(note.id))!.isDeleted, isFalse);
      await controller.confirmAction(delete.id);

      var state = _state(container);
      expect(
        state.messages
            .singleWhere((message) => message.id == delete.id)
            .actionStatus,
        AssistantActionStatus.confirmed,
      );
      expect(state.lastUndo, isNotNull);
      expect(state.lastUndo!.noteId, note.id);
      expect(state.lastUndo!.title, 'Weekend shopping');
      expect(
        state.messages.last.text,
        'Moved "Weekend shopping" to Trash. You can undo this right away.',
      );
      expect((await harness.repository.getNote(note.id))!.isDeleted, isTrue);
      expect(
        (await harness.repository.watchNotes().first)
            .map((entry) => entry.note.id)
            .toSet(),
        {empty.id},
      );

      await controller.undoLastDelete();
      state = _state(container);
      expect(state.lastUndo, isNull);
      expect((await harness.repository.getNote(note.id))!.isDeleted, isFalse);
      expect(state.messages.last.text, 'Restored "Weekend shopping".');
      expect(
        (await harness.repository.watchNotes().first)
            .map((entry) => entry.note.id)
            .toSet(),
        {note.id, empty.id},
      );

      final events = logs.map((record) => record.event).toList();
      expect(events, contains('assistant.undo'));
      expect(
        events.where((event) => event == 'assistant.action_confirmed').length,
        4,
      );
      _expectNoSensitiveLogData(logs, [
        'Grocery list',
        'Weekend shopping',
        'eggs',
        'Old bill',
      ]);
    },
  );

  test('cancelling delete keeps the note active and sets no undo', () async {
    final note = await harness.repository.createNote(
      title: 'Old bill',
      body: 'Pay by Friday',
    );
    final logs = <LogRecord>[];
    final container = _makeContainer(harness, logs: logs);
    final controller = _controller(container);

    final proposal = await _send(container, 'delete Old bill');
    controller.cancelAction(proposal.id);

    final state = _state(container);
    expect(
      state.messages
          .singleWhere((message) => message.id == proposal.id)
          .actionStatus,
      AssistantActionStatus.cancelled,
    );
    expect(state.lastUndo, isNull);
    expect((await harness.repository.getNote(note.id))!.isDeleted, isFalse);
    expect(await harness.repository.watchNotes().first, hasLength(1));
    expect(logs.last.event, 'assistant.action_cancelled');
    _expectNoSensitiveLogData(logs, ['Old bill', 'Pay by Friday']);
  });

  test('failed delete on a stale target does not set undo', () async {
    final note = await harness.repository.createNote(title: 'Old bill');
    final container = _makeContainer(harness);
    final controller = _controller(container);

    final proposal = await _send(container, 'delete Old bill');
    await harness.repository.softDeleteNote(note.id);
    await controller.confirmAction(proposal.id);

    final state = _state(container);
    expect(
      state.messages
          .singleWhere((message) => message.id == proposal.id)
          .actionStatus,
      AssistantActionStatus.failed,
    );
    expect(state.lastUndo, isNull);
    expect(state.messages.last.kind, AssistantReplyKind.error);
    expect(
      state.messages.last.text,
      'That note is no longer active. Nothing was changed.',
    );
  });

  test('dial requires confirmation, supports configured help line, and handles failures', () async {
    final fakeDialer = FakePhoneDialer();
    final logs = <LogRecord>[];
    final container = _makeContainer(
      harness,
      logs: logs,
      dialer: fakeDialer,
      config: const AppConfig(
        environment: AppEnvironment.dev,
        features: FeatureFlags.disabled,
        helpPhoneNumber: '+91 98765 43210',
      ),
    );
    final controller = _controller(container);

    final dial = await _send(container, 'dial 555-0100');
    expect(dial.action!.type, AssistantActionType.dialPhone);
    expect(dial.action!.isDestructive, isTrue);
    expect(fakeDialer.dialed, isEmpty);
    await controller.confirmAction(dial.id);
    expect(fakeDialer.dialed, ['555-0100']);
    expect(
      _state(container).messages.last.text,
      'Opened the dialer for 555-0100. Press call there to start the call.',
    );

    final help = await _send(container, 'call help');
    expect(help.action!.phoneNumber, '+91 98765 43210');
    await controller.confirmAction(help.id);
    expect(fakeDialer.dialed, ['555-0100', '+91 98765 43210']);

    final cancelled = await _send(container, 'dial 555-0199');
    controller.cancelAction(cancelled.id);
    expect(fakeDialer.dialed, ['555-0100', '+91 98765 43210']);
    expect(
      _state(container).messages.last.text,
      'Cancelled. Nothing was changed.',
    );

    fakeDialer.result = false;
    final failed = await _send(container, 'dial 555-0188');
    await controller.confirmAction(failed.id);
    final state = _state(container);
    expect(
      state.messages
          .singleWhere((message) => message.id == failed.id)
          .actionStatus,
      AssistantActionStatus.failed,
    );
    expect(state.messages.last.kind, AssistantReplyKind.error);
    expect(state.messages.last.text, contains("couldn't open the dialer"));
    expect(
      logs.where((record) => record.event == 'assistant.action_failed'),
      hasLength(1),
    );
    _expectNoSensitiveLogData(logs, ['555-0100', '555-0188', '98765']);
  });

  test('invalid actions are rejected again before execution', () async {
    final logs = <LogRecord>[];
    final invalidService = _InvalidActionService(
      repository: harness.repository,
      faqMatcher: _matcher(),
    );
    final container = _makeContainer(
      harness,
      logs: logs,
      service: invalidService,
    );
    final controller = _controller(container);

    final proposal = await _send(container, 'create note: anything');
    expect(proposal.actionStatus, AssistantActionStatus.pending);
    await controller.confirmAction(proposal.id);

    final state = _state(container);
    expect(
      state.messages
          .singleWhere((message) => message.id == proposal.id)
          .actionStatus,
      AssistantActionStatus.failed,
    );
    expect(state.messages.last.kind, AssistantReplyKind.error);
    expect(state.messages.last.text, contains('did not pass validation'));
    expect(await harness.repository.watchNotes().first, isEmpty);
    expect(
      logs.where((record) => record.event == 'assistant.action_failed'),
      hasLength(1),
    );
    expect(logs.last.errorType, 'ActionSchemaException');
    _expectNoSensitiveLogData(logs, ['anything', 'Invalid proposal']);
  });
}
