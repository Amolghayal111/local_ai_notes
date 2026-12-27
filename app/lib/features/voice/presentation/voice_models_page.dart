import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/widgets/status_pill.dart';
import '../application/voice_models_state.dart';
import '../application/voice_providers.dart';
import '../domain/voice_model.dart';

/// Lazy download manager for on-device speech models.
///
/// Each model shows its size, checksum, license, download progress, and a
/// delete action. Nothing is fetched until the user taps Download.
class VoiceModelsPage extends ConsumerWidget {
  const VoiceModelsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final features = ref.watch(appConfigProvider).features;
    final state = ref.watch(voiceModelsControllerProvider);
    final controller = ref.read(voiceModelsControllerProvider.notifier);

    if (!features.voice) {
      return Scaffold(
        appBar: AppBar(title: const Text('On-device models')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Voice input is off in this build. On-device speech models are '
              'not available.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('On-device models')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.lock_outline,
                    size: 20,
                    color: scheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Download once, then dictate offline. Models are stored '
                      'only on this device. Your audio and transcripts are '
                      'never uploaded.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            for (final model in VoiceModelCatalog.models) ...[
              _ModelCard(
                spec: model,
                entry: state.entryFor(model.id),
                onDownload: () => unawaited(controller.download(model.id)),
                onCancel: () => unawaited(controller.cancelDownload(model.id)),
                onDelete: () async {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      title: const Text('Delete model?'),
                      content: Text(
                        'Delete ${model.displayName} '
                        '(${model.sizeLabel}) from this device? You can '
                        'download it again later.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () =>
                              Navigator.of(dialogContext).pop(false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          key: const ValueKey('confirm_delete_model_button'),
                          onPressed: () =>
                              Navigator.of(dialogContext).pop(true),
                          child: const Text('Delete'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed != true) {
                    return;
                  }
                  await controller.deleteModel(model.id);
                  await ref
                      .read(voiceSessionControllerProvider.notifier)
                      .onModelRemoved(model.id);
                },
              ),
              const SizedBox(height: 12),
            ],
            const SizedBox(height: 4),
            Text(
              'No model is bundled with the app. Files are downloaded over '
              'HTTPS from Hugging Face and must match the SHA-256 checksum '
              'before they are used. Model and runtime: whisper.cpp, MIT '
              'license.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModelCard extends StatelessWidget {
  const _ModelCard({
    required this.spec,
    required this.entry,
    required this.onDownload,
    required this.onCancel,
    required this.onDelete,
  });

  final VoiceModelSpec spec;
  final VoiceModelEntry entry;
  final VoidCallback onDownload;
  final VoidCallback onCancel;
  final Future<void> Function() onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      key: ValueKey('model_card_${spec.id}'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    spec.isMultilingual
                        ? Icons.translate_outlined
                        : Icons.graphic_eq_outlined,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              spec.displayName,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          StatusPill(
                            label: spec.badge,
                            tone: StatusTone.accent,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        spec.description,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '${spec.sizeLabel} (${_formatByteCount(spec.sizeBytes)} bytes) '
              '· ${spec.languageLabel}',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'License: ${VoiceModelSpec.licenseLabel} · Source: '
              '${VoiceModelSpec.sourceName}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'SHA-256: ${spec.sha256}',
              key: ValueKey('model_checksum_${spec.id}'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontFamily: 'monospace',
                fontSize: 11,
                height: 1.35,
              ),
            ),
            const Divider(height: 24),
            _buildStatus(context, theme, scheme),
          ],
        ),
      ),
    );
  }

  Widget _buildStatus(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
  ) {
    switch (entry.status) {
      case VoiceModelStatus.checking:
        return Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text('Checking…', style: theme.textTheme.bodySmall),
          ],
        );
      case VoiceModelStatus.notDownloaded:
        return Row(
          children: [
            Expanded(
              child: Text(
                'Not downloaded',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            FilledButton.tonalIcon(
              key: ValueKey('download_model_${spec.id}'),
              onPressed: onDownload,
              icon: const Icon(Icons.download_outlined),
              label: const Text('Download'),
            ),
          ],
        );
      case VoiceModelStatus.downloading:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LinearProgressIndicator(
              key: ValueKey('download_progress_${spec.id}'),
              value: entry.fraction,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${entry.percent}% · ${formatByteSize(entry.receivedBytes)}'
                    ' of ${formatByteSize(entry.totalBytes)}',
                    key: ValueKey('download_label_${spec.id}'),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  key: ValueKey('cancel_download_model_${spec.id}'),
                  onPressed: onCancel,
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ],
        );
      case VoiceModelStatus.failed:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _errorMessage(entry.error),
              key: ValueKey('model_error_${spec.id}'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.error,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                key: ValueKey('download_model_${spec.id}'),
                onPressed: onDownload,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ),
          ],
        );
      case VoiceModelStatus.deleting:
        return Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text('Deleting…', style: theme.textTheme.bodySmall),
          ],
        );
      case VoiceModelStatus.installed:
        return Row(
          children: [
            const StatusPill(
              label: 'Installed',
              tone: StatusTone.accent,
              icon: Icons.check_circle_outline,
            ),
            const Spacer(),
            OutlinedButton.icon(
              key: ValueKey('delete_model_${spec.id}'),
              onPressed: () => unawaited(onDelete()),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete'),
            ),
          ],
        );
    }
  }

  static String _errorMessage(VoiceModelError? error) {
    return switch (error) {
      VoiceModelError.network =>
        'Download failed. Check your connection and try again. '
            'Partial progress is kept so the download can resume.',
      VoiceModelError.checksum =>
        "The file didn't match its SHA-256 checksum and was discarded. "
            'Try downloading it again.',
      VoiceModelError.storage =>
        "Couldn't save the model on this device. Check free storage and "
            'try again.',
      _ => 'Download failed. Please try again.',
    };
  }

  static String _formatByteCount(int bytes) {
    final digits = bytes.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }
}
