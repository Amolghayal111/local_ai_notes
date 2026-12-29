/// Speech model metadata for the Phase 3 Voice MVP.
///
/// Model binaries are never bundled in the app. Each entry describes a
/// lazily downloadable, checksum-pinned whisper.cpp GGML file.
class VoiceModelSpec {
  const VoiceModelSpec({
    required this.id,
    required this.displayName,
    required this.fileName,
    required this.url,
    required this.sha256,
    required this.sizeBytes,
    required this.languageTag,
    required this.languageLabel,
    required this.badge,
    required this.description,
  });

  /// Stable in-app identifier (also used in logs and widget keys).
  final String id;

  /// User-facing short name.
  final String displayName;

  /// File name inside app storage.
  final String fileName;

  /// Pinned HTTPS download URL.
  final String url;

  /// Expected lowercase SHA-256 of the complete file.
  final String sha256;

  /// Exact upstream file size in bytes.
  final int sizeBytes;

  /// Language hint passed to whisper.cpp (`en`, or `auto` for multilingual).
  final String languageTag;

  /// Short language coverage label.
  final String languageLabel;

  /// Short tier badge (Fast, Balanced, Multilingual).
  final String badge;

  /// One-line description of the trade-off.
  final String description;

  /// Whether the model can recognize languages other than English.
  bool get isMultilingual => languageTag == 'auto';

  /// Whether this model can understand Hindi speech.
  ///
  /// Only the multilingual model can; the English-only models cannot, and
  /// Hindi audio given to them produces wrong or empty transcripts.
  bool get supportsHindi => isMultilingual;

  /// Short "can / cannot do" line shown on the Voice page for this model.
  String get capabilityLabel => isMultilingual
      ? 'Can: English, Hindi and many other languages (auto-detect)'
      : 'Can: English only. Cannot: Hindi or other languages';

  /// Size label using binary units (1 MB = 1024 * 1024 bytes).
  String get sizeLabel => formatByteSize(sizeBytes);

  /// Compact checksum shown in the model manager.
  String get shortChecksum =>
      '${sha256.substring(0, 8)}…${sha256.substring(sha256.length - 6)}';

  /// Fixed attribution shown next to each downloadable model.
  static const String sourceName = 'ggerganov/whisper.cpp';
  static const String sourceRevision =
      '5359861c739e955e79d9a303bcbc70fb988958b1';
  static const String licenseLabel = 'MIT';
}

/// Formats a byte count with binary units for UI labels.
String formatByteSize(int bytes) {
  const int kib = 1024;
  const int mib = 1024 * 1024;
  const int gib = 1024 * 1024 * 1024;
  if (bytes >= gib) {
    return '${(bytes / gib).toStringAsFixed(1)} GB';
  }
  if (bytes >= mib) {
    return '${(bytes / mib).toStringAsFixed(1)} MB';
  }
  if (bytes >= kib) {
    return '${(bytes / kib).toStringAsFixed(0)} KB';
  }
  return '$bytes B';
}

/// Checksum-pinned speech models offered by the Voice MVP.
///
/// Sizes and SHA-256 values are the Hugging Face LFS metadata for the pinned
/// revision of `ggerganov/whisper.cpp` (checked 2026-12-27). The upstream
/// repository is MIT-licensed; no model file is included in this repository or
/// in the built app.
abstract final class VoiceModelCatalog {
  static String _pinnedUrl(String fileName) {
    return 'https://huggingface.co/${VoiceModelSpec.sourceName}/resolve/'
        '${VoiceModelSpec.sourceRevision}/$fileName';
  }

  /// Fast English-only model (~74 MB). Good default for short notes.
  static final VoiceModelSpec tinyEnglish = VoiceModelSpec(
    id: 'tiny-en',
    displayName: 'Tiny English',
    fileName: 'ggml-tiny.en.bin',
    url: _pinnedUrl('ggml-tiny.en.bin'),
    sha256: '921e4cf8686fdd993dcd081a5da5b6c365bfde1162e72b08d75ac75289920b1f',
    sizeBytes: 77704715,
    languageTag: 'en',
    languageLabel: 'English only',
    badge: 'Fast',
    description:
        'Fastest. English only — Hindi and other languages will not work.',
  );

  /// Balanced English-only model (~141 MB) with better accuracy.
  static final VoiceModelSpec baseEnglish = VoiceModelSpec(
    id: 'base-en',
    displayName: 'Base English',
    fileName: 'ggml-base.en.bin',
    url: _pinnedUrl('ggml-base.en.bin'),
    sha256: 'a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002',
    sizeBytes: 147964211,
    languageTag: 'en',
    languageLabel: 'English only',
    badge: 'Balanced',
    description:
        'Better English accuracy, slower than Tiny. English only — Hindi '
        'will not work.',
  );

  /// Multilingual 5-bit quantized small model (~181 MB), including Hindi.
  static final VoiceModelSpec smallMultilingual = VoiceModelSpec(
    id: 'small-multi',
    displayName: 'Small Multilingual',
    fileName: 'ggml-small-q5_1.bin',
    url: _pinnedUrl('ggml-small-q5_1.bin'),
    sha256: 'ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb',
    sizeBytes: 190085487,
    languageTag: 'auto',
    languageLabel: 'Multilingual (incl. Hindi)',
    badge: 'Multilingual',
    description:
        'Can: English, Hindi and many other languages (auto-detect). '
        'Heaviest and slowest; best on 6 GB+ phones; 5-bit quantized.',
  );

  /// Stable display order used by the UI and selection fallback.
  static final List<VoiceModelSpec> models = List.unmodifiable([
    tinyEnglish,
    baseEnglish,
    smallMultilingual,
  ]);

  /// Looks up a model by [id], or returns `null` when unknown.
  static VoiceModelSpec? byId(String id) {
    for (final model in models) {
      if (model.id == id) {
        return model;
      }
    }
    return null;
  }
}
