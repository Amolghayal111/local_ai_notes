/// On-device intent-model metadata (Phase 4).
///
/// The model binary is never bundled. It is downloaded on explicit user
/// request into app storage, gated by device RAM, and verified by exact
/// size + SHA-256 before use. Only schema-validated, id-free actions may
/// come from this model (see `IntentModelService`).
class LocalModelSpec {
  const LocalModelSpec({
    required this.id,
    required this.displayName,
    required this.fileName,
    required this.url,
    required this.sha256,
    required this.sizeBytes,
  });

  final String id;
  final String displayName;
  final String fileName;
  final String url;
  final String sha256;
  final int sizeBytes;

  static const String sourceName = 'unsloth/Qwen3-0.6B-GGUF';
  static const String sourceRevision =
      '50968a4468ef4233ed78cd7c3de230dd1d61a56b';
  static const String licenseLabel = 'Apache-2.0';
}

/// The single shipped intent-model candidate.
abstract final class LocalModelCatalog {
  /// Qwen3-0.6B Q4_K_M GGUF (Apache-2.0). Size/SHA-256 are the pinned
  /// Hugging Face LFS metadata for [LocalModelSpec.sourceRevision]
  /// (checked 2026-12-29).
  static const LocalModelSpec intentModel = LocalModelSpec(
    id: 'qwen3-0.6b-q4',
    displayName: 'Qwen3 0.6B intent model (Q4)',
    fileName: 'Qwen3-0.6B-Q4_K_M.gguf',
    url:
        'https://huggingface.co/unsloth/Qwen3-0.6B-GGUF/resolve/'
        '50968a4468ef4233ed78cd7c3de230dd1d61a56b/Qwen3-0.6B-Q4_K_M.gguf',
    sha256: 'ac2d97712095a558e31573f62f466a3f9d93990898b0ec79d7c974c1780d524a',
    sizeBytes: 396705472,
  );

  /// Minimum total device RAM for downloading/using the intent model
  /// (nominal 6 GB class; reported totals are slightly below nominal).
  static const int minTotalMemoryBytes = 5000000000;
}
