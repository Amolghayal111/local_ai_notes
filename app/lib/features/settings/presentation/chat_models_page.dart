import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../assistant/presentation/assistant_page.dart';

/// Settings → Chat model page.
///
/// Reuses the Assistant model sheet content (RAM-tiered catalog downloads,
/// Import from storage, Download via URL, "Which models work?" info) as a
/// full page. Gated by `FEATURE_LOCAL_MODEL` like the Assistant button.
class ChatModelsPage extends ConsumerWidget {
  const ChatModelsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = ref.watch(
      appConfigProvider.select((config) => config.features.localModel),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Chat model')),
      body: enabled
          ? const AssistantModelSheet()
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Chat model is off in this build. On-device chat is '
                  'disabled, but smart search and the offline assistant '
                  'still work.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
    );
  }
}
