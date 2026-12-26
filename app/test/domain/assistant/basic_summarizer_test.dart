import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/domain/assistant/basic_summarizer.dart';

void main() {
  group('BasicSummarizer', () {
    test('extracts key points, action items, keywords, and word count', () {
      const body =
          'Annual checkup with Dr. Patel is scheduled for Friday. '
          'Bring your insurance card and ID. '
          'The clinic is near the market.\n\n'
          '[ ] Book blood test\n'
          'Todo: Ask about allergy medicine\n'
          '[ ] Book blood test\n'
          'More notes about insurance and the clinic and the doctor.';

      final summary = BasicSummarizer.summarize(body);

      expect(summary.isEmpty, isFalse);
      expect(summary.keyPoints, [
        'Annual checkup with Dr. Patel is scheduled for Friday.',
        'Bring your insurance card and ID.',
        'The clinic is near the market.',
      ]);
      expect(summary.actionItems, [
        'Book blood test',
        'Ask about allergy medicine',
      ]);
      expect(summary.keywords, containsAll(['insurance', 'clinic']));
      expect(summary.keywords, hasLength(4));
      expect(summary.wordCount, greaterThan(20));
    });

    test('empty and whitespace-only bodies are empty', () {
      final empty = BasicSummarizer.summarize('');
      expect(empty.isEmpty, isTrue);
      expect(empty.wordCount, 0);
      expect(empty.keyPoints, isEmpty);
      expect(empty.actionItems, isEmpty);
      expect(empty.keywords, isEmpty);

      final whitespace = BasicSummarizer.summarize('   \n\t  ');
      expect(whitespace.isEmpty, isTrue);
      expect(whitespace.wordCount, 0);
    });

    test('does not invent content and handles too-short notes', () {
      final tiny = BasicSummarizer.summarize('ok');
      expect(tiny.wordCount, 1);
      expect(tiny.keyPoints, isEmpty);
      expect(tiny.actionItems, isEmpty);
      expect(tiny.keywords, isEmpty);
      expect(tiny.isEmpty, isTrue);

      final oneLine = BasicSummarizer.summarize('Call the plumber tomorrow.');
      expect(oneLine.keyPoints, ['Call the plumber tomorrow.']);
      expect(oneLine.actionItems, isEmpty);
    });

    test('recognizes checkbox variants and caps action items', () {
      const body = '''
- [ ] One
* [ ] Two
[ ] Three
todo: Four
task - Five
ACTION ITEM: Six
''';
      final summary = BasicSummarizer.summarize(body);
      expect(summary.actionItems, ['One', 'Two', 'Three', 'Four', 'Five']);
      expect(summary.actionItems, hasLength(BasicSummarizer.maxActionItems));
      expect(summary.keyPoints, isEmpty);
    });

    test('caps key points and total key-point length', () {
      final long = List.generate(
        6,
        (index) =>
            'Sentence number $index has plenty of useful words to count.',
      ).join(' ');
      final summary = BasicSummarizer.summarize(long);
      expect(summary.keyPoints, hasLength(BasicSummarizer.maxKeyPoints));
      expect(
        summary.keyPoints.join(' ').length,
        lessThanOrEqualTo(BasicSummarizer.maxKeyPointChars),
      );
      expect(BasicSummarizer.maxKeyPoints, 3);
    });

    test('clips a single oversized first sentence', () {
      final longSentence = '${'word ' * 80}end.';
      final summary = BasicSummarizer.summarize(longSentence);
      expect(summary.keyPoints, hasLength(1));
      expect(
        summary.keyPoints.single.length,
        lessThanOrEqualTo(BasicSummarizer.maxKeyPointChars),
      );
      expect(summary.keyPoints.single, endsWith('…'));
    });
  });
}
