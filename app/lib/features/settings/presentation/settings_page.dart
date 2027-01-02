import 'package:flutter/services.dart';

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config/app_config.dart';
import '../../../core/config/feature_flags.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/router/app_routes.dart';
import '../../../core/services/app_permissions.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../data/providers/notes_providers.dart';
import '../../../domain/entities/backup.dart';
import '../application/backup_providers.dart';
import '../application/settings_controller.dart';
import '../domain/settings_state.dart';
import 'app_update_dialog.dart';

/// Settings: feature-gated AI controls plus local backup and data tools.
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage>
    with WidgetsBindingObserver {
  bool _busy = false;
  bool _checkingUpdate = false;
  Map<AppPermission, bool> _permissionStatuses = const {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPermissionStatuses();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadPermissionStatuses();
    }
  }

  Future<void> _loadPermissionStatuses() async {
    final statuses = await ref.read(appPermissionsProvider).statuses();
    if (mounted) {
      setState(() => _permissionStatuses = statuses);
    }
  }

  Future<void> _onPermissionAction(
    AppPermission permission,
    bool granted,
  ) async {
    final service = ref.read(appPermissionsProvider);
    if (granted || permission == AppPermission.installApps) {
      // Revoking (or the special install permission) happens in system
      // settings; statuses refresh when the user returns.
      await service.openSettings();
      return;
    }
    final nowGranted = await service.request(permission);
    await _loadPermissionStatuses();
    if (!nowGranted && mounted) {
      _notify(
        '${permission.label} not granted. You can allow it in system '
        'settings.',
      );
    }
  }

  Future<void> _checkForUpdates() async {
    if (_checkingUpdate) {
      return;
    }
    setState(() => _checkingUpdate = true);
    final info = await ref.read(appUpdateServiceProvider).checkForUpdate();
    if (!mounted) {
      return;
    }
    setState(() => _checkingUpdate = false);
    if (info == null) {
      _notify('You are up to date (v${AppConfig.appVersion}).');
      return;
    }
    await showUpdateDialog(context, ref, info);
  }

  void _notify(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  /// Developer/help links (GitHub). External browser only; failures are
  /// reported in-app and never logged with the URL.
  // Help opens repo issues (public repo); failures never log the URL.
  static const String _developerHelpUrl =
      'https://github.com/Amolghayal111/local_ai_notes/issues';
  static const String _developerRepoUrl =
      'https://github.com/Amolghayal111/local_ai_notes';

  Future<void> _openDeveloperLink(String url) async {
    final uri = Uri.parse(url);
    bool opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      _notify(
        "Couldn't open the link. Visit github.com/Amolghayal111 in your "
        'browser.',
      );
    }
  }

  Widget _permissionTile(AppPermission permission) {
    final granted = _permissionStatuses[permission] ?? false;
    final icon = switch (permission) {
      AppPermission.microphone => Icons.mic_none_outlined,
      AppPermission.notifications => Icons.notifications_outlined,
      AppPermission.installApps => Icons.install_mobile_outlined,
      AppPermission.vibrate => Icons.vibration_outlined,
      AppPermission.internet => Icons.wifi_outlined,
    };
    return ListTile(
      key: ValueKey('permission_tile_${permission.wireName}'),
      leading: Icon(icon),
      title: Text(permission.label),
      subtitle: Text(
        '${permission.description} · '
        '${granted ? 'Granted' : 'Not granted'}',
      ),
      trailing: granted
          ? TextButton(
              key: ValueKey('permission_revoke_${permission.wireName}'),
              onPressed: () => _onPermissionAction(permission, true),
              child: const Text('Revoke'),
            )
          : FilledButton.tonal(
              key: ValueKey('permission_grant_${permission.wireName}'),
              onPressed: () => _onPermissionAction(permission, false),
              child: const Text('Grant'),
            ),
    );
  }

  Future<void> _exportNotes() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    final String json;
    try {
      final repository = await ref.read(notesRepositoryProvider.future);
      json = await repository.exportBackupJson();
    } catch (error, stackTrace) {
      ref
          .read(appLoggerProvider)
          .error('backup.export_failed', error, stackTrace);
      if (mounted) {
        setState(() => _busy = false);
        _notify("Couldn't export your notes. Please try again.");
      }
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    // Primary path: save the backup JSON to a real file (user picks
    // where via the system save dialog). Copy-to-clipboard below stays
    // as the fallback when the save is cancelled or unavailable.
    var savedToFile = false;
    try {
      savedToFile = await ref
          .read(backupFilePickerProvider)
          .saveJsonFile(
            'local-ai-notes-backup.json',
            Uint8List.fromList(utf8.encode(json)),
          );
    } catch (_) {
      savedToFile = false;
    }
    if (!mounted) {
      return;
    }
    if (savedToFile) {
      _notify('Backup JSON saved to file');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          title: const Text('Export notes'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Copy this JSON backup and keep it somewhere safe. '
                  'It is not uploaded anywhere.',
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
                ),
                const SizedBox(height: 12),
                Container(
                  constraints: const BoxConstraints(maxHeight: 260),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      json,
                      key: const ValueKey('export_json_text'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        height: 1.35,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
            FilledButton.icon(
              key: const ValueKey('copy_export_button'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: json));
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
                if (mounted) {
                  _notify('Backup copied to clipboard');
                }
              },
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Copy'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _importBackup() async {
    if (_busy) {
      return;
    }
    final request = await showDialog<_ImportRequest>(
      context: context,
      builder: (_) => _ImportDialog(
        onPickFile: () => ref.read(backupFilePickerProvider).pickJsonContent(),
      ),
    );
    if (request == null || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      final repository = await ref.read(notesRepositoryProvider.future);
      final result = await repository.importBackupJson(
        request.json,
        replaceExisting: request.replaceExisting,
      );
      if (!mounted) {
        return;
      }
      final changed = result.imported + result.updated;
      _notify(
        'Imported $changed notes (${result.updated} updated, '
        '${result.skipped} skipped).',
      );
    } on BackupFormatException catch (error) {
      if (mounted) {
        _notify('Could not import backup: ${error.message}');
      }
    } catch (error, stackTrace) {
      ref
          .read(appLoggerProvider)
          .error('backup.import_failed', error, stackTrace);
      if (mounted) {
        _notify("Couldn't import that backup. Please try again.");
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _deleteAllData() async {
    if (_busy) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete all local data?'),
        content: const Text(
          'This permanently removes every note and tag from this device. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm_delete_all_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete everything'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      final repository = await ref.read(notesRepositoryProvider.future);
      await repository.deleteAllLocalData();
      if (mounted) {
        _notify('All local data deleted');
      }
    } catch (error, stackTrace) {
      ref
          .read(appLoggerProvider)
          .error('local_data.clear_failed', error, stackTrace);
      if (mounted) {
        _notify("Couldn't delete your data. Please try again.");
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final settings = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final features = ref.watch(appConfigProvider).features;
    final voiceAvailable = features.voice;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _PrivacySummary(features: features),
            const _SectionLabel('AI & voice'),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    key: const ValueKey('voice_input_switch'),
                    secondary: const Icon(Icons.mic_none_outlined),
                    title: const Text('Voice input'),
                    subtitle: Text(
                      voiceAvailable
                          ? 'Push-to-talk dictation. Audio stays on this device.'
                          : 'Coming later. Audio will stay on this device.',
                    ),
                    value: voiceAvailable && settings.voiceEnabled,
                    onChanged: voiceAvailable
                        ? controller.setVoiceEnabled
                        : null,
                  ),
                  const Divider(),
                  SwitchListTile(
                    key: const ValueKey('voice_cleanup_switch'),
                    secondary: const Icon(Icons.auto_fix_high_outlined),
                    title: const Text('Clean up dictation text'),
                    subtitle: Text(
                      voiceAvailable
                          ? 'Optional: remove filler words (um/uh), fix '
                                'capitalization and end punctuation.'
                          : 'Coming later. Transcripts stay on this device.',
                    ),
                    value: voiceAvailable && settings.voiceCleanupEnabled,
                    onChanged: voiceAvailable
                        ? controller.setVoiceCleanupEnabled
                        : null,
                  ),
                  const Divider(),
                  ListTile(
                    key: const ValueKey('ai_mode_tile'),
                    leading: const Icon(Icons.memory_outlined),
                    title: const Text('AI mode'),
                    subtitle: Text(
                      '${settings.aiMode.label}. Cloud features are optional '
                      'and never required.',
                    ),
                    trailing: StatusPill(
                      label: settings.aiMode == AiMode.onDeviceOnly
                          ? 'On-device'
                          : 'Opt-in',
                      tone: StatusTone.accent,
                      icon: Icons.shield_outlined,
                    ),
                  ),
                  const Divider(),
                  ListTile(
                    key: const ValueKey('cloud_ai_tile'),
                    leading: Icon(
                      features.cloudAi
                          ? Icons.cloud_outlined
                          : Icons.cloud_off_outlined,
                    ),
                    title: const Text('Cloud AI'),
                    subtitle: Text(
                      features.cloudAi
                          ? 'Optional opt-in: selected text only, personal '
                                'details redacted before sending. Manage '
                                'sign-in, consent, and credits.'
                          : 'Off in this build. Your notes never leave this '
                                'device.',
                    ),
                    trailing: features.cloudAi
                        ? const Icon(Icons.chevron_right)
                        : const StatusPill(label: 'Off'),
                    onTap: features.cloudAi
                        ? () => context.push(AppRoutes.cloud)
                        : null,
                  ),
                ],
              ),
            ),
            const _SectionLabel('Your data'),
            Card(
              child: Column(
                children: [
                  ListTile(
                    key: const ValueKey('export_notes_tile'),
                    enabled: !_busy,
                    leading: const Icon(Icons.ios_share_outlined),
                    title: const Text('Export notes'),
                    subtitle: const Text(
                      'Copy all notes as a JSON backup you can keep safe.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy ? null : _exportNotes,
                  ),
                  const Divider(),
                  ListTile(
                    key: const ValueKey('import_backup_tile'),
                    enabled: !_busy,
                    leading: const Icon(Icons.restore_page_outlined),
                    title: const Text('Import backup'),
                    subtitle: const Text(
                      'Restore notes from copied Local AI Notes backup JSON.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy ? null : _importBackup,
                  ),
                  const Divider(),
                  ListTile(
                    key: const ValueKey('delete_all_data_tile'),
                    enabled: !_busy,
                    leading: Icon(Icons.delete_outline, color: scheme.error),
                    title: Text(
                      'Delete all local data',
                      style: TextStyle(color: scheme.error),
                    ),
                    subtitle: const Text(
                      'Permanently erase every note and tag from this device.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy ? null : _deleteAllData,
                  ),
                ],
              ),
            ),
            const _SectionLabel('Models & downloads'),
            Card(
              child: Column(
                children: [
                  if (voiceAvailable)
                    ListTile(
                      key: const ValueKey('on_device_models_tile'),
                      leading: const Icon(Icons.download_for_offline_outlined),
                      title: const Text('Speech model'),
                      subtitle: const Text(
                        'Download speech (voice) models on demand. Sizes '
                        'and licenses are shown before download.',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push(AppRoutes.models),
                    )
                  else
                    const ListTile(
                      enabled: false,
                      leading: Icon(Icons.download_for_offline_outlined),
                      title: Text('Speech model'),
                      subtitle: Text(
                        'Download speech models on demand, with the size '
                        'shown before download.',
                      ),
                      trailing: StatusPill(label: 'Soon'),
                    ),
                  if (features.localModel) ...[
                    const Divider(),
                    ListTile(
                      key: const ValueKey('chat_model_tile'),
                      leading: const Icon(Icons.smart_toy_outlined),
                      title: const Text('Chat model'),
                      subtitle: const Text(
                        'Download the on-device AI chat model, import your '
                        'own GGUF, or add one via URL.',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push(AppRoutes.chatModels),
                    ),
                  ],
                ],
              ),
            ),
            const _SectionLabel('About'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Icon(
                        Icons.edit_note_rounded,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppConfig.appName,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Version ${AppConfig.appVersion} • Local-first',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Fast, private notes that work offline. Cloud AI '
                            'is opt-in when available and never required.',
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
              ),
            ),
            const _SectionLabel('App updates'),
            Card(
              key: const ValueKey('app_updates_card'),
              child: Column(
                children: [
                  SwitchListTile(
                    key: const ValueKey('update_auto_check_switch'),
                    secondary: const Icon(Icons.system_update_outlined),
                    title: const Text('Check for updates automatically'),
                    subtitle: const Text(
                      'On app start, check GitHub Releases for a newer '
                      'version.',
                    ),
                    value: settings.autoCheckUpdates,
                    onChanged: controller.setAutoCheckUpdates,
                  ),
                  const Divider(),
                  SwitchListTile(
                    key: const ValueKey('update_auto_install_switch'),
                    secondary: const Icon(Icons.download_done_outlined),
                    title: const Text('Install updates automatically'),
                    subtitle: const Text(
                      'Download and open the installer when an update is '
                      'found. Android still asks you to confirm.',
                    ),
                    value: settings.autoInstallUpdates,
                    onChanged: controller.setAutoInstallUpdates,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.tonalIcon(
                        key: const ValueKey('check_updates_button'),
                        onPressed: _checkingUpdate ? null : _checkForUpdates,
                        icon: _checkingUpdate
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh),
                        label: Text(
                          _checkingUpdate ? 'Checking…' : 'Check for updates',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const _SectionLabel('Developer'),
            Card(
              key: const ValueKey('developer_card'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: scheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: Icon(
                            Icons.code_rounded,
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Developer',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '@Amolghayal111',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: scheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'github.com/Amolghayal111',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Local AI Notes v${AppConfig.appVersion} — '
                                'offline-first, private-by-default notes with '
                                'on-device voice and AI. Built in the open on '
                                'GitHub.',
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
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          key: const ValueKey('developer_help_button'),
                          onPressed: () =>
                              _openDeveloperLink(_developerHelpUrl),
                          icon: const Icon(Icons.help_outline),
                          label: const Text('Help · Contact developer'),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('developer_github_button'),
                          onPressed: () =>
                              _openDeveloperLink(_developerRepoUrl),
                          icon: const Icon(Icons.code_rounded),
                          label: const Text('GitHub repository'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const _SectionLabel('Phone & permissions'),
            Card(
              key: const ValueKey('permissions_card'),
              child: Column(
                children: [
                  for (var i = 0; i < AppPermission.values.length; i++) ...[
                    if (i > 0) const Divider(),
                    _permissionTile(AppPermission.values[i]),
                  ],
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.refresh),
                    title: const Text('Refresh statuses'),
                    subtitle: const Text(
                      'Re-reads granted/not-granted for every permission.',
                    ),
                    onTap: _loadPermissionStatuses,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImportRequest {
  const _ImportRequest({required this.json, required this.replaceExisting});

  final String json;
  final bool replaceExisting;
}

class _ImportDialog extends StatefulWidget {
  const _ImportDialog({this.onPickFile});

  /// Loads backup JSON text from a picked file, or returns null when
  /// the user cancels. Null when file picking is unavailable.
  final Future<String?> Function()? onPickFile;

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _replaceExisting = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final pick = widget.onPickFile;
    if (pick == null) {
      return;
    }
    String? content;
    try {
      content = await pick();
    } catch (_) {
      content = null;
    }
    if (!mounted || content == null) {
      return;
    }
    final pickedContent = content;
    setState(() {
      _controller.text = pickedContent;
      _error = null;
    });
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Paste your backup JSON first.');
      return;
    }
    Navigator.of(context)
        .pop(_ImportRequest(json: text, replaceExisting: _replaceExisting));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Import backup'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Paste the JSON text from an earlier export. Nothing is '
                'uploaded.',
                style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('import_json_field'),
                controller: _controller,
                maxLines: 6,
                onChanged: (_) {
                  if (_error != null) {
                    setState(() => _error = null);
                  }
                },
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  hintText: 'Paste backup JSON here',
                  errorText: _error,
                ),
              ),
              if (widget.onPickFile != null) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  key: const ValueKey('import_file_button'),
                  onPressed: _pickFile,
                  icon: const Icon(Icons.folder_open_outlined),
                  label: const Text('Import from JSON file'),
                ),
              ],
              SwitchListTile(
                key: const ValueKey('import_replace_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Replace notes with the same ID'),
                subtitle: const Text(
                  'Off: existing notes are skipped. On: they are overwritten.',
                ),
                value: _replaceExisting,
                onChanged: (value) => setState(() => _replaceExisting = value),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('import_confirm_button'),
          onPressed: _submit,
          child: const Text('Import'),
        ),
      ],
    );
  }
}

class _PrivacySummary extends StatelessWidget {
  const _PrivacySummary({required this.features});

  final FeatureFlags features;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cloudEnabled = features.cloudAi || features.sync;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: scheme.surface.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.shield_outlined,
              color: scheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Private by default',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  cloudEnabled
                      ? 'Your notes stay on this device unless you opt in. '
                            'Cloud features only receive what you choose.'
                      : 'Cloud AI and sync are switched off in this build. '
                            'Your notes stay on this device.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onPrimaryContainer,
                    height: 1.4,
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

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
      child: Text(
        label,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}
