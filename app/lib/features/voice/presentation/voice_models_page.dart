import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/widgets/status_pill.dart';
import '../application/voice_models_state.dart';
import '../application/voice_providers.dart';
import '../domain/voice_model.dart';
import 'voice_model_info.dart';

/// How the user gets a speech model onto this device.
enum _ModelSource { importFile, fromUrl }

/// Lazy download manager for on-device speech models.
///
/// Two side-by-side options add a model: **Import from storage** (copy a
/// whisper.cpp `.bin` file the user already downloaded) or **Download from
/// URL** (official HTTPS link, or a pasted HTTPS link). Either way the file
/// must match the catalog size + SHA-256 before it can be used. Nothing is
/// fetched until the user taps Import/Download.
class VoiceModelsPage extends ConsumerStatefulWidget {
  const VoiceModelsPage({super.key});

  @override
  ConsumerState<VoiceModelsPage> createState() => _VoiceModelsPageState();
}

class _VoiceModelsPageState extends ConsumerState<VoiceModelsPage> {
  _ModelSource _source = _ModelSource.fromUrl;
  final TextEditingController _customUrlController = TextEditingController();
  String _customUrlModelId = VoiceModelCatalog.tinyEnglish.id;
  String? _customUrlError;

  @override
  void dispose() {
    _customUrlController.dispose();
    super.dispose();
  }

  Future<void> _importModel(String modelId) async {
    String? path;
    try {
      path = await ref.read(voiceModelFilePickerProvider).pickModelFile();
    } catch (_) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not read that file. Try picking it again.'),
        ),
      );
      return;
    }
    if (path == null || !mounted) {
      return;
    }
    await ref
        .read(voiceModelsControllerProvider.notifier)
        .importModel(modelId, path);
  }

  void _downloadFromCustomUrl() {
    final uri = Uri.tryParse(_customUrlController.text.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        !uri.hasAuthority ||
        uri.path.isEmpty) {
      setState(
        () =>
            _customUrlError = 'Paste a full HTTPS link (starts with https://).',
      );
      return;
    }
    setState(() => _customUrlError = null);
    unawaited(
      ref
          .read(voiceModelsControllerProvider.notifier)
          .download(_customUrlModelId, url: uri),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final features = ref.watch(appConfigProvider).features;
    final state = ref.watch(voiceModelsControllerProvider);
    final controller = ref.read(voiceModelsControllerProvider.notifier);

    if (!features.voice) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('On-device models'),
          actions: const [VoiceModelInfoButton()],
        ),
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
      appBar: AppBar(
        title: const Text('On-device models'),
        actions: const [VoiceModelInfoButton()],
      ),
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
                      'Import a model from this device, or download it '
                      'once — then dictate offline. Models are stored only '
                      'on this device. Your audio and transcripts are never '
                      'uploaded.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _buildSourceSelector(theme, scheme),
            const SizedBox(height: 8),
            Text(
              _source == _ModelSource.importFile
                  ? 'Tap Import on a model, then pick its exact .bin file '
                        'from storage. Name, size and SHA-256 are checked. '
                        'TinyASR (.tzf.gz/.gguf), .safetensors and ONNX '
                        'files will not work here.'
                  : 'Downloads the official file for each model over '
                        'HTTPS, or paste your own HTTPS link below. The '
                        'SHA-256 checksum is always checked.',
              key: const ValueKey('model_source_hint_text'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            if (_source == _ModelSource.fromUrl) ...[
              const SizedBox(height: 12),
              _buildCustomUrlCard(theme, scheme),
            ],
            const SizedBox(height: 12),
            for (final model in VoiceModelCatalog.models) ...[
              _ModelCard(
                spec: model,
                entry: state.entryFor(model.id),
                source: _source,
                onDownload: () => unawaited(controller.download(model.id)),
                onImport: () => unawaited(_importModel(model.id)),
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
              'No model is bundled with the app. Import a file you '
              'downloaded yourself, or download it over HTTPS — either '
              'way the file must match the SHA-256 checksum before it is '
              'used. Model and runtime: whisper.cpp, MIT license.',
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

  Widget _buildSourceSelector(ThemeData theme, ColorScheme scheme) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _SourceOption(
              optionKey: const ValueKey('model_source_import_option'),
              icon: Icons.folder_open_outlined,
              title: 'Import from storage',
              subtitle: 'Pick a .bin file you already have',
              selected: _source == _ModelSource.importFile,
              onTap: () => setState(() => _source = _ModelSource.importFile),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _SourceOption(
              optionKey: const ValueKey('model_source_url_option'),
              icon: Icons.download_outlined,
              title: 'Download from URL',
              subtitle: 'Official link, or paste your own',
              selected: _source == _ModelSource.fromUrl,
              onTap: () => setState(() => _source = _ModelSource.fromUrl),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomUrlCard(ThemeData theme, ColorScheme scheme) {
    return Card(
      key: const ValueKey('custom_url_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Download from your own URL',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Paste an HTTPS link to the exact file for the model picked '
              'below. Size and SHA-256 are checked, so a link to a '
              'different file will be rejected.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final model in VoiceModelCatalog.models)
                  ChoiceChip(
                    key: ValueKey('custom_url_model_${model.id}'),
                    label: Text(model.displayName),
                    selected: _customUrlModelId == model.id,
                    onSelected: (_) =>
                        setState(() => _customUrlModelId = model.id),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('custom_model_url_field'),
              controller: _customUrlController,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: 'HTTPS model URL',
                hintText: 'https://…/ggml-tiny.en.bin',
                prefixIcon: const Icon(Icons.link_outlined),
                errorText: _customUrlError,
              ),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                key: const ValueKey('custom_url_download_button'),
                onPressed: _downloadFromCustomUrl,
                icon: const Icon(Icons.download_outlined),
                label: const Text('Download from URL'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SourceOption extends StatelessWidget {
  const _SourceOption({
    required this.optionKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final ValueKey<String> optionKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: selected
          ? scheme.primaryContainer
          : scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: optionKey,
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: selected
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(height: 8),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: selected
                      ? scheme.onPrimaryContainer
                      : scheme.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: selected
                      ? scheme.onPrimaryContainer
                      : scheme.onSurfaceVariant,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModelCard extends StatelessWidget {
  const _ModelCard({
    required this.spec,
    required this.entry,
    required this.source,
    required this.onDownload,
    required this.onImport,
    required this.onCancel,
    required this.onDelete,
  });

  final VoiceModelSpec spec;
  final VoiceModelEntry entry;
  final _ModelSource source;
  final VoidCallback onDownload;
  final VoidCallback onImport;
  final VoidCallback onCancel;
  final Future<void> Function() onDelete;

  bool get _isImportMode => source == _ModelSource.importFile;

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
              '${spec.fileName} · ${spec.sizeLabel} '
              '(${_formatByteCount(spec.sizeBytes)} bytes) '
              '· ${spec.languageLabel}',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              spec.capabilityLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.35,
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
                _isImportMode ? 'Not on this device' : 'Not downloaded',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            if (_isImportMode)
              FilledButton.tonalIcon(
                key: ValueKey('import_model_${spec.id}'),
                onPressed: onImport,
                icon: const Icon(Icons.folder_open_outlined),
                label: const Text('Import file'),
              )
            else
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
      case VoiceModelStatus.importing:
        return Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(
              'Importing… copying and checking the file',
              key: ValueKey('import_label_${spec.id}'),
              style: theme.textTheme.bodySmall,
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
              child: _isImportMode
                  ? FilledButton.tonalIcon(
                      key: ValueKey('import_model_${spec.id}'),
                      onPressed: onImport,
                      icon: const Icon(Icons.folder_open_outlined),
                      label: const Text('Import file'),
                    )
                  : FilledButton.tonalIcon(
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

  String _errorMessage(VoiceModelError? error) {
    return switch (error) {
      VoiceModelError.network =>
        'Download failed. Check your connection and try again. '
            'Partial progress is kept so the download can resume.',
      VoiceModelError.checksum =>
        "The file didn't match its SHA-256 checksum and was discarded. "
            'Try downloading it again.',
      VoiceModelError.importMismatch =>
        'That file does not match this model (name, size and SHA-256). '
            'Pick the exact file shown above, e.g. ${spec.fileName}. '
            'TinyASR (.tzf.gz/.gguf), .safetensors and ONNX files will '
            'not work in this app.',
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
