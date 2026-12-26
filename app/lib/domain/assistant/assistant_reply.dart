import '../entities/note.dart';
import 'assistant_action.dart';

/// How an assistant reply was produced (deterministic-first router).
enum AssistantReplyKind {
  /// Rule-based answer or guidance.
  plain,

  /// Answer from the bundled offline FAQ guide.
  faq,

  /// Notes shown as result cards (search, choices, or a summarized note).
  noteResults,

  /// Basic extractive summary of one note.
  summary,

  /// A validated action waiting for the user's confirmation.
  actionProposal,

  /// Input the assistant could not handle; offers examples.
  error,
}

/// Navigation the assistant UI should perform after a reply.
sealed class AssistantNavigation {
  const AssistantNavigation();
}

class OpenNoteNavigation extends AssistantNavigation {
  const OpenNoteNavigation(this.noteId);

  final String noteId;
}

class OpenNotesTabNavigation extends AssistantNavigation {
  const OpenNotesTabNavigation({this.view = NotesView.active, this.query = ''});

  final NotesView view;
  final String query;
}

class OpenSettingsNavigation extends AssistantNavigation {
  const OpenSettingsNavigation();
}

class OpenAssistantNavigation extends AssistantNavigation {
  const OpenAssistantNavigation();
}

/// A single reply from [LocalAssistantService].
class AssistantReply {
  const AssistantReply({
    required this.text,
    this.kind = AssistantReplyKind.plain,
    this.action,
    this.notes = const [],
    this.navigation,
    this.faqQuestion,
    this.highlightQuery = '',
  });

  final String text;
  final AssistantReplyKind kind;

  /// Proposed, already-validated action for [AssistantReplyKind.actionProposal].
  final AssistantAction? action;

  /// Notes to render as cards (results, choices, or the summarized note).
  final List<NoteWithTags> notes;

  /// Navigation to perform after the reply is shown, if any.
  final AssistantNavigation? navigation;

  /// Matched FAQ question shown as a header for offline-guide answers.
  final String? faqQuestion;

  /// The original search text, used for "Show in Notes".
  final String highlightQuery;
}
