import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/domain/assistant/assistant_action.dart';

void main() {
  group('AssistantAction', () {
    test('round-trips strict create_note JSON and normalizes tags', () {
      final action = AssistantAction.fromJson({
        'action': 'create_note',
        'title': '  Grocery list  ',
        'body': 'Milk and eggs',
        'tags': [' #Food ', 'food', 'Home  cooking'],
      });

      expect(action.type, AssistantActionType.createNote);
      expect(action.title, 'Grocery list');
      expect(action.body, 'Milk and eggs');
      expect(action.tags, ['food', 'home cooking']);
      expect(action.requiresConfirmation, isTrue);
      expect(action.isDestructive, isFalse);
      expect(action.toJson(), {
        'action': 'create_note',
        'title': 'Grocery list',
        'body': 'Milk and eggs',
        'tags': ['food', 'home cooking'],
      });
      expect(AssistantAction.fromJson(action.toJson()).title, 'Grocery list');
    });

    test('create_note defaults optional body and tags', () {
      final action = AssistantAction.fromJson({
        'action': 'create_note',
        'title': 'Ideas',
      });
      expect(action.body, '');
      expect(action.tags, isEmpty);
      expect(action.toJson()['tags'], isEmpty);
    });

    test('update_note keeps an explicit empty tags list for clearing', () {
      final action = AssistantAction.fromJson({
        'action': 'update_note',
        'note_id': 'note-1',
        'tags': <Object?>[],
      });
      expect(action.tags, isEmpty);
      expect(action.tagsSpecified, isTrue);
      expect(action.toJson(), {
        'action': 'update_note',
        'note_id': 'note-1',
        'tags': <String>[],
      });
      final reparsed = AssistantAction.fromJson(action.toJson());
      expect(reparsed.tagsSpecified, isTrue);
      expect(reparsed.tags, isEmpty);
    });

    test('update_note from the factory validates only changes present', () {
      final rename = AssistantAction.updateNote(
        noteId: 'note-1',
        title: 'New title',
      ).validated();
      expect(rename.title, 'New title');
      expect(rename.toJson().containsKey('body'), isFalse);
      expect(rename.toJson().containsKey('tags'), isFalse);

      final clearTags = AssistantAction.updateNote(
        noteId: 'note-1',
        tags: const [],
      ).validated();
      expect(clearTags.tagsSpecified, isTrue);
      expect(clearTags.toJson()['tags'], isEmpty);
    });

    test('confirmation and destructive flags match the action type', () {
      final actions = <AssistantAction>[
        AssistantAction.createNote(title: 'A'),
        AssistantAction.updateNote(noteId: 'n1', title: 'B'),
        AssistantAction.appendToNote(noteId: 'n1', text: 'more'),
        AssistantAction.searchNotes(query: 'doctor'),
        AssistantAction.deleteNote(noteId: 'n1'),
        AssistantAction.summarizeNote(noteId: 'n1'),
        AssistantAction.dialPhone(phoneNumber: '555-0100'),
        AssistantAction.openScreen(screen: AssistantScreen.notes),
      ];
      expect(actions.map((action) => action.requiresConfirmation), [
        true,
        true,
        true,
        false,
        true,
        false,
        true,
        false,
      ]);
      expect(actions.map((action) => action.isDestructive), [
        false,
        false,
        false,
        false,
        true,
        false,
        true,
        false,
      ]);
      for (final action in actions) {
        expect(action.validated().type, action.type);
      }
    });

    test('accepts valid phone formats and open_screen targets', () {
      for (final phone in ['555-0100', '+91 98765 43210', '(555) 010 0100']) {
        final action = AssistantAction.fromJson({
          'action': 'dial_phone',
          'phone': phone,
        });
        expect(action.phoneNumber, phone);
        expect(action.type, AssistantActionType.dialPhone);
      }
      for (final screen in AssistantScreen.values) {
        final action = AssistantAction.fromJson({
          'action': 'open_screen',
          'screen': screen.wireName,
        });
        expect(action.screen, screen);
      }
    });

    test('rejects unknown actions and unknown fields', () {
      expect(
        () => AssistantAction.fromJson({'action': 'drop_database'}),
        throwsA(isA<ActionSchemaException>()),
      );
      expect(
        () => AssistantAction.fromJson({'title': 'no action'}),
        throwsA(isA<ActionSchemaException>()),
      );
      expect(
        () => AssistantAction.fromJson({
          'action': 'create_note',
          'title': 'Note',
          'is_pinned': true,
        }),
        throwsA(isA<ActionSchemaException>()),
      );
      expect(
        () => AssistantAction.fromJson({
          'action': 'delete_note',
          'note_id': 'n1',
          'force': true,
        }),
        throwsA(isA<ActionSchemaException>()),
      );
    });

    test('rejects missing fields and wrong types', () {
      expect(
        () => AssistantAction.fromJson({'action': 'create_note'}),
        throwsA(isA<ActionSchemaException>()),
      );
      expect(
        () => AssistantAction.fromJson({'action': 'create_note', 'title': 42}),
        throwsA(isA<ActionSchemaException>()),
      );
      expect(
        () => AssistantAction.fromJson({
          'action': 'create_note',
          'title': 'Note',
          'body': null,
        }),
        throwsA(isA<ActionSchemaException>()),
      );
      expect(
        () => AssistantAction.fromJson({
          'action': 'create_note',
          'title': 'Note',
          'tags': 'tag',
        }),
        throwsA(isA<ActionSchemaException>()),
      );
      expect(
        () => AssistantAction.fromJson({
          'action': 'update_note',
          'note_id': 'n1',
        }),
        throwsA(isA<ActionSchemaException>()),
      );
      expect(
        () => AssistantAction.fromJson({
          'action': 'update_note',
          'note_id': 'n1',
          'title': null,
        }),
        throwsA(isA<ActionSchemaException>()),
      );
      expect(
        () => AssistantAction.fromJson({'action': 'search_notes'}),
        throwsA(isA<ActionSchemaException>()),
      );
      expect(
        () => AssistantAction.fromJson({'action': 'open_screen', 'screen': 1}),
        throwsA(isA<ActionSchemaException>()),
      );
    });

    test('rejects blank or oversized text fields', () {
      expect(
        () =>
            AssistantAction.fromJson({'action': 'create_note', 'title': '   '}),
        throwsA(isA<ActionSchemaException>()),
      );
      expect(
        () => AssistantAction.fromJson({
          'action': 'create_note',
          'title': 'x' * (AssistantAction.maxTitleLength + 1),
        }),
        throwsA(isA<ActionSchemaException>()),
      );
      expect(
        () => AssistantAction.fromJson({
          'action': 'append_to_note',
          'note_id': 'n1',
          'text': '   ',
        }),
        throwsA(isA<ActionSchemaException>()),
      );
      expect(
        () => AssistantAction.fromJson({
          'action': 'append_to_note',
          'note_id': 'n1',
          'text': 'x' * (AssistantAction.maxTextLength + 1),
        }),
        throwsA(isA<ActionSchemaException>()),
      );
      expect(
        () => AssistantAction.fromJson({
          'action': 'create_note',
          'title': 'Note',
          'tags': ['ok', '   '],
        }),
        throwsA(isA<ActionSchemaException>()),
      );
      expect(
        () => AssistantAction.fromJson({
          'action': 'create_note',
          'title': 'Note',
          'tags': [
            for (var i = 0; i <= AssistantAction.maxTags; i += 1) 'tag$i',
          ],
        }),
        throwsA(isA<ActionSchemaException>()),
      );
    });

    test('rejects invalid phone numbers and unknown screens', () {
      for (final phone in [
        '',
        'abc',
        '12',
        '1234567890123456',
        '+1 555 0100 ext 9',
        '++5550100',
      ]) {
        expect(
          () => AssistantAction.fromJson({
            'action': 'dial_phone',
            'phone': phone,
          }),
          throwsA(isA<ActionSchemaException>()),
          reason: phone,
        );
      }
      expect(
        () => AssistantAction.fromJson({
          'action': 'open_screen',
          'screen': 'homescreen',
        }),
        throwsA(isA<ActionSchemaException>()),
      );
    });
  });
}
