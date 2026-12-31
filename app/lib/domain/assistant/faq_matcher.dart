import '../search/text_embedding.dart';
import 'faq_item.dart';

/// One FAQ match from [FaqMatcher].
class FaqMatch {
  const FaqMatch({
    required this.item,
    required this.score,
    required this.matchedKeywords,
  });

  final FaqItem item;
  final double score;
  final List<String> matchedKeywords;
}

/// Keyword-first local FAQ matcher with a semantic backstop (Phase 4).
///
/// Deterministic and fast: tokenizes the question, weights curated keyword
/// phrases higher than question-word overlap, and returns the best match only
/// when it clears a small minimum signal threshold. TF-IDF cosine similarity
/// over question+keywords+tags additionally boosts matches and can accept a
/// match on its own when it is strong (typos, joined words).
class FaqMatcher {
  FaqMatcher(List<FaqItem> items)
    : _items = List.unmodifiable(items),
      _semanticIndex = SemanticTextIndex.build(
        items
            .map(
              (item) =>
                  '${item.question} ${item.keywords.join(' ')} '
                  '${item.tags.join(' ')}',
            )
            .toList(growable: false),
      );

  final List<FaqItem> _items;
  final SemanticTextIndex _semanticIndex;

  /// Minimum semantic cosine for a semantic-only FAQ match.
  static const double semanticThreshold = 0.45;

  static final RegExp _tokenPattern = RegExp(r'[a-z0-9]+');

  static const Set<String> _stopWords = {
    'a',
    'about',
    'am',
    'an',
    'and',
    'app',
    'apps',
    'are',
    'as',
    'at',
    'be',
    'been',
    'being',
    'but',
    'by',
    'can',
    'could',
    'did',
    'do',
    'does',
    'for',
    'from',
    'had',
    'has',
    'have',
    'here',
    'how',
    'i',
    'if',
    'in',
    'into',
    'is',
    'it',
    'its',
    'just',
    'me',
    'might',
    'must',
    'my',
    'of',
    'on',
    'or',
    'our',
    'please',
    'shall',
    'should',
    'so',
    'than',
    'that',
    'the',
    'their',
    'them',
    'then',
    'there',
    'these',
    'they',
    'this',
    'those',
    'to',
    'too',
    'us',
    'very',
    'want',
    'was',
    'we',
    'were',
    'what',
    'when',
    'where',
    'which',
    'who',
    'whom',
    'why',
    'will',
    'with',
    'would',
    'you',
    'your',
  };

  /// Lowercased word tokens (`a-z0-9`).
  static Set<String> tokenize(String value) {
    return _tokenPattern
        .allMatches(value.toLowerCase())
        .map((match) => match.group(0)!)
        .toSet();
  }

  FaqMatch? match(String query) {
    final queryTokens = tokenize(query);
    if (queryTokens.isEmpty) {
      return null;
    }
    final contentTokens = queryTokens.difference(_stopWords);
    final semanticScores = _semanticIndex.similarities(query);
    final semanticCoverages = _semanticIndex.fuzzyCoverages(query);

    FaqMatch? best;
    for (var itemIndex = 0; itemIndex < _items.length; itemIndex++) {
      final item = _items[itemIndex];
      final matchedKeywords = <String>[];
      var keywordScore = 0.0;
      for (final keyword in item.keywords) {
        final keywordTokens = _tokenPattern
            .allMatches(keyword.toLowerCase())
            .map((match) => match.group(0)!)
            .toList();
        if (keywordTokens.isEmpty) {
          continue;
        }
        final hasAll = keywordTokens.every(queryTokens.contains);
        if (!hasAll) {
          continue;
        }
        matchedKeywords.add(keyword);
        keywordScore += 1.0 + 0.5 * (keywordTokens.length - 1).clamp(0, 2);
      }

      final questionTokens = tokenize(item.question).difference(_stopWords);
      final matchedQuestion = questionTokens.intersection(contentTokens);
      final coverage = questionTokens.isEmpty
          ? 0.0
          : matchedQuestion.length / questionTokens.length;

      final semantic = itemIndex < semanticScores.length
          ? semanticScores[itemIndex]
          : 0.0;
      final fuzzyCoverage = itemIndex < semanticCoverages.length
          ? semanticCoverages[itemIndex]
          : 0.0;
      final hasKeywordSignal = keywordScore > 0;
      final hasQuestionSignal = matchedQuestion.length >= 2 && coverage >= 0.5;
      final hasSemanticSignal =
          semantic >= semanticThreshold || fuzzyCoverage >= 0.6;
      if (!hasKeywordSignal && !hasQuestionSignal && !hasSemanticSignal) {
        continue;
      }

      final score =
          keywordScore +
          0.5 * matchedQuestion.length +
          0.6 * coverage +
          2.0 * semantic +
          1.5 * fuzzyCoverage;
      if (best == null || score > best.score) {
        best = FaqMatch(
          item: item,
          score: score,
          matchedKeywords: List.unmodifiable(matchedKeywords),
        );
      }
    }
    return best;
  }
}
