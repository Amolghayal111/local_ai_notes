import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/app_providers.dart';
import '../../../data/providers/notes_providers.dart';
import '../../../domain/assistant/assistant_action.dart';
import '../../../domain/assistant/assistant_reply.dart';
import '../../../domain/entities/note.dart';
import 'assistant_providers.dart';
import 'assistant_state.dart';

/// Chat state and confirmed actions for the Assistant tab.
final assistantControllerProvider =
    NotifierProvider<AssistantController, AssistantState>(
      AssistantController.new,
    );

/// Owns the assistant conversation and executes confirmed actions.
///
/// - Incoming text is routed by [LocalAssistantService] (rules -> FAQ ->
///   fallback) and never mutates notes directly.
/// - Only actions returned as proposals can be confirmed. Before execution the
///   action is serialized and re-validated with [AssistantAction.fromJson].
/// - Confirmed deletes can be undone right away.
/// - Logs contain only mode/status metadata: never note text, titles, tags,
///   phone numbers, queries, or IDs.
class AssistantController extends Notifier<AssistantState> {
  int _nextId = 0;

  @override
  AssistantState build() => AssistantState.initial;

  String _newId(String prefix) => '${prefix}_${++_nextId}';

  /// Handles one user message. Returns navigation the UI should perform, if
  /// any. Any earlier pending proposal is cancelled first (one at a time).
  Future<AssistantNavigation?> send(String rawInput) async {
    final input = rawInput.trim();
    if (input.isEmpty || state.busy) {
      return null;
    }
    final logger = ref.read(appLoggerProvider);

    final messages = <AssistantMessage>[];
    for (final message in state.messages) {
      if (message.hasPendingAction) {
        messages.add(message.withActionStatus(AssistantActionStatus.cancelled));
        logger.info('assistant.action_cancelled', {
          'mode': message.action!.type.wireName,
          'status': 'superseded',
        });
      } else {
        messages.add(message);
      }
    }
    messages.add(AssistantMessage.user(id: _newId('user'), text: input));
    state = state.copyWith(messages: List.unmodifiable(messages), busy: true);

    try {
      final service = await ref.read(localAssistantServiceProvider.future);
      final reply = await service.handle(input);
      final replyMessage = AssistantMessage.fromReply(
        id: _newId('assistant'),
        reply: reply,
      );
      state = state.copyWith(
        messages: List.unmodifiable([...state.messages, replyMessage]),
        busy: false,
      );
      logger.info('assistant.message_handled', {
        'mode': reply.kind.name,
        'status': reply.kind == AssistantReplyKind.error ? 'unmatched' : 'ok',
      });
      final action = replyMessage.action;
      if (action != null) {
        logger.info('assistant.action_proposed', {
          'mode': action.type.wireName,
          'status': 'pending',
        });
      }
      return reply.navigation;
    } catch (error, stackTrace) {
      logger.error('assistant.handle_failed', error, stackTrace);
      state = state.copyWith(
        messages: List.unmodifiable([
          ...state.messages,
          AssistantMessage.assistant(
            id: _newId('assistant'),
            text: 'Something went wrong while handling that. Please try again.',
            kind: AssistantReplyKind.error,
          ),
        ]),
        busy: false,
      );
      return null;
    }
  }

  /// Executes a pending proposal after the user confirms it.
  Future<void> confirmAction(String messageId) async {
    if (state.busy) {
      return;
    }
    final index = state.messages.indexWhere(
      (message) => message.id == messageId,
    );
    if (index < 0) {
      return;
    }
    final message = state.messages[index];
    final proposed = message.action;
    if (proposed == null || !message.hasPendingAction) {
      return;
    }
    final logger = ref.read(appLoggerProvider);

    final AssistantAction validated;
    try {
      // Re-validate the strict schema right before execution.
      validated = proposed.validated();
    } catch (error, stackTrace) {
      logger.error(
        'assistant.action_failed',
        error,
        stackTrace,
        data: {'mode': proposed.type.wireName, 'status': 'failed'},
      );
      _appendAfterStatus(
        messageId,
        AssistantActionStatus.failed,
        AssistantMessage.assistant(
          id: _newId('assistant'),
          text:
              'That action did not pass validation, so I did not run it. '
              'Nothing was changed.',
          kind: AssistantReplyKind.error,
        ),
      );
      return;
    }

    state = state.copyWith(
      messages: List.unmodifiable(
        _withStatus(state.messages, messageId, AssistantActionStatus.working),
      ),
      busy: true,
    );

    try {
      final outcome = await _execute(validated);
      final updatedMessages = <AssistantMessage>[
        ..._withStatus(
          state.messages,
          messageId,
          AssistantActionStatus.confirmed,
        ),
        AssistantMessage.assistant(
          id: _newId('assistant'),
          text: outcome.text,
          kind: outcome.notes.isEmpty
              ? AssistantReplyKind.plain
              : AssistantReplyKind.noteResults,
          notes: outcome.notes,
        ),
      ];
      state = state.copyWith(
        messages: List.unmodifiable(updatedMessages),
        busy: false,
        lastUndo: outcome.undo ?? state.lastUndo,
      );
      logger.info('assistant.action_confirmed', {
        'mode': validated.type.wireName,
        'status': 'ok',
      });
    } catch (error, stackTrace) {
      logger.error(
        'assistant.action_failed',
        error,
        stackTrace,
        data: {'mode': validated.type.wireName, 'status': 'failed'},
      );
      final text = error is AssistantActionUnavailable
          ? error.message
          : "Something went wrong, so I didn't finish that action. "
                'Nothing else was changed.';
      _appendAfterStatus(
        messageId,
        AssistantActionStatus.failed,
        AssistantMessage.assistant(
          id: _newId('assistant'),
          text: text,
          kind: AssistantReplyKind.error,
        ),
      );
    }
  }

  /// Cancels a pending proposal without executing it.
  void cancelAction(String messageId) {
    if (state.busy) {
      return;
    }
    final index = state.messages.indexWhere(
      (message) => message.id == messageId,
    );
    if (index < 0) {
      return;
    }
    final message = state.messages[index];
    final action = message.action;
    if (action == null || !message.hasPendingAction) {
      return;
    }
    _appendAfterStatus(
      messageId,
      AssistantActionStatus.cancelled,
      AssistantMessage.assistant(
        id: _newId('assistant'),
        text: 'Cancelled. Nothing was changed.',
      ),
    );
    ref.read(appLoggerProvider).info('assistant.action_cancelled', {
      'mode': action.type.wireName,
      'status': 'cancelled',
    });
  }

  /// Restores the note moved to Trash by the most recent confirmed delete.
  Future<void> undoLastDelete() async {
    final undo = state.lastUndo;
    if (undo == null || state.busy) {
      return;
    }
    final logger = ref.read(appLoggerProvider);
    state = state.copyWith(busy: true);
    try {
      final repository = await ref.read(notesRepositoryProvider.future);
      await repository.restoreNote(undo.noteId);
      state = state.copyWith(
        messages: List.unmodifiable([
          ...state.messages,
          AssistantMessage.assistant(
            id: _newId('assistant'),
            text: 'Restored "${undo.title}".',
          ),
        ]),
        busy: false,
        lastUndo: null,
      );
      logger.info('assistant.undo', {'mode': 'delete', 'status': 'ok'});
    } catch (error, stackTrace) {
      logger.error(
        'assistant.undo_failed',
        error,
        stackTrace,
        data: {'mode': 'delete'},
      );
      state = state.copyWith(
        messages: List.unmodifiable([
          ...state.messages,
          AssistantMessage.assistant(
            id: _newId('assistant'),
            text:
                "I couldn't undo that delete. You can restore the note from "
                'Trash in Notes.',
            kind: AssistantReplyKind.error,
          ),
        ]),
        busy: false,
      );
    }
  }

  void _appendAfterStatus(
    String messageId,
    AssistantActionStatus status,
    AssistantMessage reply,
  ) {
    state = state.copyWith(
      messages: List.unmodifiable([
        ..._withStatus(state.messages, messageId, status),
        reply,
      ]),
    );
  }

  List<AssistantMessage> _withStatus(
    List<AssistantMessage> messages,
    String messageId,
    AssistantActionStatus status,
  ) {
    return [
      for (final message in messages)
        if (message.id == messageId)
          message.withActionStatus(status)
        else
          message,
    ];
  }

  Future<_ExecutionOutcome> _execute(AssistantAction action) async {
    switch (action.type) {
      case AssistantActionType.createNote:
        final repository = await ref.read(notesRepositoryProvider.future);
        final created = await repository.createNote(
          title: action.title!.trim(),
          body: action.body ?? '',
          tags: action.tags,
        );
        return _ExecutionOutcome(
          text: 'Created note "${created.displayTitle}".',
          notes: [NoteWithTags(note: created, tags: const [])],
        );
      case AssistantActionType.updateNote:
        final repository = await ref.read(notesRepositoryProvider.future);
        final existing = await repository.getNote(action.noteId!);
        if (existing == null || existing.isDeleted) {
          throw const AssistantActionUnavailable(
            "I couldn't find that note anymore. Nothing was changed.",
          );
        }
        final updated = await repository.updateNote(
          action.noteId!,
          title: action.title,
          body: action.body,
          tags: action.tagsSpecified ? action.tags : null,
        );
        return _ExecutionOutcome(
          text: action.title != null
              ? 'Renamed the note to "${updated.displayTitle}".'
              : 'Updated "${updated.displayTitle}".',
          notes: [NoteWithTags(note: updated, tags: const [])],
        );
      case AssistantActionType.appendToNote:
        final repository = await ref.read(notesRepositoryProvider.future);
        final existing = await repository.getNote(action.noteId!);
        if (existing == null || existing.isDeleted) {
          throw const AssistantActionUnavailable(
            "I couldn't find an active note to update anymore. "
            'Nothing was changed.',
          );
        }
        final addition = action.text!.trim();
        final body = existing.body.trim().isEmpty
            ? addition
            : '${existing.body.trimRight()}\n\n$addition';
        final updated = await repository.updateNote(action.noteId!, body: body);
        return _ExecutionOutcome(
          text: 'Added that text to "${updated.displayTitle}".',
          notes: [NoteWithTags(note: updated, tags: const [])],
        );
      case AssistantActionType.deleteNote:
        final repository = await ref.read(notesRepositoryProvider.future);
        final existing = await repository.getNote(action.noteId!);
        if (existing == null || existing.isDeleted) {
          throw const AssistantActionUnavailable(
            'That note is no longer active. Nothing was changed.',
          );
        }
        await repository.softDeleteNote(action.noteId!);
        return _ExecutionOutcome(
          text:
              'Moved "${existing.displayTitle}" to Trash. '
              'You can undo this right away.',
          undo: UndoDelete(noteId: existing.id, title: existing.displayTitle),
        );
      case AssistantActionType.dialPhone:
        final dialer = ref.read(phoneDialerProvider);
        final opened = await dialer.dial(action.phoneNumber!);
        if (!opened) {
          throw const AssistantActionUnavailable(
            "I couldn't open the dialer on this device. Nothing was dialed.",
          );
        }
        return _ExecutionOutcome(
          text:
              'Opened the dialer for ${action.phoneNumber}. '
              'Press call there to start the call.',
        );
      case AssistantActionType.searchNotes:
      case AssistantActionType.summarizeNote:
      case AssistantActionType.openScreen:
        throw const AssistantActionUnavailable(
          'That action cannot be confirmed here.',
        );
    }
  }
}

class _ExecutionOutcome {
  const _ExecutionOutcome({
    required this.text,
    this.notes = const [],
    this.undo,
  });

  final String text;
  final List<NoteWithTags> notes;
  final UndoDelete? undo;
}

/// User-facing failure for a confirmed action. The message is safe to show in
/// chat and never includes note content.
class AssistantActionUnavailable implements Exception {
  const AssistantActionUnavailable(this.message);

  final String message;

  @override
  String toString() => 'AssistantActionUnavailable';
}
