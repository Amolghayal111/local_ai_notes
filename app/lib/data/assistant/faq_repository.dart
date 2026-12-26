import 'dart:convert';

import 'package:flutter/services.dart';

import '../../domain/assistant/faq_item.dart';

/// Source of the bundled offline FAQ guide.
abstract interface class FaqRepository {
  Future<List<FaqItem>> load();
}

/// Loads the FAQ guide that ships inside the app bundle.
///
/// Only tiny text assets are bundled (no models). The guide works with no
/// network connection and is validated when loaded.
class BundledFaqRepository implements FaqRepository {
  BundledFaqRepository({this.bundle, this.assetPath = defaultAsset});

  static const String defaultAsset = 'assets/faq/faq_en.json';

  final AssetBundle? bundle;
  final String assetPath;

  @override
  Future<List<FaqItem>> load() async {
    // The asset is small and read once by the provider that caches the parsed
    // guide, so skip Flutter's cross-zone string cache here.
    final raw = await (bundle ?? rootBundle).loadString(
      assetPath,
      cache: false,
    );
    return parseFaqCatalog(raw);
  }
}

/// Parses and validates the bundled FAQ JSON catalog.
///
/// Throws [FormatException] for malformed JSON, unsupported versions, missing
/// fields, or duplicate IDs.
List<FaqItem> parseFaqCatalog(String source) {
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    throw const FormatException('FAQ catalog is not valid JSON');
  }
  if (decoded is! Map<String, Object?>) {
    throw const FormatException('FAQ catalog must be a JSON object');
  }
  if (decoded['locale'] != 'en') {
    throw const FormatException('FAQ catalog locale must be "en"');
  }
  if (decoded['version'] != 1) {
    throw const FormatException('FAQ catalog version must be 1');
  }
  final rawItems = decoded['items'];
  if (rawItems is! List || rawItems.isEmpty) {
    throw const FormatException('FAQ catalog must contain a non-empty "items"');
  }
  final items = <FaqItem>[];
  final ids = <String>{};
  for (final rawItem in rawItems) {
    if (rawItem is! Map<String, Object?>) {
      throw const FormatException('Each FAQ item must be a JSON object');
    }
    final item = FaqItem.fromJson(rawItem);
    if (!ids.add(item.id)) {
      throw const FormatException('FAQ item IDs must be unique');
    }
    items.add(item);
  }
  return List.unmodifiable(items);
}
