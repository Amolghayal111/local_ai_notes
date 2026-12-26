import 'assistant_action.dart';

/// A deterministic command parsed from the user's text before any FAQ lookup.
sealed class RuleCommand {
  const RuleCommand();
}

class GreetingCommand extends RuleCommand {
  const GreetingCommand();
}

class HelpCommand extends RuleCommand {
  const HelpCommand();
}

class FaqCommand extends RuleCommand {
  const FaqCommand(this.query);

  final String query;
}

class CreateNoteCommand extends RuleCommand {
  const CreateNoteCommand(this.title);

  final String title;
}

class AppendToNoteCommand extends RuleCommand {
  const AppendToNoteCommand({required this.noteQuery, required this.text});

  final String noteQuery;
  final String text;
}

class RenameNoteCommand extends RuleCommand {
  const RenameNoteCommand({required this.noteQuery, required this.newTitle});

  final String noteQuery;
  final String newTitle;
}

class DeleteNoteCommand extends RuleCommand {
  const DeleteNoteCommand(this.noteQuery);

  final String noteQuery;
}

class SearchNotesCommand extends RuleCommand {
  const SearchNotesCommand(this.query);

  final String query;
}

class SummarizeNoteCommand extends RuleCommand {
  const SummarizeNoteCommand(this.query);

  final String query;
}

class OpenNoteCommand extends RuleCommand {
  const OpenNoteCommand(this.query);

  final String query;
}

class OpenScreenCommand extends RuleCommand {
  const OpenScreenCommand(this.screen);

  final AssistantScreen screen;
}

class DialCommand extends RuleCommand {
  const DialCommand.number(this.phoneNumber) : help = false;

  const DialCommand.help() : phoneNumber = null, help = true;

  /// Number as typed; `null` when [help] is true.
  final String? phoneNumber;
  final bool help;
}

/// Local, deterministic rule parser for assistant commands.
///
/// It never touches the network or a model: a command either matches one of
/// the known patterns or returns `null` so the FAQ matcher can try next.
class RuleParser {
  const RuleParser();

  static final RegExp _greeting = RegExp(
    r'^(hi|hello|hey|namaste|good (morning|afternoon|evening))(\s+there)?$',
    caseSensitive: false,
  );

  static final RegExp _help = RegExp(
    r'^(help|commands?|what can you do|what can i (ask|say|do)( here)?|'
    r'how do you work|what do you do)$',
    caseSensitive: false,
  );

  static final RegExp _deleteAllGuard = RegExp(
    r'^(delete|erase|wipe|clear|remove)\s+(all|everything)\b',
    caseSensitive: false,
  );

  static final RegExp _openScreen = RegExp(
    r'^(open|go to|show( me)?|switch to)\s+(?:the\s+|my\s+)?'
    r'(notes|home|assistant|settings?|trash|pinned|archived?|archive)'
    r'(?:\s+(?:tab|screen|page|view|notes))?$',
    caseSensitive: false,
  );

  static final RegExp _noteColon = RegExp(
    r'^note\s*:\s*(.*)$',
    caseSensitive: false,
  );

  static final RegExp _createVerb = RegExp(
    r'^(?:create|make|add|write|new)\s+(?:a\s+)?note'
    r'(?:\s+(?:titled|called|named|about|for|on)\b|\s*:)?\s*(.*)$',
    caseSensitive: false,
  );

  static const String _titleLead = r'(?:(?:titled|called|named)\s+)?';

  static final RegExp _appendWithColon = RegExp(
    r'^(?:append|add)\s+to\s+(?:the\s+)?(?:my\s+)?(?:note\s+)?'
    '$_titleLead(.+?)\\s*:\\s*(.+)\$',
    caseSensitive: false,
  );

  static final RegExp _appendWithTo = RegExp(
    r'^(?:append|add)\s+(.+?)\s+to\s+(?:the\s+)?(?:my\s+)?(?:note\s+)?'
    '$_titleLead(.+)\$',
    caseSensitive: false,
  );

  static final RegExp _rename = RegExp(
    r'^rename\s+(?:the\s+)?(?:my\s+)?(?:note\s+)?'
    '$_titleLead(.+?)\\s+to\\s+(.+)\$',
    caseSensitive: false,
  );

  static final RegExp _delete = RegExp(
    r'^(?:delete|remove|trash)\s+(?:the\s+)?(?:my\s+)?(?:note\s+)?'
    '$_titleLead(.+)\$',
    caseSensitive: false,
  );

  static final RegExp _summarize = RegExp(
    r'^(?:summari[sz]e|summary of|quick summary of|tl;?dr|tldr)\s*'
    '(?:(?:the|my)\\s+)?(?:note\\b\\s*:?\\s*)?'
    '$_titleLead(?::\\s*)?(.*)\$',
    caseSensitive: false,
  );

  static final RegExp _searchVerb = RegExp(
    r'^(?:search|find|look for|look up)(?:\s*:\s*|\s+)'
    r'(?:my\s+)?(?:notes?\b\s*)?(?:(?:for|about|containing)\b\s*)?(.*)$',
    caseSensitive: false,
  );

  static final RegExp _notesAbout = RegExp(
    r'^(?:show\s+)?(?:me\s+)?(?:what\s+)?notes?\s+'
    r'(?:about|containing|with)\s+(.+)$',
    caseSensitive: false,
  );

  static final RegExp _openNote = RegExp(
    r'^(?:open|edit)\s+(?:the\s+)?(?:my\s+)?(?:note\s*:?\s*)?'
    '$_titleLead(.*)\$',
    caseSensitive: false,
  );

  static final RegExp _showNote = RegExp(
    r'^show\s+(?!me\b)(?:the\s+)?(?:my\s+)?(?:note\s*:?\s*)?'
    '$_titleLead(.*)\$',
    caseSensitive: false,
  );

  static final RegExp _dialHelp = RegExp(
    r'^(?:dial|call|phone|ring)\s+(?:the\s+)?'
    r'(?:help ?line|helpline|help|support)(?:\s+(?:number|line))?$',
    caseSensitive: false,
  );

  static final RegExp _dialNumber = RegExp(
    r'^(?:dial|call|phone)\s+(?:the\s+number\s+)?([+0-9][0-9 ()\-]{1,22})$',
    caseSensitive: false,
  );

  static final RegExp _faq = RegExp(
    r'^faq\s*(?::\s*|about\s+)?(.+)$',
    caseSensitive: false,
  );

  RuleCommand? parse(String input) {
    final text = input.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.isEmpty) {
      return null;
    }
    final plainText = text.replaceAll(RegExp(r'[!?.,]+$'), '').trim();
    final plainLower = plainText.toLowerCase();

    if (_greeting.hasMatch(plainLower)) {
      return const GreetingCommand();
    }
    if (_help.hasMatch(plainLower)) {
      return const HelpCommand();
    }

    // Never let "delete everything" turn into a note-targeted delete; the FAQ
    // answer points to the confirmed Settings flow instead.
    if (_deleteAllGuard.hasMatch(text)) {
      return const FaqCommand('delete all data');
    }

    final screenMatch = _openScreen.firstMatch(plainLower);
    if (screenMatch != null) {
      final screen = _screenFor(screenMatch.group(3)!);
      if (screen != null) {
        return OpenScreenCommand(screen);
      }
    }

    final noteColon = _noteColon.firstMatch(text);
    if (noteColon != null) {
      return CreateNoteCommand(_clean(noteColon.group(1)!));
    }
    final createMatch = _createVerb.firstMatch(text);
    if (createMatch != null) {
      return CreateNoteCommand(_clean(createMatch.group(1)!));
    }

    final appendColon = _appendWithColon.firstMatch(text);
    if (appendColon != null) {
      return AppendToNoteCommand(
        noteQuery: _clean(appendColon.group(1)!),
        text: _clean(appendColon.group(2)!),
      );
    }
    final appendTo = _appendWithTo.firstMatch(text);
    if (appendTo != null) {
      return AppendToNoteCommand(
        noteQuery: _clean(appendTo.group(2)!),
        text: _clean(appendTo.group(1)!),
      );
    }

    final renameMatch = _rename.firstMatch(text);
    if (renameMatch != null) {
      return RenameNoteCommand(
        noteQuery: _clean(renameMatch.group(1)!),
        newTitle: _clean(renameMatch.group(2)!),
      );
    }

    final deleteMatch = _delete.firstMatch(text);
    if (deleteMatch != null) {
      return DeleteNoteCommand(_clean(deleteMatch.group(1)!));
    }

    final summarizeMatch = _summarize.firstMatch(text);
    if (summarizeMatch != null) {
      return SummarizeNoteCommand(_clean(summarizeMatch.group(1)!));
    }

    final searchMatch = _searchVerb.firstMatch(text);
    if (searchMatch != null) {
      return SearchNotesCommand(_clean(searchMatch.group(1)!));
    }
    final aboutMatch = _notesAbout.firstMatch(text);
    if (aboutMatch != null) {
      return SearchNotesCommand(_clean(aboutMatch.group(1)!));
    }

    final openMatch = _openNote.firstMatch(text) ?? _showNote.firstMatch(text);
    if (openMatch != null) {
      return OpenNoteCommand(_clean(openMatch.group(1)!));
    }

    if (_dialHelp.hasMatch(plainLower)) {
      return const DialCommand.help();
    }
    final dialMatch = _dialNumber.firstMatch(plainText);
    if (dialMatch != null) {
      return DialCommand.number(_clean(dialMatch.group(1)!));
    }

    final faqMatch = _faq.firstMatch(text);
    if (faqMatch != null) {
      return FaqCommand(_clean(faqMatch.group(1)!));
    }

    return null;
  }

  static AssistantScreen? _screenFor(String raw) {
    return switch (raw) {
      'note' || 'notes' || 'home' => AssistantScreen.notes,
      'assistant' => AssistantScreen.assistant,
      'setting' || 'settings' => AssistantScreen.settings,
      'trash' => AssistantScreen.trash,
      'pinned' => AssistantScreen.pinned,
      'archive' || 'archived' => AssistantScreen.archived,
      _ => null,
    };
  }

  /// Collapses whitespace, trims, strips a leading list colon and wrapping
  /// quotes. Text content is otherwise kept as typed.
  static String _clean(String raw) {
    var value = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    value = value.replaceFirst(RegExp(r'^:\s*'), '').trim();
    if (value.length >= 2) {
      final first = value[0];
      final last = value[value.length - 1];
      final closes = switch (first) {
        '"' => '"',
        "'" => "'",
        '“' => '”',
        '‘' => '’',
        _ => null,
      };
      if (closes != null && last == closes) {
        value = value.substring(1, value.length - 1).trim();
      }
    }
    return value;
  }
}
