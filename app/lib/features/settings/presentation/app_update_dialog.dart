import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/services/app_update_service.dart';

/// Shows the update-available dialog. With [autoStart] (automatic
/// installs enabled) the download + installer open immediately;
/// otherwise the user taps "Install update".
Future<void> showUpdateDialog(
  BuildContext context,
  WidgetRef ref,
  UpdateInfo info, {
  bool autoStart = false,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: !autoStart,
    builder: (_) => _UpdateDialog(info: info, autoStart: autoStart),
  );
}

class _UpdateDialog extends ConsumerStatefulWidget {
  const _UpdateDialog({required this.info, required this.autoStart});

  final UpdateInfo info;
  final bool autoStart;

  @override
  ConsumerState<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends ConsumerState<_UpdateDialog> {
  bool _installing = false;
  int _received = 0;
  int _total = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _install());
    }
  }

  Future<void> _install() async {
    if (_installing) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _installing = true;
      _error = null;
    });
    try {
      final opened = await ref
          .read(appUpdateServiceProvider)
          .downloadAndInstall(
            widget.info,
            onProgress: (received, total) {
              if (mounted) {
                setState(() {
                  _received = received;
                  _total = total;
                });
              }
            },
          );
      if (!mounted) {
        return;
      }
      if (opened) {
        Navigator.of(context).pop();
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Installer opened — follow the system prompts to finish updating.',
            ),
          ),
        );
      } else {
        setState(() {
          _installing = false;
          _error =
              'Android needs your permission to install apps from here. '
              'Allow it, then tap Install update again.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _installing = false;
          _error = 'Update download failed. Please try again later.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = widget.info.body.trim();
    final fraction = _total > 0 ? _received / _total : null;
    return AlertDialog(
      title: Text('Update available — v${widget.info.version}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            body.isEmpty
                ? 'A newer version of Local AI Notes is available on GitHub.'
                : body.length > 700
                ? '${body.substring(0, 700)}…'
                : body,
            style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
          ),
          if (_installing) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(
              key: const ValueKey('update_download_progress'),
              value: fraction,
            ),
            const SizedBox(height: 6),
            Text(
              _total > 0
                  ? 'Downloading… ${((fraction ?? 0) * 100).round()}%'
                  : 'Downloading…',
              style: theme.textTheme.labelMedium,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              key: const ValueKey('update_error_text'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _installing ? null : () => Navigator.of(context).pop(),
          child: const Text('Later'),
        ),
        FilledButton.icon(
          key: const ValueKey('update_install_button'),
          onPressed: _installing ? null : _install,
          icon: const Icon(Icons.download_outlined),
          label: Text(_installing ? 'Installing…' : 'Install update'),
        ),
      ],
    );
  }
}
