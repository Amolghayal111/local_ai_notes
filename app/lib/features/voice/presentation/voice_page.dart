import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/router/app_routes.dart';
import '../../../data/providers/notes_providers.dart';
import '../../../domain/entities/note.dart';
import '../../settings/application/settings_controller.dart';
import '../application/voice_models_controller.dart';
import '../application/voice_models_state.dart';
import '../application/voice_providers.dart';
import '../application/voice_session_controller.dart';
import '../application/voice_session_state.dart';
import 'voice_model_info.dart';

/// Voice MVP: hold-to-talk dictation, transcript editing, and saving the
/// result as a local note. Shown when `FEATURE_VOICE` is enabled (default)
/// and capture also follows the in-memory Voice input switch (default on).
class VoicePage extends ConsumerStatefulWidget {
  const VoicePage({super.key});

  @override
  ConsumerState<VoicePage> createState() => _VoicePageState();
}

class _VoicePageState extends ConsumerState<VoicePage>
    with WidgetsBindingObserver {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _transcriptController = TextEditingController();
  int _seenTranscriptRevision = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _applyTranscript(ref.read(voiceSessionControllerProvider));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _titleController.dispose();
    _transcriptController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(
        ref.read(voiceSessionControllerProvider.notifier).cancelRecording(),
      );
    }
  }

  void _applyTranscript(VoiceSessionState session) {
    if (session.transcriptRevision == _seenTranscriptRevision) {
      return;
    }
    _seenTranscriptRevision = session.transcriptRevision;
    final transcript = session.transcript;
    if (transcript == null) {
      return;
    }
    _transcriptController.text = transcript;
    if (_titleController.text.trim().isEmpty) {
      _titleController.text = _suggestTitle(transcript);
    }
  }

  static String _suggestTitle(String transcript) {
    final firstLine = transcript.split('\n').first.trim();
    final withoutTrailing = firstLine.replaceAll(RegExp(r'[.!?,;:]+$'), '');
    final words = withoutTrailing
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty) {
      return 'Voice note';
    }
    var title = words.take(8).join(' ');
    if (title.length > 48) {
      title = title.substring(0, 48).trimRight();
    }
    return title.isEmpty ? 'Voice note' : title;
  }

  void _discard() {
    if (_saving) {
      return;
    }
    _titleController.clear();
    _transcriptController.clear();
    ref.read(voiceSessionControllerProvider.notifier).discardTranscript();
  }

  Future<void> _save() async {
    if (_saving) {
      return;
    }
    final transcript = _transcriptController.text.trim();
    if (transcript.isEmpty) {
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        const SnackBar(content: Text('Add some text before saving.')),
      );
      return;
    }
    setState(() => _saving = true);
    final logger = ref.read(appLoggerProvider);
    try {
      final repository = await ref.read(notesRepositoryProvider.future);
      final note = await repository.createNote(
        title: _titleController.text.trim(),
        body: transcript,
        source: NoteSource.voice,
      );
      logger.info('voice.note_saved', {'feature': 'voice', 'status': 'ok'});
      if (!mounted) {
        return;
      }
      _titleController.clear();
      _transcriptController.clear();
      ref.read(voiceSessionControllerProvider.notifier).discardTranscript();
      setState(() => _saving = false);
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Saved to Notes'),
          action: SnackBarAction(
            label: 'Open',
            onPressed: () {
              if (mounted) {
                context.push(AppRoutes.noteEditor(note.id));
              }
            },
          ),
        ),
      );
    } catch (error, stackTrace) {
      logger.error(
        'voice.note_save_failed',
        error,
        stackTrace,
        data: {'feature': 'voice'},
      );
      if (!mounted) {
        return;
      }
      setState(() => _saving = false);
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        const SnackBar(
          content: Text("Couldn't save your note. Your text is still here."),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final features = ref.watch(appConfigProvider).features;

    if (!features.voice) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Voice note'),
          actions: const [VoiceModelInfoButton()],
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Voice input is off in this build.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    final voiceInputOn = ref.watch(
      settingsControllerProvider.select((settings) => settings.voiceEnabled),
    );
    final session = ref.watch(voiceSessionControllerProvider);
    final sessionController = ref.read(voiceSessionControllerProvider.notifier);
    final modelsState = ref.watch(voiceModelsControllerProvider);
    final modelsController = ref.read(voiceModelsControllerProvider.notifier);

    ref.listen<VoiceSessionState>(voiceSessionControllerProvider, (_, next) {
      _applyTranscript(next);
    });

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Voice note'),
            Text(
              'On-device dictation',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: const [VoiceModelInfoButton()],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _PrivacyBanner(
              text:
                  'Audio is transcribed on this device, then discarded. '
                  'Nothing is recorded to a file or uploaded.',
            ),
            const SizedBox(height: 12),
            if (!voiceInputOn)
              _EnableVoiceCard(
                onEnable: () => ref
                    .read(settingsControllerProvider.notifier)
                    .setVoiceEnabled(true),
              )
            else ...[
              _buildModelCard(
                context,
                theme,
                scheme,
                modelsState,
                modelsController,
              ),
              const SizedBox(height: 12),
              if (session.isReviewing)
                _buildReviewCard(theme, scheme, session)
              else
                _buildCaptureCard(
                  context,
                  theme,
                  scheme,
                  session,
                  sessionController,
                  hasInstalledModel: modelsState.installedModels.isNotEmpty,
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildModelCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    VoiceModelsState modelsState,
    VoiceModelsController modelsController,
  ) {
    final installed = modelsState.installedModels;
    final selected =
        modelsState.selectedModel ??
        (installed.isEmpty ? null : installed.first);

    return Card(
      key: const ValueKey('voice_model_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: modelsState.isChecking && installed.isEmpty
            ? Row(
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Checking downloaded models…',
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              )
            : selected == null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.download_for_offline_outlined,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'No speech model yet',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Download a model once, then dictate without '
                              'internet. Models are 74–181 MB and live only on '
                              'this device. English-only models cannot '
                              'understand Hindi — choose Small Multilingual '
                              'for Hindi.',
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
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonalIcon(
                      key: const ValueKey('voice_choose_model_button'),
                      onPressed: () => context.push(AppRoutes.models),
                      icon: const Icon(Icons.download_outlined),
                      label: const Text('Choose a model'),
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.graphic_eq,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Speech model ready',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${selected.displayName} · ${selected.sizeLabel}'
                              ' · ${selected.languageLabel}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              selected.capabilityLabel,
                              key: const ValueKey(
                                'voice_model_capability_label',
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('voice_manage_models_button'),
                        onPressed: () => context.push(AppRoutes.models),
                        child: const Text('Manage'),
                      ),
                    ],
                  ),
                  if (installed.length > 1) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final model in installed)
                          ChoiceChip(
                            key: ValueKey('voice_model_chip_${model.id}'),
                            label: Text(model.displayName),
                            selected: model.id == selected.id,
                            onSelected: (_) =>
                                modelsController.selectModel(model.id),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    'On-device whisper.cpp · stored only on this device',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildCaptureCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    VoiceSessionState session,
    VoiceSessionController controller, {
    required bool hasInstalledModel,
  }) {
    final recording = session.isRecording;
    final transcribing = session.isTranscribing;
    final statusText = switch (session.phase) {
      VoicePhase.recording => 'Recording… release to transcribe',
      VoicePhase.transcribing => 'Transcribing on this device…',
      _ => 'Hold the mic and speak, then release.',
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (session.notice != null) ...[
              _NoticeBanner(
                notice: session.notice!,
                onOpenModels:
                    session.notice == VoiceNotice.noModel ||
                        session.notice == VoiceNotice.modelDamaged
                    ? () => context.push(AppRoutes.models)
                    : null,
              ),
              const SizedBox(height: 12),
            ],
            Text(
              statusText,
              key: const ValueKey('voice_status_text'),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: Semantics(
                button: true,
                enabled: !transcribing,
                label: recording
                    ? 'Recording. Release to transcribe.'
                    : 'Hold to talk',
                child: Listener(
                  key: const ValueKey('voice_ptt_button'),
                  onPointerDown: (_) => unawaited(controller.startRecording()),
                  onPointerUp: (_) => unawaited(controller.stopRecording()),
                  onPointerCancel: (_) =>
                      unawaited(controller.cancelRecording()),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: recording ? 112 : 104,
                    height: recording ? 112 : 104,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: transcribing
                          ? scheme.surfaceContainerHighest
                          : recording
                          ? scheme.error
                          : scheme.primary,
                      boxShadow: recording
                          ? [
                              BoxShadow(
                                color: scheme.error.withValues(alpha: 0.30),
                                blurRadius: 0,
                                spreadRadius: 10,
                              ),
                            ]
                          : null,
                    ),
                    child: Icon(
                      recording
                          ? Icons.mic
                          : transcribing
                          ? Icons.hourglass_top_rounded
                          : Icons.mic_none_rounded,
                      size: 48,
                      color: transcribing
                          ? scheme.onSurfaceVariant
                          : recording
                          ? scheme.onError
                          : scheme.onPrimary,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (recording)
              Text(
                _formatDuration(session.durationMs),
                key: const ValueKey('voice_recording_duration'),
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              )
            else if (transcribing) ...[
              LinearProgressIndicator(
                key: const ValueKey('voice_transcribe_progress'),
                value: session.progress > 0 ? session.progress / 100 : null,
              ),
              const SizedBox(height: 8),
              Text(
                session.progress > 0
                    ? '${session.progress}%'
                    : 'Starting the speech model…',
                textAlign: TextAlign.center,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Center(
                child: TextButton.icon(
                  key: const ValueKey('voice_cancel_transcribe_button'),
                  onPressed: () => unawaited(controller.cancelRecording()),
                  icon: const Icon(Icons.close_rounded),
                  label: const Text('Cancel'),
                ),
              ),
            ] else ...[
              Center(
                child: TextButton.icon(
                  key: const ValueKey('voice_start_tap_button'),
                  onPressed: hasInstalledModel
                      ? () => unawaited(controller.startRecording())
                      : () => context.push(AppRoutes.models),
                  icon: Icon(
                    hasInstalledModel
                        ? Icons.fiber_manual_record
                        : Icons.download_outlined,
                  ),
                  label: Text(
                    hasInstalledModel
                        ? 'Prefer tapping? Start recording'
                        : 'Get a speech model',
                  ),
                ),
              ),
            ],
            if (recording) ...[
              const SizedBox(height: 8),
              Center(
                child: TextButton.icon(
                  key: const ValueKey('voice_stop_tap_button'),
                  onPressed: () => unawaited(controller.stopRecording()),
                  icon: const Icon(Icons.stop_rounded),
                  label: const Text('Stop & transcribe'),
                ),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              'Takes up to $_maxTakeLabel are processed on this device. '
              'Audio is kept in memory only and discarded after '
              'transcription.',
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReviewCard(
    ThemeData theme,
    ColorScheme scheme,
    VoiceSessionState session,
  ) {
    return Card(
      key: const ValueKey('voice_review_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.check_circle_outline, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Transcript ready',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Recorded ${_formatDuration(session.durationMs)} · '
                        'audio discarded',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('voice_title_field'),
              controller: _titleController,
              enabled: !_saving,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Title',
                hintText: 'Voice note',
                prefixIcon: Icon(Icons.title_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('voice_transcript_field'),
              controller: _transcriptController,
              enabled: !_saving,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              minLines: 6,
              maxLines: null,
              decoration: const InputDecoration(
                labelText: 'Transcript',
                alignLabelWithHint: true,
                helperText: 'Edit anything before saving. Saved notes stay on this device.',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                TextButton(
                  key: const ValueKey('voice_discard_button'),
                  onPressed: _saving ? null : _discard,
                  child: const Text('Discard'),
                ),
                const Spacer(),
                FilledButton.icon(
                  key: const ValueKey('voice_save_button'),
                  onPressed: _saving ? null : () => unawaited(_save()),
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Saving…' : 'Save note'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Short label for the per-take limit shown in the capture card.
final String _maxTakeLabel =
    '${VoiceSessionController.maxRecordingMs ~/ 1000} seconds';

String _formatDuration(int milliseconds) {
  final totalSeconds = milliseconds / 1000;
  if (totalSeconds < 60) {
    return '${totalSeconds.toStringAsFixed(1)}s';
  }
  final minutes = totalSeconds ~/ 60;
  final seconds = (totalSeconds % 60).round();
  return '${minutes}m ${seconds}s';
}

class _PrivacyBanner extends StatelessWidget {
  const _PrivacyBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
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
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSecondaryContainer,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EnableVoiceCard extends StatelessWidget {
  const _EnableVoiceCard({required this.onEnable});

  final VoidCallback onEnable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(
                Icons.mic_off_outlined,
                size: 28,
                color: scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Voice input is off',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Turn it on to dictate notes privately on this device. You can '
              'turn it off again in Settings.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const ValueKey('voice_enable_button'),
              onPressed: onEnable,
              icon: const Icon(Icons.mic_none_rounded),
              label: const Text('Turn on voice input'),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({required this.notice, this.onOpenModels});

  final VoiceNotice notice;
  final VoidCallback? onOpenModels;

  static String messageFor(VoiceNotice notice) {
    return switch (notice) {
      VoiceNotice.noModel =>
        'Download a speech model first. Models are stored only on this device.',
      VoiceNotice.permissionDenied =>
        'Microphone permission is needed to dictate. Allow microphone access '
            'in your device settings, then try again.',
      VoiceNotice.micError =>
        "Couldn't start the microphone. Check that no other app is using it, "
            'then try again.',
      VoiceNotice.tooShort =>
        'That was too short. Hold the mic and speak, then release.',
      VoiceNotice.noSpeech =>
        'No speech was recognized. Try again in a quieter place.',
      VoiceNotice.transcriptionFailed =>
        "Couldn't transcribe that. Please try again.",
      VoiceNotice.modelUnavailable =>
        "Couldn't start the speech model on this device. Try again or "
            're-download it in Models & downloads.',
      VoiceNotice.modelDamaged =>
        'The speech model file was damaged and removed. Download it again in '
            'Models & downloads.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      key: const ValueKey('voice_notice_banner'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 20, color: scheme.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  messageFor(notice),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onErrorContainer,
                    height: 1.4,
                  ),
                ),
                if (onOpenModels != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: FilledButton.tonal(
                      key: const ValueKey('voice_notice_models_button'),
                      onPressed: onOpenModels,
                      child: const Text('Open models & downloads'),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
