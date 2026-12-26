/// Converts free-form user text into a safe FTS5 MATCH expression.
///
/// Each token becomes a quoted prefix term joined with `AND`, so punctuation
/// and FTS operators typed by the user cannot break the query.
final RegExp _tokenPattern = RegExp(r'[\p{L}\p{N}_]+', unicode: true);

String buildFtsQuery(String input) {
  final tokens = _tokenPattern
      .allMatches(input)
      .map((match) => match.group(0)!.toLowerCase())
      .where((token) => token.isNotEmpty)
      .toList(growable: false);
  if (tokens.isEmpty) {
    return '';
  }
  return tokens.map((token) => '"$token"*').join(' AND ');
}
