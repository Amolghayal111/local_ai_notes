/// Result of a deterministic, extractive "quick summary" of a note body.
class BasicSummary {
  const BasicSummary({
    required this.keyPoints,
    required this.actionItems,
    required this.keywords,
    required this.wordCount,
    required this.isEmpty,
  });

  /// First meaningful sentences from the note (never invented).
  final List<String> keyPoints;

  /// To-do / action lines found in the note.
  final List<String> actionItems;

  /// Most frequent meaningful words.
  final List<String> keywords;

  final int wordCount;
  final bool isEmpty;
}

/// Offline, extractive summarizer used by the assistant's `summarize` command.
///
/// It only selects and counts existing text: first sentences, to-do lines, and
/// frequent words. It does not generate new wording and needs no model.
class BasicSummarizer {
  const BasicSummarizer._();

  static const int maxKeyPoints = 3;
  static const int maxKeyPointChars = 260;
  static const int maxActionItems = 5;
  static const int maxKeywords = 4;
  static const int minSentenceWords = 3;

  static final RegExp _checkboxLine = RegExp(r'^(?:[-*•]\s*)?\[\s?\]\s*(.+)$');
  static final RegExp _actionPrefix = RegExp(
    r'^(?:todo|to-do|to do|action(?: item)?|task)\s*[:\-]\s*(.+)$',
    caseSensitive: false,
  );
  static final RegExp _bulletPrefix = RegExp(r'^[-*•]\s+');
  static final RegExp _word = RegExp(r"[A-Za-z0-9']+");
  static final RegExp _keywordWord = RegExp(r"^[a-z][a-z'-]{3,}$");
  static final RegExp _sentenceSplit = RegExp(r'(?<=[.!?])\s+');
  static final RegExp _abbreviation = RegExp(
    r'\b(?:Dr|Mr|Mrs|Ms|Prof|Sr|Jr|St|vs|etc|No)\.',
    caseSensitive: false,
  );
  static const String _protectedDot = '\u2024';

  static const Set<String> _stopWords = {
    'about',
    'after',
    'again',
    'all',
    'also',
    'and',
    'any',
    'are',
    'because',
    'been',
    'before',
    'being',
    'but',
    'can',
    'could',
    'did',
    'does',
    'doing',
    'done',
    'each',
    'for',
    'from',
    'had',
    'has',
    'have',
    'her',
    'here',
    'hers',
    'him',
    'his',
    'how',
    'into',
    'its',
    'just',
    'like',
    'make',
    'many',
    'more',
    'most',
    'much',
    'must',
    'need',
    'not',
    'now',
    'off',
    'once',
    'only',
    'other',
    'our',
    'out',
    'over',
    'own',
    'same',
    'she',
    'should',
    'some',
    'such',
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
    'through',
    'too',
    'under',
    'until',
    'very',
    'was',
    'were',
    'what',
    'when',
    'where',
    'which',
    'while',
    'who',
    'will',
    'with',
    'would',
    'you',
    'your',
  };

  static BasicSummary summarize(String body) {
    final trimmed = body.trim();
    final words = _word.allMatches(trimmed).length;
    if (trimmed.isEmpty) {
      return const BasicSummary(
        keyPoints: [],
        actionItems: [],
        keywords: [],
        wordCount: 0,
        isEmpty: true,
      );
    }

    final lines = trimmed
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    final actionItems = _extractActionItems(lines);
    final contentLines = lines
        .where((line) => !_isActionLine(line))
        .map((line) => line.replaceFirst(_bulletPrefix, '').trim())
        .where((line) => line.isNotEmpty)
        .toList();

    final keyPoints = _extractKeyPoints(contentLines.join(' '));
    final keywords = _extractKeywords(contentLines.join(' '));

    return BasicSummary(
      keyPoints: keyPoints,
      actionItems: actionItems,
      keywords: keywords,
      wordCount: words,
      isEmpty: keyPoints.isEmpty && actionItems.isEmpty,
    );
  }

  static bool _isActionLine(String line) {
    return _checkboxLine.hasMatch(line) || _actionPrefix.hasMatch(line);
  }

  static List<String> _extractActionItems(List<String> lines) {
    final items = <String>[];
    for (final line in lines) {
      final match =
          _checkboxLine.firstMatch(line) ?? _actionPrefix.firstMatch(line);
      if (match == null) {
        continue;
      }
      final item = match.group(1)!.trim().replaceFirst(RegExp(r'[.!?]+$'), '');
      if (item.isEmpty || items.contains(item)) {
        continue;
      }
      items.add(item);
      if (items.length >= maxActionItems) {
        break;
      }
    }
    return List.unmodifiable(items);
  }

  static List<String> _extractKeyPoints(String content) {
    if (content.trim().isEmpty) {
      return const [];
    }
    // Keep common abbreviations like "Dr. Patel" inside one sentence.
    final protected = content.replaceAllMapped(
      _abbreviation,
      (match) => match.group(0)!.replaceAll('.', _protectedDot),
    );
    final sentences = protected
        .split(_sentenceSplit)
        .map((sentence) => sentence.replaceAll(_protectedDot, '.').trim())
        .where(
          (sentence) => _word.allMatches(sentence).length >= minSentenceWords,
        )
        .toList();
    final points = <String>[];
    var used = 0;
    for (final sentence in sentences) {
      if (points.length >= maxKeyPoints) {
        break;
      }
      final remaining = maxKeyPointChars - used;
      if (points.isEmpty) {
        final clipped = sentence.length > maxKeyPointChars
            ? '${sentence.substring(0, maxKeyPointChars - 1).trimRight()}…'
            : sentence;
        points.add(clipped);
        used = clipped.length;
        continue;
      }
      // Leave room for a space between sentences.
      if (sentence.length + 1 > remaining) {
        continue;
      }
      points.add(sentence);
      used += sentence.length + 1;
    }
    return List.unmodifiable(points);
  }

  static List<String> _extractKeywords(String content) {
    final counts = <String, int>{};
    final order = <String, int>{};
    final words = _word.allMatches(content.toLowerCase());
    var index = 0;
    for (final match in words) {
      final word = match.group(0)!;
      index += 1;
      if (!_keywordWord.hasMatch(word) || _stopWords.contains(word)) {
        continue;
      }
      counts[word] = (counts[word] ?? 0) + 1;
      order.putIfAbsent(word, () => index);
    }
    if (counts.isEmpty) {
      return const [];
    }
    final ranked = counts.keys.toList()
      ..sort((a, b) {
        final byCount = counts[b]!.compareTo(counts[a]!);
        if (byCount != 0) {
          return byCount;
        }
        return order[a]!.compareTo(order[b]!);
      });
    return List.unmodifiable(ranked.take(maxKeywords));
  }
}
