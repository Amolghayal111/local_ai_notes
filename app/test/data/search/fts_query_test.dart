import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/data/search/fts_query.dart';

void main() {
  group('buildFtsQuery', () {
    test('returns an empty string when there are no searchable tokens', () {
      expect(buildFtsQuery(''), '');
      expect(buildFtsQuery('   '), '');
      expect(buildFtsQuery('*** !!!'), '');
    });

    test('lowercases tokens and adds prefix matching', () {
      expect(buildFtsQuery('Doctor'), '"doctor"*');
      expect(buildFtsQuery('annual  checkup'), '"annual"* AND "checkup"*');
    });

    test('quotes FTS operators and drops punctuation', () {
      expect(
        buildFtsQuery('milk AND (eggs) OR "bread"*'),
        '"milk"* AND "and"* AND "eggs"* AND "or"* AND "bread"*',
      );
      expect(buildFtsQuery('café-notes_2'), '"café"* AND "notes_2"*');
    });
  });
}
