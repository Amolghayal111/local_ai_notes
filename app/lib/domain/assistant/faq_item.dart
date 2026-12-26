/// One bundled FAQ entry from the offline assistant guide.
class FaqItem {
  const FaqItem({
    required this.id,
    required this.question,
    required this.answer,
    required this.keywords,
    this.tags = const [],
  });

  factory FaqItem.fromJson(Map<String, Object?> json) {
    final id = _requiredString(json, 'id', maxLength: 64);
    final question = _requiredString(json, 'question', maxLength: 200);
    final answer = _requiredString(json, 'answer', maxLength: 4000);
    final rawKeywords = json['keywords'];
    if (rawKeywords is! List || rawKeywords.isEmpty) {
      throw const FormatException(
        'FAQ item "keywords" must be a non-empty list',
      );
    }
    final keywords = <String>[];
    for (final raw in rawKeywords) {
      if (raw is! String || raw.trim().isEmpty) {
        throw const FormatException(
          'FAQ item "keywords" must contain non-empty strings',
        );
      }
      keywords.add(raw.trim().toLowerCase());
    }
    var tags = const <String>[];
    final rawTags = json['tags'];
    if (rawTags != null) {
      if (rawTags is! List) {
        throw const FormatException('FAQ item "tags" must be a list');
      }
      tags = List.unmodifiable(
        rawTags.map((tag) {
          if (tag is! String || tag.trim().isEmpty) {
            throw const FormatException(
              'FAQ item "tags" must contain non-empty strings',
            );
          }
          return tag.trim().toLowerCase();
        }),
      );
    }
    return FaqItem(
      id: id,
      question: question,
      answer: answer,
      keywords: List.unmodifiable(keywords),
      tags: tags,
    );
  }

  final String id;
  final String question;
  final String answer;
  final List<String> keywords;
  final List<String> tags;

  static String _requiredString(
    Map<String, Object?> json,
    String field, {
    required int maxLength,
  }) {
    final raw = json[field];
    if (raw is! String) {
      throw FormatException('FAQ item "$field" must be a string');
    }
    final value = raw.trim();
    if (value.isEmpty) {
      throw FormatException('FAQ item "$field" must not be empty');
    }
    if (value.length > maxLength) {
      throw FormatException('FAQ item "$field" is too long');
    }
    return value;
  }
}
