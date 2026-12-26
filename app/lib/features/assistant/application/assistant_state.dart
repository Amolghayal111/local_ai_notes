import '../../../domain/assistant/assistant_action.dart';
import '../../../domain/assistant/assistant_reply.dart';
import '../../../domain/entities/note.dart';

/// Who wrote a chat message.
enum AssistantMessageRole { user, assistant }

/// Lifecycle of an action proposal shown in the chat.
enum AssistantActionStatus { pending, working, confirmed, cancelled, failed }

/// Last confirmed delete that can still be undone from the assistant.
class UndoDelete {
  const UndoDelete({required this.noteId, required this.title});

  final String noteId;
  final String title;
}

/// One message in the assistant conversation.
class AssistantMessage {
  const AssistantMessage._({
    required this.id,
    required this.role,
    required this.text,
    required this.kind,
    required this.action,
    required this.actionStatus,
    required this.notes,
    required this.faqQuestion,
    required this.highlightQuery,
  });

  factory AssistantMessage.user({required String id, required String text}) {
    return AssistantMessage._(
      id: id,
      role: AssistantMessageRole.user,
      text: text,
      kind: AssistantReplyKind.plain,
      action: null,
      actionStatus: null,
      notes: const [],
      faqQuestion: null,
      highlightQuery: '',
    );
  }

  factory AssistantMessage.assistant({
    required String id,
    required String text,
    AssistantReplyKind kind = AssistantReplyKind.plain,
    AssistantAction? action,
    AssistantActionStatus? actionStatus,
    List<NoteWithTags> notes = const [],
    String? faqQuestion,
    String highlightQuery = '',
  }) {
    return AssistantMessage._(
      id: id,
      role: AssistantMessageRole.assistant,
      text: text,
      kind: kind,
      action: action,
      actionStatus: actionStatus,
      notes: notes,
      faqQuestion: faqQuestion,
      highlightQuery: highlightQuery,
    );
  }

  /// Builds an assistant message from a service reply. Confirmation-gated
  /// actions start as [AssistantActionStatus.pending].
  factory AssistantMessage.fromReply({
    required String id,
    required AssistantReply reply,
  }) {
    final action = reply.action;
    return AssistantMessage.assistant(
      id: id,
      text: reply.text,
      kind: reply.kind,
      action: action,
      actionStatus: action == null
          ? null
          : (action.requiresConfirmation
                ? AssistantActionStatus.pending
                : null),
      notes: reply.notes,
      faqQuestion: reply.faqQuestion,
      highlightQuery: reply.highlightQuery,
    );
  }

  final String id;
  final AssistantMessageRole role;
  final String text;
  final AssistantReplyKind kind;

  /// Proposed action, present only on action-proposal messages.
  final AssistantAction? action;
  final AssistantActionStatus? actionStatus;
  final List<NoteWithTags> notes;
  final String? faqQuestion;
  final String highlightQuery;

  bool get isUser => role == AssistantMessageRole.user;

  bool get hasPendingAction =>
      action != null && actionStatus == AssistantActionStatus.pending;

  AssistantMessage withActionStatus(AssistantActionStatus status) {
    return AssistantMessage._(
      id: id,
      role: role,
      text: text,
      kind: kind,
      action: action,
      actionStatus: status,
      notes: notes,
      faqQuestion: faqQuestion,
      highlightQuery: highlightQuery,
    );
  }
}

/// In-memory state for the assistant tab. Chat history is not persisted.
class AssistantState {
  const AssistantState({
    required this.messages,
    this.busy = false,
    this.lastUndo,
  });

  static const AssistantState initial = AssistantState(
    messages: [
      AssistantMessage._(
        id: 'welcome',
        role: AssistantMessageRole.assistant,
        text:
            'Hi! I am your offline assistant. I can help with notes and '
            'common questions, and nothing you type leaves this device. Tap '
            'an idea below or type "help".',
        kind: AssistantReplyKind.plain,
        action: null,
        actionStatus: null,
        notes: [],
        faqQuestion: null,
        highlightQuery: '',
      ),
    ],
  );

  final List<AssistantMessage> messages;

  /// True while a message is being handled or a confirmed action is running.
  final bool busy;

  /// Most recent confirmed delete, available until undone or replaced.
  final UndoDelete? lastUndo;

  static const Object _unset = Object();

  AssistantState copyWith({
    List<AssistantMessage>? messages,
    bool? busy,
    Object? lastUndo = _unset,
  }) {
    return AssistantState(
      messages: messages ?? this.messages,
      busy: busy ?? this.busy,
      lastUndo: identical(lastUndo, _unset)
          ? this.lastUndo
          : lastUndo as UndoDelete?,
    );
  }
}
