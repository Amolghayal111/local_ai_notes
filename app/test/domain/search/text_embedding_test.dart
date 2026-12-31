import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/domain/search/text_embedding.dart';

void main() {
  group('SemanticTextIndex', () {
    test('ranks the closest document highest for an exact query', () {
      final index = SemanticTextIndex.build(const [
        'Doctor visit bring insurance card',
        'Grocery list milk eggs bread',
        'Birthday gift ideas for mother',
      ]);

      final scores = index.similarities('insurance card for the doctor');
      expect(scores, hasLength(3));
      expect(scores[0], greaterThan(scores[1]));
      expect(scores[0], greaterThan(scores[2]));
      expect(scores[0], greaterThan(0.15));
      expect(index.similarity(0, 'insurance card'), greaterThan(0));
      expect(index.similarity(99, 'insurance card'), 0);
    });

    test('still matches with a typo and with joined words', () {
      final index = SemanticTextIndex.build(const [
        'Doctor visit bring insurance card',
        'Grocery list milk eggs bread',
      ]);

      final typo = index.similarities('insurence crd');
      expect(typo[0], greaterThan(typo[1]));
      expect(typo[0], greaterThan(0.15));

      final joined = index.similarities('insurancecard');
      expect(joined[0], greaterThan(joined[1]));
      expect(joined[0], greaterThan(0.15));
    });

    test('handles Devanagari (Hindi) text without an English tokenizer', () {
      final index = SemanticTextIndex.build(const [
        'नमस्ते दोस्त कैसे हो',
        'किराना सूची दूध अंडे ब्रेड',
      ]);

      final scores = index.similarities('दोस्त कैसे हो');
      expect(scores[0], greaterThan(scores[1]));
      expect(scores[0], greaterThan(0.2));
    });

    test('empty index and featureless queries return zeros', () {
      expect(SemanticTextIndex.build(const []).similarities('hello'), isEmpty);

      final index = SemanticTextIndex.build(const ['hello world']);
      expect(index.similarities('!!! ???'), [0.0]);
      expect(SemanticTextIndex.build(const ['']).similarities('hello'), [0.0]);
    });

    test('features include words, bigrams, and character grams', () {
      final counts = SemanticTextIndex.features('Hello world');
      expect(counts['w:hello'], 1);
      expect(counts['w:world'], 1);
      expect(counts['b:hello world'], 1);
      expect(counts.keys.any((key) => key.startsWith('c:hel')), isTrue);
      expect(counts.keys.any((key) => key.startsWith('c:worl')), isTrue);
    });

    test('fuzzy coverage requires a majority of query tokens to match', () {
      final index = SemanticTextIndex.build(const [
        'Doctor visit bring insurance card',
        'Groceries milk eggs bread',
      ]);

      // Both typo tokens fuzzy-match the doctor note only.
      final typo = index.fuzzyCoverages('insurence crd');
      expect(typo[0], 1);
      expect(typo[1], lessThanOrEqualTo(0.5));

      // Split terms: each note matches only half the query.
      final split = index.fuzzyCoverages('insurance eggs');
      expect(split[0], lessThanOrEqualTo(0.5));
      expect(split[1], lessThanOrEqualTo(0.5));

      expect(index.fuzzyCoverages('!!!'), [0.0, 0.0]);
    });

    test('documents with no shared terms score near zero', () {
      final index = SemanticTextIndex.build(const [
        'quantum flux capacitor',
        'banana smoothie recipe',
      ]);
      final scores = index.similarities('banana');
      expect(scores[1], greaterThan(scores[0]));
    });
  });
}
