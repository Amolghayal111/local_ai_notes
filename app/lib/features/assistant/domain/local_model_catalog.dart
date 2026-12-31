/// On-device LLM metadata (Phase 4+).
///
/// Model binaries are never bundled. Catalog models are downloaded on
/// explicit user request into app storage, gated by device RAM, and
/// verified by exact size + SHA-256 before use. A user-supplied "custom"
/// GGUF (imported file or HTTPS URL) has no pinned checksum; it is checked
/// only for GGUF magic bytes before use. Only schema-validated, id-free
/// actions may come from a model (see `IntentModelService`).
///
/// The catalog is a curated snapshot checked against Hugging Face on
/// 2026-12-31 (the app itself works offline and never browses for models).
class LocalModelSpec {
  const LocalModelSpec({
    required this.id,
    required this.displayName,
    required this.fileName,
    required this.url,
    required this.sha256,
    required this.sizeBytes,
    required this.sourceName,
    required this.sourceRevision,
    required this.licenseLabel,
    required this.description,
    required this.minRamBytes,
  });

  final String id;
  final String displayName;
  final String fileName;
  final String url;

  /// Pinned SHA-256 (empty for the user-supplied custom model).
  final String sha256;

  /// Exact catalog size (0 for the custom model, meaning "any size").
  final int sizeBytes;
  final String sourceName;
  final String sourceRevision;
  final String licenseLabel;
  final String description;

  /// Minimum detected total RAM for downloading/using this model.
  final int minRamBytes;

  bool get isCustom => sha256.isEmpty;

  /// Human size like "378.3 MB" / "1.1 GB".
  String get sizeLabel => sizeBytes >= 1000000000
      ? '${(sizeBytes / 1000000000).toStringAsFixed(1)} GB'
      : '${(sizeBytes / 1048576).toStringAsFixed(1)} MB';
}

/// The single shipped intent-model candidate.
abstract final class LocalModelCatalog {
  /// Minimum total device RAM for any intent model (nominal 6 GB class;
  /// reported totals are slightly below nominal).
  static const int minTotalMemoryBytes = 5000000000;

  /// PRIMARY chat model: Notesmith-Lite-1.7B Q4_K_M GGUF, fine-tuned for
  /// structured notes (summary, topics, decisions, action items). Base
  /// model license is the LFM Open License v1.0 (Liquid AI; see
  /// THIRD_PARTY_NOTICES). Pinned HF revision verified 2026-12-31.
  static const LocalModelSpec intentModel = LocalModelSpec(
    id: 'notesmith-lite-1.7b-q4',
    displayName: 'Notesmith Lite 1.7B (Q4) — primary',
    fileName: 'Notesmith-Lite-1.7B-Q4_K_M.gguf',
    url:
        'https://huggingface.co/JayKayDude/Notesmith-Lite-1.7B-GGUF/resolve/'
        'd79b7278e640c3fe41881b66a60104fcc2bd9e1e/'
        'Notesmith-Lite-1.7B-Q4_K_M.gguf',
    sha256: 'c78b915d35c66828e4cb52f23fddf80c7c338c7acca9b462adbad935f5b2034a',
    sizeBytes: 1099627776,
    sourceName: 'JayKayDude/Notesmith-Lite-1.7B-GGUF',
    sourceRevision: 'd79b7278e640c3fe41881b66a60104fcc2bd9e1e',
    licenseLabel: 'LFM Open License v1.0',
    description:
        'Primary for notes: structured summaries, decisions, action items. '
        'Needs 6 GB+ RAM detected.',
    minRamBytes: 6000000000,
  );

  /// Qwen3-0.6B Q4_K_M GGUF (Apache-2.0) — the fastest/lightest model.
  static const LocalModelSpec qwen3_06b = LocalModelSpec(
    id: 'qwen3-0.6b-q4',
    displayName: 'Qwen3 0.6B (Q4)',
    fileName: 'Qwen3-0.6B-Q4_K_M.gguf',
    url:
        'https://huggingface.co/unsloth/Qwen3-0.6B-GGUF/resolve/'
        '50968a4468ef4233ed78cd7c3de230dd1d61a56b/Qwen3-0.6B-Q4_K_M.gguf',
    sha256: 'ac2d97712095a558e31573f62f466a3f9d93990898b0ec79d7c974c1780d524a',
    sizeBytes: 396705472,
    sourceName: 'unsloth/Qwen3-0.6B-GGUF',
    sourceRevision: '50968a4468ef4233ed78cd7c3de230dd1d61a56b',
    licenseLabel: 'Apache-2.0',
    description: 'Fastest. Best for intent actions and short summaries.',
    minRamBytes: minTotalMemoryBytes,
  );

  /// Qwen2.5-1.5B-Instruct Q4_K_M GGUF (Apache-2.0, official Qwen repo).
  static const LocalModelSpec qwen25_15b = LocalModelSpec(
    id: 'qwen2.5-1.5b-q4',
    displayName: 'Qwen2.5 1.5B Instruct (Q4)',
    fileName: 'qwen2.5-1.5b-instruct-q4_k_m.gguf',
    url:
        'https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/'
        '91cad51170dc346986eccefdc2dd33a9da36ead9/'
        'qwen2.5-1.5b-instruct-q4_k_m.gguf',
    sha256: '6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e',
    sizeBytes: 1117320736,
    sourceName: 'Qwen/Qwen2.5-1.5B-Instruct-GGUF',
    sourceRevision: '91cad51170dc346986eccefdc2dd33a9da36ead9',
    licenseLabel: 'Apache-2.0',
    description:
        'Better summaries and answers. Needs about 6 GB+ RAM detected.',
    minRamBytes: 6000000000,
  );

  /// Qwen3-1.7B Q4_K_M GGUF (Apache-2.0) — strongest catalog model.
  static const LocalModelSpec qwen3_17b = LocalModelSpec(
    id: 'qwen3-1.7b-q4',
    displayName: 'Qwen3 1.7B (Q4)',
    fileName: 'Qwen3-1.7B-Q4_K_M.gguf',
    url:
        'https://huggingface.co/unsloth/Qwen3-1.7B-GGUF/resolve/'
        'd7f544eead698dbd1f15126ef60b45a1e1933222/Qwen3-1.7B-Q4_K_M.gguf',
    sha256: 'b139949c5bd74937ad8ed8c8cf3d9ffb1e99c866c823204dc42c0d91fa181897',
    sizeBytes: 1107409472,
    sourceName: 'unsloth/Qwen3-1.7B-GGUF',
    sourceRevision: 'd7f544eead698dbd1f15126ef60b45a1e1933222',
    licenseLabel: 'Apache-2.0',
    description: 'Strongest summaries/answers here. Needs 6 GB+ RAM detected.',
    minRamBytes: 6000000000,
  );

  /// Slot for a user-imported or URL-downloaded GGUF (no pinned checksum).
  static const LocalModelSpec customModel = LocalModelSpec(
    id: 'custom',
    displayName: 'Your GGUF model',
    fileName: 'custom-model.gguf',
    url: '',
    sha256: '',
    sizeBytes: 0,
    sourceName: 'Imported / URL',
    sourceRevision: '',
    licenseLabel: 'Check the source license',
    description: 'Any chat GGUF that fits your phone RAM (see info).',
    minRamBytes: minTotalMemoryBytes,
  );

  /// All pinned catalog models, smallest first (primary included).
  static const List<LocalModelSpec> models = [
    qwen3_06b,
    intentModel,
    qwen25_15b,
    qwen3_17b,
  ];

  static LocalModelSpec? byId(String id) {
    for (final model in models) {
      if (model.id == id) {
        return model;
      }
    }
    return id == customModel.id ? customModel : null;
  }

  /// Whether [spec] fits a phone with [ramBytes] total RAM.
  static bool fitsRam(LocalModelSpec spec, int? ramBytes) =>
      ramBytes != null && ramBytes >= spec.minRamBytes;

  /// The strongest catalog model that fits [ramBytes], or `null` when even
  /// the smallest model does not fit (smart search still works then).
  static LocalModelSpec? recommendedForRam(int? ramBytes) {
    LocalModelSpec? best;
    for (final model in models) {
      if (fitsRam(model, ramBytes)) {
        best = model;
      }
    }
    return best;
  }
}
