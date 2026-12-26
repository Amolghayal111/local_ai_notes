import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/domain/assistant/assistant_action.dart';
import 'package:local_ai_notes/domain/assistant/rule_parser.dart';

void main() {
  const parser = RuleParser();

  group('RuleParser commands', () {
    test('greetings, help, and FAQ prefixes', () {
      expect(parser.parse('hi'), isA<GreetingCommand>());
      expect(parser.parse('Hello there!'), isA<GreetingCommand>());
      expect(parser.parse('namaste'), isA<GreetingCommand>());
      expect(parser.parse('help'), isA<HelpCommand>());
      expect(parser.parse('What can you do?'), isA<HelpCommand>());

      final faq = parser.parse('faq: backup');
      expect(faq, isA<FaqCommand>());
      expect((faq! as FaqCommand).query, 'backup');
    });

    test('creates notes from several phrasings', () {
      final cases = <String, String>{
        'create note: Grocery list': 'Grocery list',
        'New note titled Doctor visit': 'Doctor visit',
        'make a note called Trip ideas': 'Trip ideas',
        'write note about Project plan': 'Project plan',
        'note: Ideas': 'Ideas',
        "create note: 'Weekend plans'": 'Weekend plans',
      };
      for (final entry in cases.entries) {
        final command = parser.parse(entry.key);
        expect(command, isA<CreateNoteCommand>(), reason: entry.key);
        expect(
          (command! as CreateNoteCommand).title,
          entry.value,
          reason: entry.key,
        );
      }
      final empty = parser.parse('create note');
      expect(empty, isA<CreateNoteCommand>());
      expect((empty! as CreateNoteCommand).title, isEmpty);
    });

    test('appends text with colon or "to" phrasings', () {
      final colon = parser.parse('add to note titled Grocery list: buy milk');
      expect(colon, isA<AppendToNoteCommand>());
      final c = colon! as AppendToNoteCommand;
      expect(c.noteQuery, 'Grocery list');
      expect(c.text, 'buy milk');

      final to = parser.parse("append 'buy milk' to note Grocery list");
      expect(to, isA<AppendToNoteCommand>());
      final t = to! as AppendToNoteCommand;
      expect(t.noteQuery, 'Grocery list');
      expect(t.text, 'buy milk');

      final simple = parser.parse('add eggs to Grocery list');
      expect(simple, isA<AppendToNoteCommand>());
      expect((simple! as AppendToNoteCommand).text, 'eggs');
      expect((simple as AppendToNoteCommand).noteQuery, 'Grocery list');
    });

    test('renames and deletes target a note query', () {
      final rename = parser.parse('rename note titled Grocery list to Weekend');
      expect(rename, isA<RenameNoteCommand>());
      final r = rename! as RenameNoteCommand;
      expect(r.noteQuery, 'Grocery list');
      expect(r.newTitle, 'Weekend');

      final delete = parser.parse('delete note titled Old bill');
      expect(delete, isA<DeleteNoteCommand>());
      expect((delete! as DeleteNoteCommand).noteQuery, 'Old bill');

      expect(parser.parse('trash Old bill'), isA<DeleteNoteCommand>());
      expect(parser.parse('remove Old bill'), isA<DeleteNoteCommand>());
    });

    test('never turns bulk deletion into a note-targeted delete', () {
      for (final input in [
        'delete everything',
        'delete all my notes',
        'erase all data',
        'clear everything now',
        'wipe all notes',
      ]) {
        final command = parser.parse(input);
        expect(command, isA<FaqCommand>(), reason: input);
        expect((command! as FaqCommand).query, 'delete all data');
      }
    });

    test('summarize variants', () {
      for (final input in [
        'summarize Doctor visit',
        'summarise the note: Doctor visit',
        'summary of Doctor visit',
        'quick summary of my note Doctor visit',
        'tl;dr Doctor visit',
        'tldr: Doctor visit',
      ]) {
        final command = parser.parse(input);
        expect(command, isA<SummarizeNoteCommand>(), reason: input);
        expect(
          (command! as SummarizeNoteCommand).query,
          'Doctor visit',
          reason: input,
        );
      }
      final empty = parser.parse('summarize');
      expect(empty, isA<SummarizeNoteCommand>());
      expect((empty! as SummarizeNoteCommand).query, isEmpty);
    });

    test('search variants', () {
      final cases = <String, String>{
        'search notes for doctor': 'doctor',
        'find tax': 'tax',
        'look up insurance': 'insurance',
        'search my notes about receipts': 'receipts',
        'show me notes about insurance': 'insurance',
        'notes containing allergy': 'allergy',
      };
      for (final entry in cases.entries) {
        final command = parser.parse(entry.key);
        expect(command, isA<SearchNotesCommand>(), reason: entry.key);
        expect(
          (command! as SearchNotesCommand).query,
          entry.value,
          reason: entry.key,
        );
      }
    });

    test('open note and open screen are distinct', () {
      for (final entry in <String, AssistantScreen>{
        'open notes': AssistantScreen.notes,
        'go to the notes tab': AssistantScreen.notes,
        'open assistant': AssistantScreen.assistant,
        'open settings': AssistantScreen.settings,
        'show settings page': AssistantScreen.settings,
        'switch to trash': AssistantScreen.trash,
        'open pinned notes': AssistantScreen.pinned,
        'open archived': AssistantScreen.archived,
      }.entries) {
        final command = parser.parse(entry.key);
        expect(command, isA<OpenScreenCommand>(), reason: entry.key);
        expect(
          (command! as OpenScreenCommand).screen,
          entry.value,
          reason: entry.key,
        );
      }

      for (final input in [
        'open Doctor visit',
        'open the note: Doctor visit',
        'open note titled Doctor visit',
        'edit Doctor visit',
        'show Doctor visit',
      ]) {
        final command = parser.parse(input);
        expect(command, isA<OpenNoteCommand>(), reason: input);
        expect(
          (command! as OpenNoteCommand).query,
          'Doctor visit',
          reason: input,
        );
      }
    });

    test('dial parses help and phone numbers', () {
      final help = parser.parse('call help');
      expect(help, isA<DialCommand>());
      expect((help! as DialCommand).help, isTrue);
      expect(parser.parse('dial the helpline number'), isA<DialCommand>());

      final number = parser.parse('dial +91 98765 43210');
      expect(number, isA<DialCommand>());
      final n = number! as DialCommand;
      expect(n.help, isFalse);
      expect(n.phoneNumber, '+91 98765 43210');

      final trailing = parser.parse('call 555-0100.');
      expect(trailing, isA<DialCommand>());
      expect((trailing! as DialCommand).phoneNumber, '555-0100');
    });

    test('unknown and empty input fall through', () {
      expect(parser.parse(''), isNull);
      expect(parser.parse('   '), isNull);
      expect(parser.parse('how do I back up my notes?'), isNull);
      expect(parser.parse('is my data private'), isNull);
      expect(parser.parse('call mom'), isNull);
      expect(parser.parse('dial 555-0100 ext 9'), isNull);
    });
  });
}
