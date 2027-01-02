import '../../../domain/assistant/assistant_action.dart';
import '../../../domain/assistant/assistant_reply.dart';
import '../../../domain/assistant/basic_summarizer.dart';
import '../../../domain/assistant/faq_matcher.dart';
import '../../../domain/assistant/rule_parser.dart';
import '../../../domain/entities/note.dart';
import '../../../domain/repositories/notes_repository.dart';
import '../../../domain/search/text_embedding.dart';
import '../domain/cloud_note_summarizer.dart';
import '../domain/intent_model_service.dart';

/// One FAQ match from the bundled guide.
class _FaqHit {
  const _FaqHit({required this.question, required this.answer});

  final String question;
  final String answer;
}

/// Deterministic, offline assistant brain.
///
/// Router order in this build:
/// 1. Rule/command parser ([RuleParser]).
/// 2. Bundled FAQ matcher ([FaqMatcher], keyword + semantic).
/// 3. Optional on-device intent model ([IntentModelService], Phase 4;
///    only when built-in, gate-passing, and downloaded).
/// 4. Fallback with suggestions.
///
/// No network is ever used. Mutating actions are returned as validated
/// proposals; the controller executes them only after confirmation.
class LocalAssistantService {
  LocalAssistantService({
    required this.repository,
    required this.faqMatcher,
    String helpPhoneNumber = '',
    this.parser = const RuleParser(),
    this.intentService,
    this.cloudSummarizer,
  }) : _helpPhoneNumber = helpPhoneNumber.trim();

  final NotesRepository repository;
  final FaqMatcher faqMatcher;
  final String _helpPhoneNumber;
  final RuleParser parser;

  /// Optional Phase 4 intent model; `null` in deterministic-only builds.
  final IntentModelService? intentService;

  /// Optional Phase 5 cloud summarizer, consulted after the on-device model
  /// and before the extractive fallback. `null` in local-only builds, so the
  /// offline path is unchanged when cloud AI is off or unconfigured.
  final CloudNoteSummarizer? cloudSummarizer;

  static const int maxResults = 5;

  static const String _helpText =
      'Here is what I can do offline:\n'
      '• create note: <title>\n'
      '• add <text> to <note title> (or: add to <note title>: <text>)\n'
      '• rename <note title> to <new title>\n'
      '• search notes for <words>\n'
      '• open <note title>\n'
      '• summarize <note title>\n'
      '• delete <note title> (asks first, with Undo)\n'
      '• dial <number> or call help (asks first)\n'
      '• open notes, settings, trash, pinned, or archived\n\n'
      'You can also ask common questions like "Is my data private?", '
      '"How do I back up my notes?", or "Does the app work offline?".';

  static final RegExp _wordPattern = RegExp(r'[\p{L}\p{N}]+', unicode: true);

  static const Set<String> _queryFillers = {
    'a',
    'about',
    'an',
    'and',
    'called',
    'for',
    'my',
    'named',
    'note',
    'notes',
    'of',
    'please',
    'the',
    'titled',
    'to',
  };

  /// Handles one user message and returns a reply to show in the chat.
  Future<AssistantReply> handle(String input) async {
    final text = input.trim();
    if (text.isEmpty) {
      return _error(
        'Type a command or a question. Say "help" to see what works offline.',
      );
    }

    final command = parser.parse(text);
    if (command == null) {
      return await _faqOrFallback(text);
    }

    switch (command) {
      case GreetingCommand():
        return const AssistantReply(
          text:
              'Hi! I am your offline assistant. Ask "help" for commands, or '
              'try a common question like "Is my data private?".',
        );
      case HelpCommand():
        return const AssistantReply(text: _helpText);
      case FaqCommand(:final query):
        return _faqReply(query, explicit: true);
      case CreateNoteCommand(:final title):
        return _createNoteProposal(title);
      case AppendToNoteCommand(:final noteQuery, :final text):
        return _appendProposal(noteQuery, text);
      case RenameNoteCommand(:final noteQuery, :final newTitle):
        return _renameProposal(noteQuery, newTitle);
      case DeleteNoteCommand(:final noteQuery):
        return _deleteProposal(noteQuery);
      case SearchNotesCommand(:final query):
        return _searchNotes(query);
      case SummarizeNoteCommand(:final query):
        return _summarizeNote(query);
      case OpenNoteCommand(:final query):
        return _openNote(query);
      case OpenScreenCommand(:final screen):
        return _openScreen(screen);
      case DialCommand(:final help, :final phoneNumber):
        return _dial(help: help, phoneNumber: phoneNumber);
    }
  }

  AssistantReply _error(String message) {
    return AssistantReply(text: message, kind: AssistantReplyKind.error);
  }

  Future<AssistantReply> _faqOrFallback(String input) async {
    final hit = _findFaq(input);
    if (hit != null) {
      return AssistantReply(
        text: hit.answer,
        kind: AssistantReplyKind.faq,
        faqQuestion: hit.question,
      );
    }
    final intent = intentService;
    if (intent != null) {
      AssistantAction? action;
      try {
        action = await intent.propose(input);
      } catch (_) {
        action = null;
      }
      if (action != null) {
        final reply = await _fromIntentAction(action);
        if (reply != null) {
          return reply;
        }
      }
    }
    return _error(
      "I couldn't match that to a command or an offline guide entry yet. "
      'Say "help" to see commands, or ask about privacy, backup, offline '
      'use, tags, search, voice, or supported devices.',
    );
  }

  /// Routes a validated intent-model action through the same handlers as
  /// rule-parsed commands. Only id-free actions can arrive here (enforced
  /// by [IntentModelService] implementations); anything else is ignored.
  Future<AssistantReply?> _fromIntentAction(AssistantAction action) async {
    switch (action.type) {
      case AssistantActionType.createNote:
        final title = action.title ?? '';
        if (title.trim().isEmpty) {
          return null;
        }
        try {
          final validated = AssistantAction.createNote(
            title: title,
            body: action.body ?? '',
            tags: action.tags,
          ).validated();
          return AssistantReply(
            text: 'Create a new note? Review it below and confirm.',
            kind: AssistantReplyKind.actionProposal,
            action: validated,
          );
        } on ActionSchemaException {
          return null;
        }
      case AssistantActionType.searchNotes:
        final query = action.query ?? '';
        return query.trim().isEmpty ? null : _searchNotes(query);
      case AssistantActionType.dialPhone:
        final phone = action.phoneNumber ?? '';
        return phone.trim().isEmpty
            ? null
            : _dial(help: false, phoneNumber: phone);
      case AssistantActionType.openScreen:
        final screen = action.screen;
        return screen == null ? null : _openScreen(screen);
      case AssistantActionType.summarizeNote:
        // Model implementations carry the lookup query in noteId (see
        // LlamaIntentService); resolve it like a rule-parsed command.
        final query = action.noteId ?? '';
        return query.trim().isEmpty ? null : _summarizeNote(query);
      case AssistantActionType.updateNote:
      case AssistantActionType.appendToNote:
      case AssistantActionType.deleteNote:
        return null;
    }
  }

  AssistantReply _faqReply(String query, {required bool explicit}) {
    final hit = _findFaq(query);
    if (hit != null) {
      return AssistantReply(
        text: hit.answer,
        kind: AssistantReplyKind.faq,
        faqQuestion: hit.question,
      );
    }
    return _error(
      explicit
          ? "I couldn't find an offline guide entry for that. Try asking "
                'about privacy, backup, offline use, tags, search, voice, '
                'or supported devices.'
          : 'No offline guide entry matched that.',
    );
  }

  _FaqHit? _findFaq(String query) {
    final match = faqMatcher.match(query);
    if (match == null) {
      return null;
    }
    return _FaqHit(question: match.item.question, answer: match.item.answer);
  }

  AssistantReply _createNoteProposal(String title) {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      return _error(
        'What should the note be called? Try "create note: Grocery list".',
      );
    }
    try {
      final action = AssistantAction.createNote(title: cleanTitle).validated();
      return AssistantReply(
        text: 'Create a new note? Review it below and confirm.',
        kind: AssistantReplyKind.actionProposal,
        action: action,
      );
    } on ActionSchemaException {
      return _error(
        'That title cannot be used. Keep it under '
        '${AssistantAction.maxTitleLength} characters and try again.',
      );
    }
  }

  Future<AssistantReply> _appendProposal(String noteQuery, String text) async {
    if (text.trim().isEmpty) {
      return _error(
        'Tell me what to add, like "add buy milk to Grocery list".',
      );
    }
    final lookup = await _lookup(noteQuery);
    if (lookup.entries.length != 1) {
      return _lookupReply(lookup, noteQuery);
    }
    final entry = lookup.entries.single;
    try {
      final action = AssistantAction.appendToNote(
        noteId: entry.note.id,
        text: text.trim(),
      ).validated();
      return AssistantReply(
        text:
            'Add this text to "${entry.note.displayTitle}"? '
            'Review it below and confirm.',
        kind: AssistantReplyKind.actionProposal,
        action: action,
      );
    } on ActionSchemaException {
      return _error(
        'That text is too long to add in one go. Keep it under '
        '${AssistantAction.maxTextLength} characters.',
      );
    }
  }

  Future<AssistantReply> _renameProposal(
    String noteQuery,
    String newTitle,
  ) async {
    final cleanTitle = newTitle.trim();
    if (cleanTitle.isEmpty) {
      return _error(
        'What should the new title be? Try "rename Old title to New title".',
      );
    }
    final lookup = await _lookup(noteQuery);
    if (lookup.entries.length != 1) {
      return _lookupReply(lookup, noteQuery);
    }
    final entry = lookup.entries.single;
    try {
      final action = AssistantAction.updateNote(
        noteId: entry.note.id,
        title: cleanTitle,
      ).validated();
      return AssistantReply(
        text:
            'Rename "${entry.note.displayTitle}" to "$cleanTitle"? '
            'Review it below and confirm.',
        kind: AssistantReplyKind.actionProposal,
        action: action,
      );
    } on ActionSchemaException {
      return _error(
        'That title cannot be used. Keep it under '
        '${AssistantAction.maxTitleLength} characters and try again.',
      );
    }
  }

  Future<AssistantReply> _deleteProposal(String noteQuery) async {
    final lookup = await _lookup(noteQuery);
    if (lookup.entries.length != 1) {
      return _lookupReply(lookup, noteQuery);
    }
    final entry = lookup.entries.single;
    final action = AssistantAction.deleteNote(noteId: entry.note.id)
        .validated();
    return AssistantReply(
      text:
          'Move "${entry.note.displayTitle}" to Trash? It stays recoverable '
          'and you can undo right after.',
      kind: AssistantReplyKind.actionProposal,
      action: action,
    );
  }

  Future<AssistantReply> _searchNotes(String query) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) {
      return _error('What should I search for? Try "search notes for doctor".');
    }
    try {
      AssistantAction.searchNotes(query: cleanQuery).validated();
    } on ActionSchemaException {
      return _error(
        'That search is too long. Keep it under '
        '${AssistantAction.maxQueryLength} characters.',
      );
    }
    final results = await repository
        .watchNotes(view: NotesView.active, query: cleanQuery)
        .first;
    if (results.isEmpty) {
      return AssistantReply(
        text: 'No notes matched "$cleanQuery". Try fewer or different words.',
        highlightQuery: cleanQuery,
      );
    }
    final shown = List<NoteWithTags>.unmodifiable(results.take(maxResults));
    final text = switch (results.length) {
      1 => 'Found 1 note for "$cleanQuery".',
      final total when total > maxResults =>
        'Found $total notes for "$cleanQuery". Showing the first $maxResults.',
      final total => 'Found $total notes for "$cleanQuery".',
    };
    return AssistantReply(
      text: text,
      kind: AssistantReplyKind.noteResults,
      notes: shown,
      highlightQuery: cleanQuery,
    );
  }

  Future<AssistantReply> _summarizeNote(String query) async {
    final lookup = await _lookup(query);
    if (lookup.entries.length != 1) {
      return _lookupReply(lookup, query);
    }
    final entry = lookup.entries.single;
    AssistantAction.summarizeNote(noteId: entry.note.id).validated();
    // Prefer the on-device model summary when one is installed; any
    // failure/empty output falls back to the extractive summary below.
    // Note content goes only to the local model — never to a logger.
    final intent = intentService;
    if (intent != null && entry.note.body.trim().isNotEmpty) {
      try {
        final modelSummary = await intent.summarize(entry.note.body);
        if (modelSummary != null && modelSummary.trim().isNotEmpty) {
          return AssistantReply(
            text:
                'AI summary of "${entry.note.displayTitle}" (on-device model)\n\n'
                '${modelSummary.trim()}',
            kind: AssistantReplyKind.summary,
            notes: [entry],
          );
        }
      } catch (_) {
        // Fall through to the extractive summary.
      }
    }
    // Phase 5: opt-in cloud summary after the on-device model, before the
    // extractive fallback. Only fires when a summarizer is wired and the
    // user has granted cloud consent; any failure falls through silently.
    final cloud = cloudSummarizer;
    if (cloud != null && entry.note.body.trim().isNotEmpty) {
      try {
        final cloudSummary = await cloud.summarizeNote(
          title: entry.note.displayTitle,
          body: entry.note.body,
        );
        if (cloudSummary != null && cloudSummary.trim().isNotEmpty) {
          return AssistantReply(
            text:
                'AI summary of "${entry.note.displayTitle}" (cloud)\n\n'
                '${cloudSummary.trim()}',
            kind: AssistantReplyKind.summary,
            notes: [entry],
          );
        }
      } catch (_) {
        // Fall through to the extractive summary.
      }
    }
    final summary = BasicSummarizer.summarize(entry.note.body);
    final hasContent =
        summary.keyPoints.isNotEmpty ||
        summary.actionItems.isNotEmpty ||
        summary.keywords.isNotEmpty;
    final buffer = StringBuffer();
    if (!hasContent) {
      buffer.write(
        '"${entry.note.displayTitle}" does not have enough text to summarize '
        'yet. Open it and add a few lines.',
      );
    } else {
      buffer.write(
        'Quick summary of "${entry.note.displayTitle}" — '
        '${summary.wordCount} words',
      );
      if (summary.keyPoints.isNotEmpty) {
        buffer.write('\n\nKey points');
        for (final point in summary.keyPoints) {
          buffer.write('\n• $point');
        }
      }
      if (summary.actionItems.isNotEmpty) {
        buffer.write('\n\nAction items');
        for (final item in summary.actionItems) {
          buffer.write('\n• $item');
        }
      }
      if (summary.keywords.isNotEmpty) {
        buffer.write('\n\nKeywords: ${summary.keywords.join(', ')}');
      }
    }
    return AssistantReply(
      text: buffer.toString(),
      kind: AssistantReplyKind.summary,
      notes: [entry],
    );
  }

  Future<AssistantReply> _openNote(String query) async {
    final lookup = await _lookup(query);
    if (lookup.entries.length != 1) {
      return _lookupReply(lookup, query);
    }
    final entry = lookup.entries.single;
    return AssistantReply(
      text: 'Opening "${entry.note.displayTitle}".',
      navigation: OpenNoteNavigation(entry.note.id),
    );
  }

  AssistantReply _openScreen(AssistantScreen screen) {
    final action = AssistantAction.openScreen(screen: screen).validated();
    return switch (action.screen!) {
      AssistantScreen.notes => const AssistantReply(
        text: 'Opening Notes.',
        navigation: OpenNotesTabNavigation(),
      ),
      AssistantScreen.trash => const AssistantReply(
        text: 'Opening Trash.',
        navigation: OpenNotesTabNavigation(view: NotesView.trash),
      ),
      AssistantScreen.pinned => const AssistantReply(
        text: 'Opening Pinned notes.',
        navigation: OpenNotesTabNavigation(view: NotesView.pinned),
      ),
      AssistantScreen.archived => const AssistantReply(
        text: 'Opening Archived notes.',
        navigation: OpenNotesTabNavigation(view: NotesView.archived),
      ),
      AssistantScreen.settings => const AssistantReply(
        text: 'Opening Settings.',
        navigation: OpenSettingsNavigation(),
      ),
      AssistantScreen.assistant => const AssistantReply(
        text: 'You are already in the Assistant.',
        navigation: OpenAssistantNavigation(),
      ),
    };
  }

  AssistantReply _dial({required bool help, String? phoneNumber}) {
    final raw = help ? _helpPhoneNumber : (phoneNumber ?? '').trim();
    if (help && raw.isEmpty) {
      return _error(
        'No help phone line is configured in this build. You can ask me '
        'common questions, or say "dial" followed by a number.',
      );
    }
    try {
      final action = AssistantAction.dialPhone(phoneNumber: raw).validated();
      final number = action.phoneNumber!;
      return AssistantReply(
        text: help
            ? 'Open the dialer for the help line ($number)? Please confirm.'
            : 'Open the dialer with $number? Please confirm.',
        kind: AssistantReplyKind.actionProposal,
        action: action,
      );
    } on ActionSchemaException {
      return _error(
        help
            ? 'The help phone line configured for this build is not a valid '
                  'number.'
            : "That does not look like a phone number I can dial. Use 3–15 "
                  'digits with optional +, spaces, dashes, or parentheses.',
      );
    }
  }

  Future<_NoteLookup> _lookup(String rawQuery) async {
    final entries = await repository.watchNotes(view: NotesView.active).first;
    final query = rawQuery.trim();
    if (query.isEmpty) {
      return _NoteLookup(entries: List.unmodifiable(entries), query: query);
    }
    final normalized = _normalizeText(query);
    final queryTokens = _contentTokens(query);
    if (normalized.isEmpty || queryTokens.isEmpty) {
      return _NoteLookup(entries: const [], query: query);
    }

    final scored = <({NoteWithTags entry, double score, int order})>[];
    for (var index = 0; index < entries.length; index += 1) {
      final entry = entries[index];
      final score = _scoreNote(entry.note, normalized, queryTokens);
      if (score > 0) {
        scored.add((entry: entry, score: score, order: index));
      }
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) {
        return byScore;
      }
      return a.order.compareTo(b.order);
    });
    if (scored.isEmpty) {
      // Semantic fallback (Phase 4): exact/token scoring missed (typo or
      // joined words); rank by TF-IDF cosine over title+body instead.
      final index = SemanticTextIndex.build(
        entries
            .map((entry) => '${entry.note.displayTitle} ${entry.note.body}')
            .toList(growable: false),
      );
      final similarities = index.similarities(query);
      final coverages = index.fuzzyCoverages(query);
      final semantic = <({NoteWithTags entry, double score, int order})>[];
      for (var i = 0; i < entries.length; i += 1) {
        if (coverages[i] >= 0.5) {
          semantic.add((entry: entries[i], score: similarities[i], order: i));
        }
      }
      semantic.sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        return byScore != 0 ? byScore : a.order.compareTo(b.order);
      });
      return _NoteLookup(
        entries: List.unmodifiable(semantic.map((result) => result.entry)),
        query: query,
      );
    }
    return _NoteLookup(
      entries: List.unmodifiable(scored.map((result) => result.entry)),
      query: query,
    );
  }

  double _scoreNote(Note note, String queryNorm, Set<String> queryTokens) {
    final titleNorm = _normalizeText(note.displayTitle);
    if (titleNorm == queryNorm) {
      return 100;
    }
    if (titleNorm.startsWith(queryNorm)) {
      return 80;
    }
    if (titleNorm.isNotEmpty && queryNorm.startsWith(titleNorm)) {
      return 75;
    }
    if (titleNorm.contains(queryNorm)) {
      return 70;
    }

    final titleTokens = _contentTokens(note.displayTitle);
    final titleHits = queryTokens.intersection(titleTokens).length;
    if (titleHits == queryTokens.length) {
      return 60 + 10 * (queryTokens.length / titleTokens.length);
    }

    final bodyTokens = _contentTokens(note.body);
    final allHits = queryTokens.intersection(titleTokens..addAll(bodyTokens));
    if (allHits.length == queryTokens.length) {
      return 30 + 10 * (titleHits / queryTokens.length);
    }
    return 0;
  }

  String _normalizeText(String value) {
    return _wordMatches(value).join(' ');
  }

  Set<String> _contentTokens(String value) {
    return _wordMatches(value).toSet()..removeAll(_queryFillers);
  }

  Iterable<String> _wordMatches(String value) {
    return _wordPattern
        .allMatches(value.toLowerCase())
        .map((match) => match.group(0)!);
  }

  AssistantReply _lookupReply(_NoteLookup lookup, String rawQuery) {
    final query = rawQuery.trim();
    if (lookup.entries.isEmpty) {
      if (query.isEmpty) {
        return _error(
          "You don't have any active notes yet. Create one first, for "
          'example: "create note: Grocery list".',
        );
      }
      return _error(
        'I could not find an active note matching "$query". Try a different '
        'title, or say "search notes for $query".',
      );
    }
    final shown = List<NoteWithTags>.unmodifiable(
      lookup.entries.take(maxResults),
    );
    final text = query.isEmpty
        ? 'You have several notes. Say the command with a note title — for '
              'example, use the full title from the list below.'
        : 'I found several notes matching "$query". Use a more specific '
              'title, or open one below.';
    return AssistantReply(
      text: text,
      kind: AssistantReplyKind.noteResults,
      notes: shown,
      highlightQuery: query,
    );
  }
}

class _NoteLookup {
  const _NoteLookup({required this.entries, required this.query});

  final List<NoteWithTags> entries;
  final String query;
}
