import 'package:material_ui/material_ui.dart';

import '../domain/voice_model.dart';

/// Shows the small "which models work" help dialog (top-right info button).
Future<void> showVoiceModelInfoDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Which models work?'),
      content: const VoiceModelInfoContent(),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

/// Compact can/cannot-do instructions for every speech model family.
///
/// Only the three whisper.cpp GGML models in [VoiceModelCatalog] run in
/// this app. Telegram TinyASR packs are documented here because they look
/// attractive (tiny, fast, strong Hindi scores) but cannot be used: they
/// need their own GPL-3.0 Rust runtime, are not whisper.cpp `.bin` files,
/// and have no Flutter plugin.
class VoiceModelInfoContent extends StatelessWidget {
  const VoiceModelInfoContent({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(height: 1.4);
    final heading = style?.copyWith(fontWeight: FontWeight.w700);
    final muted = style?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    Widget line(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text(text, style: style),
    );

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Works in this app (whisper.cpp .bin only):', style: heading),
          line(
            '✓ Tiny English — ggml-tiny.en.bin · '
            '${VoiceModelCatalog.tinyEnglish.sizeLabel} · English only, fastest.',
          ),
          line(
            '✓ Base English — ggml-base.en.bin · '
            '${VoiceModelCatalog.baseEnglish.sizeLabel} · English only, '
            'better accuracy.',
          ),
          line(
            '✓ Small Multilingual — ggml-small-q5_1.bin · '
            '${VoiceModelCatalog.smallMultilingual.sizeLabel} · English + '
            'Hindi + many languages (auto). Slowest; best on 6 GB+ phones.',
          ),
          const SizedBox(height: 8),
          Text('Hindi:', style: heading),
          line(
            'Only Small Multilingual understands Hindi. The two English '
            'models cannot understand Hindi speech.',
          ),
          const SizedBox(height: 8),
          Text('Does NOT work here (rejected):', style: heading),
          line(
            '✗ Telegram TinyASR (.tzf.gz / .gguf packs, incl. the community '
            'audio.cpp GGUF): smaller and strong Hindi scores on paper, '
            'but needs its own GPL-3.0 runtime (Rust / audio.cpp Zipformer) '
            '— not whisper.cpp, no Flutter plugin. This app only ships '
            'permissive (MIT/BSD/Apache) components, so TinyASR cannot be '
            'used unless that policy changes.',
          ),
          line(
            '✗ .safetensors, .pt/.pth and .onnx ASR models: wrong format '
            'for this engine.',
          ),
          line(
            '✗ Any .bin whose name, size or SHA-256 does not exactly match '
            'the model you picked.',
          ),
          const SizedBox(height: 8),
          Text('Two ways to add a model:', style: heading),
          line(
            '1. Import from storage: pick the exact .bin file above '
            '(download it yourself first, e.g. from ggerganov/whisper.cpp '
            'on Hugging Face).',
          ),
          line(
            '2. Download from URL: use the official link on each model, '
            'or paste your own HTTPS link for that exact model file.',
          ),
          const SizedBox(height: 8),
          Text(
            'Nothing is uploaded; model files stay only on this device.',
            style: muted,
          ),
        ],
      ),
    );
  }
}

/// Small top-right info button that opens [showVoiceModelInfoDialog].
class VoiceModelInfoButton extends StatelessWidget {
  const VoiceModelInfoButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: const ValueKey('voice_model_info_button'),
      tooltip: 'Which models work?',
      icon: const Icon(Icons.info_outline),
      onPressed: () => showVoiceModelInfoDialog(context),
    );
  }
}
