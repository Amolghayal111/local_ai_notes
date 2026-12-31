import 'dart:math' as math;

/// Local sparse text embeddings for semantic matching (Phase 4).
///
/// Documents and queries are embedded as TF-IDF vectors over word
/// unigrams/bigrams plus character 3/4-grams, and compared with cosine
/// similarity in `[0, 1]`. This is fully offline and deterministic, needs
/// no model download, and handles typos and Indic scripts better than
/// exact-token matching (character n-grams are script-agnostic). It is
/// deliberately not a neural embedding model: a downloaded multilingual
/// embedding model (e.g. multilingual-e5-small via ONNX) can replace this
/// index later behind the same call sites without UI changes.
class SemanticTextIndex {
  SemanticTextIndex._(
    this._docVectors,
    this._docNorms,
    this._idf,
    this._docTokens,
  );

  /// Builds an index over [documents] (already-extracted plain text).
  factory SemanticTextIndex.build(List<String> documents) {
    final countsPerDoc = documents.map(features).toList(growable: false);
    final tokensPerDoc = documents
        .map((doc) => _tokens(doc).toSet())
        .toList(growable: false);
    final docFrequency = <String, int>{};
    for (final counts in countsPerDoc) {
      for (final feature in counts.keys) {
        docFrequency[feature] = (docFrequency[feature] ?? 0) + 1;
      }
    }
    final total = documents.length;
    final idf = <String, double>{
      for (final entry in docFrequency.entries)
        entry.key: _idfValue(entry.value, total),
    };
    final vectors = <Map<String, double>>[];
    final norms = <double>[];
    for (final counts in countsPerDoc) {
      final vector = _weight(counts, idf, total);
      vectors.add(vector);
      norms.add(_norm(vector));
    }
    return SemanticTextIndex._(vectors, norms, idf, tokensPerDoc);
  }

  final List<Map<String, double>> _docVectors;
  final List<double> _docNorms;
  final Map<String, double> _idf;
  final List<Set<String>> _docTokens;

  int get documentCount => _docVectors.length;

  /// Cosine similarity of [query] against every indexed document, in the
  /// same order as the documents passed to [build]. Empty when the index
  /// has no documents or the query has no features.
  List<double> similarities(String query) {
    if (_docVectors.isEmpty) {
      return const [];
    }
    final queryVector = _weight(features(query), _idf, _docVectors.length);
    final queryNorm = _norm(queryVector);
    if (queryNorm == 0) {
      return List<double>.filled(_docVectors.length, 0);
    }
    return List<double>.generate(_docVectors.length, (index) {
      final docNorm = _docNorms[index];
      if (docNorm == 0) {
        return 0;
      }
      final docVector = _docVectors[index];
      var dot = 0.0;
      // Iterate the smaller side.
      if (queryVector.length <= docVector.length) {
        queryVector.forEach((feature, queryValue) {
          final docValue = docVector[feature];
          if (docValue != null) {
            dot += queryValue * docValue;
          }
        });
      } else {
        docVector.forEach((feature, docValue) {
          final queryValue = queryVector[feature];
          if (queryValue != null) {
            dot += queryValue * docValue;
          }
        });
      }
      final score = dot / (queryNorm * docNorm);
      return score < 0 ? 0.0 : (score > 1 ? 1.0 : score);
    }, growable: false);
  }

  /// Cosine similarity of [query] against document [index].
  double similarity(int index, String query) {
    final scores = similarities(query);
    return index < 0 || index >= scores.length ? 0 : scores[index];
  }

  /// Fraction of distinct query tokens that fuzzy-match some token in each
  /// document (edit-distance similarity >= [tokenMatchThreshold]), in
  /// document order. This catches typos and joined words that cosine over
  /// long documents dilutes, and rejects queries whose terms are split
  /// across different documents.
  List<double> fuzzyCoverages(String query) {
    if (_docTokens.isEmpty) {
      return const [];
    }
    final queryTokens = _tokens(query).toSet();
    if (queryTokens.isEmpty) {
      return List<double>.filled(_docTokens.length, 0);
    }
    return List<double>.generate(_docTokens.length, (index) {
      final docTokens = _docTokens[index];
      if (docTokens.isEmpty) {
        return 0;
      }
      var matched = 0;
      for (final queryToken in queryTokens) {
        if (_bestTokenSimilarity(queryToken, docTokens) >=
            tokenMatchThreshold) {
          matched++;
        }
      }
      return matched / queryTokens.length;
    }, growable: false);
  }

  /// Minimum normalized token similarity for a fuzzy token match.
  static const double tokenMatchThreshold = 0.55;

  static double _bestTokenSimilarity(String token, Set<String> candidates) {
    var best = 0.0;
    for (final candidate in candidates) {
      if (candidate == token) {
        return 1;
      }
      // Cheap length-difference prune: similarity cannot beat the bound.
      final maxLength = token.length > candidate.length
          ? token.length
          : candidate.length;
      if (best > 0 &&
          (maxLength == 0 ||
              1 - (token.length - candidate.length).abs() / maxLength <=
                  best)) {
        continue;
      }
      final similarity = _tokenSimilarity(token, candidate);
      if (similarity > best) {
        best = similarity;
        if (best == 1) {
          break;
        }
      }
    }
    return best;
  }

  static double _tokenSimilarity(String a, String b) {
    if (a.isEmpty || b.isEmpty) {
      return 0;
    }
    if (a == b) {
      return 1;
    }
    final maxLength = a.length > b.length ? a.length : b.length;
    final distance = _levenshtein(a, b);
    return 1 - distance / maxLength;
  }

  static int _levenshtein(String a, String b) {
    final aRunes = a.runes.toList(growable: false);
    final bRunes = b.runes.toList(growable: false);
    var previous = List<int>.generate(bRunes.length + 1, (i) => i);
    for (var i = 1; i <= aRunes.length; i++) {
      final current = List<int>.filled(bRunes.length + 1, 0)..[0] = i;
      for (var j = 1; j <= bRunes.length; j++) {
        final substitution =
            previous[j - 1] + (aRunes[i - 1] == bRunes[j - 1] ? 0 : 1);
        final deletion = previous[j] + 1;
        final insertion = current[j - 1] + 1;
        var best = substitution < deletion ? substitution : deletion;
        if (insertion < best) {
          best = insertion;
        }
        current[j] = best;
      }
      previous = current;
    }
    return previous[bRunes.length];
  }

  static double _idfValue(int docFrequency, int totalDocuments) {
    return math.log((totalDocuments + 1) / (docFrequency + 1)) + 1;
  }

  static Map<String, double> _weight(
    Map<String, int> counts,
    Map<String, double> idf,
    int totalDocuments,
  ) {
    final unseenIdf = _idfValue(0, totalDocuments);
    return Map<String, double>.unmodifiable({
      for (final entry in counts.entries)
        entry.key: (1 + math.log(entry.value)) * (idf[entry.key] ?? unseenIdf),
    });
  }

  static double _norm(Map<String, double> vector) {
    var sum = 0.0;
    for (final value in vector.values) {
      sum += value * value;
    }
    return math.sqrt(sum);
  }

  static final RegExp _tokenPattern = RegExp(r'[\p{L}\p{N}]+', unicode: true);

  static List<String> _tokens(String text) => _tokenPattern
      .allMatches(text.toLowerCase())
      .map((match) => match.group(0)!)
      .where((token) => token.isNotEmpty)
      .toList(growable: false);

  /// Feature counts for [text]: word unigrams/bigrams (`w:`/`b:`) and
  /// character 3/4-grams (`c:`) of every token. Lowercased, Unicode-aware.
  static Map<String, int> features(String text) {
    final tokens = _tokens(text);
    final counts = <String, int>{};
    void add(String feature) {
      counts[feature] = (counts[feature] ?? 0) + 1;
    }

    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      add('w:$token');
      if (i + 1 < tokens.length) {
        add('b:$token ${tokens[i + 1]}');
      }
      final runes = token.runes.toList(growable: false);
      for (final size in const [3, 4]) {
        if (runes.length < size) {
          continue;
        }
        for (var start = 0; start + size <= runes.length; start++) {
          add('c:${String.fromCharCodes(runes.sublist(start, start + size))}');
        }
      }
    }
    return counts;
  }
}
