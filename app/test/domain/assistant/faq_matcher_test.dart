import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/data/assistant/faq_repository.dart';
import 'package:local_ai_notes/domain/assistant/faq_item.dart';
import 'package:local_ai_notes/domain/assistant/faq_matcher.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<FaqItem> catalog;
  late FaqMatcher matcher;

  setUpAll(() async {
    final items = await BundledFaqRepository().load();
    catalog = items;
    matcher = FaqMatcher(items);
  });

  test('bundled FAQ asset loads with unique complete entries', () {
    expect(catalog.length, greaterThanOrEqualTo(18));
    final ids = catalog.map((item) => item.id).toList();
    expect(ids.toSet().length, ids.length);
    for (final item in catalog) {
      expect(item.question, isNotEmpty);
      expect(item.answer, isNotEmpty);
      expect(item.keywords, isNotEmpty);
    }
  });

  test('keyword matcher picks the expected FAQ for common questions', () {
    final cases = <String, String>{
      'Is my data private?': 'privacy',
      'Where are my notes stored?': 'storage',
      'Does the app work offline?': 'offline',
      'How do I back up my notes?': 'backup',
      'How do I import a backup?': 'import',
      'How do I delete or restore a note?': 'delete-note',
      'How do I delete all my data?': 'delete-all',
      'How do I pin or archive a note?': 'pin-archive',
      'How do I use tags?': 'tags',
      'How do I search my notes?': 'search',
      'What can the assistant do?': 'assistant-capabilities',
      'Does the assistant use the internet?': 'assistant-local',
      'Can I take voice notes?': 'voice',
      'Which languages are supported?': 'languages',
      'How do I contact support?': 'support',
      'Which phones are supported?': 'devices',
      'Is it free?': 'free',
      'How does the quick summary work?': 'summary',
      'How do I dial a number?': 'dial',
    };
    for (final entry in cases.entries) {
      final match = matcher.match(entry.key);
      expect(match, isNotNull, reason: entry.key);
      expect(match!.item.id, entry.value, reason: entry.key);
      expect(match.matchedKeywords, isNotEmpty, reason: entry.key);
    }
  });

  test('matches questions even without an exact keyword phrase', () {
    final match = matcher.match('Can I recover a deleted note from trash');
    expect(match, isNotNull);
    expect(match!.item.id, 'delete-note');
  });

  test('returns null for unrelated or empty text', () {
    expect(matcher.match(''), isNull);
    expect(matcher.match('   ...'), isNull);
    expect(matcher.match('Tell me a joke'), isNull);
    expect(matcher.match('Who won the cricket match yesterday?'), isNull);
    expect(matcher.match('quantum flux capacitor'), isNull);
  });

  test('tokenize lowercases and keeps alphanumeric words', () {
    expect(FaqMatcher.tokenize('Back-Up My Notes, 2x!'), {
      'back',
      'up',
      'my',
      'notes',
      '2x',
    });
  });

  test('FAQ catalog validation rejects malformed data', () {
    expect(() => parseFaqCatalog('not json'), throwsA(isA<FormatException>()));
    expect(() => parseFaqCatalog('[]'), throwsA(isA<FormatException>()));
    expect(
      () => parseFaqCatalog('{"locale":"hi","version":1,"items":[]}'),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => parseFaqCatalog('{"locale":"en","version":2,"items":[]}'),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => parseFaqCatalog('{"locale":"en","version":1,"items":[]}'),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => parseFaqCatalog(
        '{"locale":"en","version":1,"items":['
        '{"id":"a","question":"Q?","answer":"A","keywords":["x"]},'
        '{"id":"a","question":"Q2?","answer":"A2","keywords":["y"]}]}',
      ),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => parseFaqCatalog(
        '{"locale":"en","version":1,"items":['
        '{"id":"a","question":"Q?","answer":"A","keywords":[]}]}',
      ),
      throwsA(isA<FormatException>()),
    );
  });
}
