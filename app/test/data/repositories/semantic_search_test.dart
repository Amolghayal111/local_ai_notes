import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/domain/entities/note.dart';

import '../../helpers/test_app.dart';

void main() {
  group('semantic search fallback in DriftNotesRepository', () {
    late TestHarness harness;

    setUp(() async {
      harness = createTestHarness();
      await harness.repository.createNote(
        title: 'Doctor visit',
        body: 'Bring insurance card and reports',
      );
      await harness.repository.createNote(
        title: 'Grocery list',
        body: 'Milk eggs bread',
      );
    });

    Future<List<String>> titlesFor(String query) async {
      final rows = await harness.repository
          .watchNotes(view: NotesView.active, query: query)
          .first;
      return rows.map((row) => row.note.title).toList();
    }

    test('exact FTS search still works first', () async {
      expect(await titlesFor('insurance'), ['Doctor visit']);
    });

    test('a typo still finds the note via the semantic fallback', () async {
      final titles = await titlesFor('insurence crd');
      expect(titles, contains('Doctor visit'));
      expect(titles, isNot(contains('Grocery list')));
    });

    test('joined words still find the note via character grams', () async {
      final titles = await titlesFor('insurancecard');
      expect(titles, contains('Doctor visit'));
    });

    test('unrelated and punctuation-only queries return nothing', () async {
      expect(await titlesFor('quantum flux'), isEmpty);
      expect(await titlesFor('!!! ???'), isEmpty);
    });
  });
}
