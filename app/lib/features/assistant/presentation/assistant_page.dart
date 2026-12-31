import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/router/app_routes.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../data/providers/notes_providers.dart';
import '../../../domain/assistant/assistant_action.dart';
import '../../../domain/assistant/assistant_reply.dart';
import '../../../domain/assistant/faq_item.dart';
import '../../../domain/entities/note.dart';
import '../application/assistant_controller.dart';
import '../application/assistant_providers.dart';
import '../application/assistant_state.dart';
import '../application/local_model_state.dart';
import '../domain/local_model_catalog.dart';

/// Chat-style local assistant.
///
/// Phase 2 answers from deterministic rules and a bundled FAQ, shows every
/// proposed action before it runs, and asks for confirmation before mutating
/// notes or opening the dialer. Everything works with no network connection.
class AssistantPage extends ConsumerStatefulWidget {
  const AssistantPage({super.key});

  @override
  ConsumerState<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends ConsumerState<AssistantPage> {
  static const List<String> _suggestions = [
    'Help',
    'Is my data private?',
    'Create note: Grocery list',
    'How do I back up my notes?',
  ];

  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  /// Suggestion chips are shown only for the first 10 seconds after the
  /// Assistant page appears, then hidden to keep chat clean.
  static const Duration _suggestionsVisibleFor = Duration(seconds: 10);
  bool _showSuggestions = true;
  Timer? _suggestionsTimer;

  @override
  void initState() {
    super.initState();
    _suggestionsTimer = Timer(_suggestionsVisibleFor, () {
      if (mounted) {
        setState(() => _showSuggestions = false);
      }
    });
  }

  @override
  void dispose() {
    _suggestionsTimer?.cancel();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) {
        return;
      }
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send([String? preset]) async {
    if (ref.read(assistantControllerProvider).busy) {
      return;
    }
    final text = (preset ?? _inputController.text).trim();
    if (text.isEmpty) {
      return;
    }
    if (preset == null) {
      _inputController.clear();
    }
    final navigation = await ref
        .read(assistantControllerProvider.notifier)
        .send(text);
    if (!mounted || navigation == null) {
      return;
    }
    _handleNavigation(navigation);
  }

  void _handleNavigation(AssistantNavigation navigation) {
    switch (navigation) {
      case OpenNoteNavigation(:final noteId):
        context.push(AppRoutes.noteEditor(noteId));
      case OpenNotesTabNavigation(:final view, :final query):
        final filters = ref.read(notesFilterProvider.notifier);
        filters.setTag(null);
        filters.setQuery(query);
        filters.setView(view);
        context.go(AppRoutes.notes);
      case OpenSettingsNavigation():
        context.go(AppRoutes.settings);
      case OpenAssistantNavigation():
        context.go(AppRoutes.assistant);
    }
  }

  void _openNote(String noteId) {
    context.push(AppRoutes.noteEditor(noteId));
  }

  void _showFaqDialog(BuildContext context) {
    showDialog<void>(context: context, builder: (_) => const _FaqDialog());
  }

  void _showModelSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const AssistantModelSheet(),
    );
  }

  void _showInNotes(String query) {
    final filters = ref.read(notesFilterProvider.notifier);
    filters.setTag(null);
    filters.setView(NotesView.active);
    filters.setQuery(query);
    context.go(AppRoutes.notes);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = ref.watch(assistantControllerProvider);
    final controller = ref.read(assistantControllerProvider.notifier);

    ref.listen<AssistantState>(assistantControllerProvider, (previous, next) {
      if (previous?.messages.length != next.messages.length) {
        _scrollToBottom();
      }
    });

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Assistant',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            Text(
              'On-device rules + offline FAQ',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey('assistant_faq_button'),
            tooltip: 'FAQ — saved questions & answers',
            icon: const Icon(Icons.help_outline),
            onPressed: () => _showFaqDialog(context),
          ),
          if (ref.watch(
            appConfigProvider.select((config) => config.features.localModel),
          ))
            IconButton(
              key: const ValueKey('assistant_model_button'),
              tooltip: 'On-device AI model',
              icon: const Icon(Icons.smart_toy_outlined),
              onPressed: () => _showModelSheet(context),
            ),
          const Padding(
            padding: EdgeInsets.only(right: 16),
            child: Center(
              child: StatusPill(
                label: 'Offline',
                icon: Icons.offline_bolt_outlined,
                tone: StatusTone.accent,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            const _PrivacyStrip(),
            Expanded(
              child: ListView.builder(
                key: const ValueKey('assistant_message_list'),
                controller: _scrollController,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                itemCount: state.messages.length + (state.busy ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index >= state.messages.length) {
                    return const _WorkingIndicator();
                  }
                  final message = state.messages[index];
                  return _MessageBubble(
                    key: ValueKey('assistant_message_${message.id}'),
                    message: message,
                    actionsEnabled: !state.busy,
                    onConfirm: () => controller.confirmAction(message.id),
                    onCancel: () => controller.cancelAction(message.id),
                    onOpenNote: _openNote,
                    onShowInNotes: _showInNotes,
                  );
                },
              ),
            ),
            if (state.lastUndo != null)
              _UndoBar(
                undo: state.lastUndo!,
                enabled: !state.busy,
                onUndo: () => controller.undoLastDelete(),
              ),
            if (_showSuggestions)
              _SuggestionStrip(
                suggestions: _suggestions,
                enabled: !state.busy,
                onSelected: (text) => _send(text),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('assistant_input_field'),
                      controller: _inputController,
                      enabled: !state.busy,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'Ask or command…',
                        prefixIcon: Icon(Icons.chat_bubble_outline),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    key: const ValueKey('assistant_send_button'),
                    tooltip: 'Send',
                    onPressed: state.busy ? null : () => _send(),
                    icon: const Icon(Icons.arrow_upward),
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

class _PrivacyStrip extends StatelessWidget {
  const _PrivacyStrip();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(Icons.lock_outline, size: 16, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Private and offline: your notes stay on this device.',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkingIndicator extends StatelessWidget {
  const _WorkingIndicator();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10, left: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.hourglass_top, size: 15, color: scheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Text(
              'Working…',
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SuggestionStrip extends StatelessWidget {
  const _SuggestionStrip({
    required this.suggestions,
    required this.enabled,
    required this.onSelected,
  });

  final List<String> suggestions;
  final bool enabled;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: suggestions.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final suggestion = suggestions[index];
          return Center(
            child: ActionChip(
              key: ValueKey('assistant_suggestion_$index'),
              label: Text(suggestion),
              onPressed: enabled ? () => onSelected(suggestion) : null,
            ),
          );
        },
      ),
    );
  }
}

class _UndoBar extends StatelessWidget {
  const _UndoBar({
    required this.undo,
    required this.enabled,
    required this.onUndo,
  });

  final UndoDelete undo;
  final bool enabled;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.undo, size: 18, color: scheme.onTertiaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '"${undo.title}" moved to Trash',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onTertiaryContainer,
              ),
            ),
          ),
          TextButton(
            key: const ValueKey('assistant_undo_button'),
            onPressed: enabled ? onUndo : null,
            style: TextButton.styleFrom(
              foregroundColor: scheme.onTertiaryContainer,
            ),
            child: const Text('Undo'),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    super.key,
    required this.message,
    required this.actionsEnabled,
    required this.onConfirm,
    required this.onCancel,
    required this.onOpenNote,
    required this.onShowInNotes,
  });

  final AssistantMessage message;
  final bool actionsEnabled;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;
  final ValueChanged<String> onOpenNote;
  final ValueChanged<String> onShowInNotes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (message.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10, left: 36),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: scheme.primary,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(16),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: Text(
            message.text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onPrimary,
              height: 1.35,
            ),
          ),
        ),
      );
    }

    final (background, border) = switch (message.kind) {
      AssistantReplyKind.faq => (
        scheme.secondaryContainer.withValues(alpha: 0.45),
        scheme.secondaryContainer,
      ),
      AssistantReplyKind.error => (
        scheme.errorContainer.withValues(alpha: 0.4),
        scheme.error.withValues(alpha: 0.25),
      ),
      _ => (scheme.surfaceContainerLow, scheme.outlineVariant),
    };

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12, right: 24),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: background,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(4),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16),
            bottomRight: Radius.circular(16),
          ),
          border: Border.all(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (message.kind == AssistantReplyKind.faq)
              const _KindHeader(icon: Icons.help_outline, label: 'Offline FAQ'),
            if (message.kind == AssistantReplyKind.summary)
              const _KindHeader(
                icon: Icons.summarize_outlined,
                label: 'Summary · on-device',
              ),
            if (message.faqQuestion != null) ...[
              if (message.kind == AssistantReplyKind.faq)
                const SizedBox(height: 6),
              Text(
                message.faqQuestion!,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
            ],
            Text(
              message.text,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
            ),
            if (message.action != null) ...[
              const SizedBox(height: 10),
              _ActionCard(
                action: message.action!,
                status: message.actionStatus ?? AssistantActionStatus.pending,
                enabled: actionsEnabled,
                onConfirm: onConfirm,
                onCancel: onCancel,
              ),
            ],
            if (message.notes.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (var index = 0; index < message.notes.length; index += 1) ...[
                if (index > 0) const SizedBox(height: 8),
                _NoteResultCard(
                  key: ValueKey(
                    'assistant_note_card_${message.id}_${message.notes[index].note.id}',
                  ),
                  note: message.notes[index],
                  messageId: message.id,
                  onOpen: () => onOpenNote(message.notes[index].note.id),
                ),
              ],
            ],
            if (message.highlightQuery.isNotEmpty) ...[
              const SizedBox(height: 4),
              TextButton.icon(
                key: ValueKey('assistant_show_in_notes_${message.id}'),
                onPressed: () => onShowInNotes(message.highlightQuery),
                icon: const Icon(Icons.manage_search, size: 18),
                label: const Text('Show in Notes'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _KindHeader extends StatelessWidget {
  const _KindHeader({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: scheme.primary),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.action,
    required this.status,
    required this.enabled,
    required this.onConfirm,
    required this.onCancel,
  });

  final AssistantAction action;
  final AssistantActionStatus status;
  final bool enabled;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pending = status == AssistantActionStatus.pending;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: action.isDestructive
              ? scheme.error.withValues(alpha: 0.45)
              : scheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _iconFor(action.type),
                size: 18,
                color: action.isDestructive
                    ? scheme.error
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  action.heading,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ..._detailLines(theme, scheme),
          const SizedBox(height: 10),
          if (pending)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const ValueKey('assistant_cancel_button'),
                  onPressed: enabled ? onCancel : null,
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  key: const ValueKey('assistant_confirm_button'),
                  onPressed: enabled ? onConfirm : null,
                  style: action.isDestructive
                      ? FilledButton.styleFrom(
                          backgroundColor: scheme.error,
                          foregroundColor: scheme.onError,
                        )
                      : null,
                  child: Text(action.confirmLabel),
                ),
              ],
            )
          else
            _ActionStatusLine(status: status),
        ],
      ),
    );
  }

  List<Widget> _detailLines(ThemeData theme, ColorScheme scheme) {
    final labelStyle = theme.textTheme.labelMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final valueStyle = theme.textTheme.bodySmall?.copyWith(height: 1.35);
    final lines = <({String label, String value})>[];

    switch (action.type) {
      case AssistantActionType.createNote:
        lines.add((label: 'Title', value: action.title ?? ''));
        if ((action.body ?? '').isNotEmpty) {
          lines.add((label: 'Body', value: action.body!));
        }
        if (action.tags.isNotEmpty) {
          lines.add((
            label: 'Tags',
            value: action.tags.map((tag) => '#$tag').join(' '),
          ));
        }
      case AssistantActionType.updateNote:
        if (action.title != null) {
          lines.add((label: 'New title', value: action.title!));
        }
        if (action.body != null) {
          lines.add((label: 'New body', value: action.body!));
        }
        if (action.tagsSpecified) {
          lines.add((
            label: 'Tags',
            value: action.tags.isEmpty
                ? 'No tags'
                : action.tags.map((tag) => '#$tag').join(' '),
          ));
        }
      case AssistantActionType.appendToNote:
        lines.add((label: 'Text to add', value: action.text ?? ''));
      case AssistantActionType.deleteNote:
        lines.add((
          label: 'What happens',
          value:
              'The note moves to Trash. You can undo right away, or restore '
              'it later from Trash.',
        ));
      case AssistantActionType.dialPhone:
        lines.add((label: 'Number', value: action.phoneNumber ?? ''));
        lines.add((
          label: 'What happens',
          value:
              'The phone dialer opens with this number filled in. You still '
              'press call there.',
        ));
      case AssistantActionType.searchNotes:
        lines.add((label: 'Query', value: action.query ?? ''));
      case AssistantActionType.summarizeNote:
        lines.add((label: 'Note', value: 'Quick extractive summary'));
      case AssistantActionType.openScreen:
        lines.add((label: 'Screen', value: action.screen?.wireName ?? ''));
    }

    return [
      for (final line in lines)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(line.label, style: labelStyle),
              const SizedBox(height: 1),
              Text(
                line.value,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: valueStyle,
              ),
            ],
          ),
        ),
    ];
  }

  static IconData _iconFor(AssistantActionType type) {
    return switch (type) {
      AssistantActionType.createNote => Icons.note_add_outlined,
      AssistantActionType.updateNote => Icons.edit_outlined,
      AssistantActionType.appendToNote => Icons.playlist_add,
      AssistantActionType.searchNotes => Icons.search,
      AssistantActionType.deleteNote => Icons.delete_outline,
      AssistantActionType.summarizeNote => Icons.summarize_outlined,
      AssistantActionType.dialPhone => Icons.phone_outlined,
      AssistantActionType.openScreen => Icons.open_in_new,
    };
  }
}

class _ActionStatusLine extends StatelessWidget {
  const _ActionStatusLine({required this.status});

  final AssistantActionStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (icon, text, color) = switch (status) {
      AssistantActionStatus.working => (
        Icons.hourglass_top,
        'Working…',
        scheme.onSurfaceVariant,
      ),
      AssistantActionStatus.confirmed => (
        Icons.check_circle_outline,
        'Done',
        scheme.primary,
      ),
      AssistantActionStatus.cancelled => (
        Icons.block,
        'Cancelled — nothing changed.',
        scheme.onSurfaceVariant,
      ),
      AssistantActionStatus.failed => (
        Icons.error_outline,
        "Didn't run — nothing else changed.",
        scheme.error,
      ),
      AssistantActionStatus.pending => (
        Icons.hourglass_top,
        'Waiting for confirmation',
        scheme.onSurfaceVariant,
      ),
    };
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.labelMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _NoteResultCard extends StatelessWidget {
  const _NoteResultCard({
    super.key,
    required this.note,
    required this.messageId,
    required this.onOpen,
  });

  final NoteWithTags note;
  final String messageId;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final n = note.note;
    final snippet = n.body.replaceAll(RegExp(r'\s+'), ' ').trim();

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      n.displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (snippet.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          snippet,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                      ),
                    if (note.tags.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          note.tags.map((tag) => '#${tag.name}').join(' '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              TextButton(
                key: ValueKey('assistant_open_note_${messageId}_${n.id}'),
                onPressed: onOpen,
                child: const Text('Open'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Saved FAQ guide: question list only; tapping a question reveals its
/// saved answer. No chat, no network — just the bundled Q&A.
class _FaqDialog extends ConsumerWidget {
  const _FaqDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Saved questions & answers'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tap a question to see its saved answer. These answers are '
              'bundled with the app and work offline.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: FutureBuilder<List<FaqItem>>(
                future: ref.read(faqRepositoryProvider).load(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(),
                      ),
                    );
                  }
                  final items = snapshot.data;
                  if (items == null || items.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No saved questions are available.'),
                    );
                  }
                  return ListView.builder(
                    shrinkWrap: true,
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return ExpansionTile(
                        key: ValueKey('faq_item_${item.id}'),
                        leading: const Icon(Icons.help_outline, size: 18),
                        title: Text(item.question),
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                              child: SelectableText(
                                item.answer,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  height: 1.45,
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('faq_close_button'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

String _formatRam(int? bytes) {
  if (bytes == null) {
    return 'RAM could not be detected';
  }
  return 'This phone: about ${(bytes / 1000000000).toStringAsFixed(1)} GB RAM';
}

String _formatModelMb(int bytes) =>
    '${(bytes / 1048576).toStringAsFixed(1)} MB';

String _modelErrorText(LocalModelError? error) => switch (error) {
  LocalModelError.network =>
    'Download failed. Check your connection and try again.',
  LocalModelError.checksum =>
    'The downloaded file did not match its SHA-256 checksum and was '
        'removed. Try downloading again.',
  LocalModelError.storage =>
    'Storage problem while saving the model. Free up space and try again.',
  LocalModelError.invalidModel =>
    'That file or link is not a usable GGUF chat model (the file must '
        'start with GGUF). Pick a llama.cpp chat/instruct GGUF — see '
        '"Which models work?" above.',
  _ => 'Something went wrong with the model. Try again.',
};

/// Assistant AI-model sheet: RAM-recommended downloadable models, the
/// active model, plus Import / URL options for any other GGUF.
class AssistantModelSheet extends ConsumerWidget {
  const AssistantModelSheet({super.key});

  Future<void> _importFromStorage(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    String? path;
    try {
      path = await ref.read(localModelFilePickerProvider).pickModelFile();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('That file could not be opened.')),
      );
      return;
    }
    if (path == null || !context.mounted) {
      return;
    }
    await ref.read(localModelControllerProvider.notifier).importModel(path);
  }

  Future<void> _downloadViaUrl(BuildContext context, WidgetRef ref) async {
    final uri = await showDialog<Uri>(
      context: context,
      builder: (_) => const _ModelUrlDialog(),
    );
    if (uri == null || !context.mounted) {
      return;
    }
    await ref.read(localModelControllerProvider.notifier).downloadFromUrl(uri);
  }

  void _showModelInfo(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Which models work?'),
        content: const SingleChildScrollView(
          child: Text(
            'Works here:\n'
            '• llama.cpp GGUF chat/instruct models (files ending .gguf)\n'
            '• Quantized Q4_K_M is the sweet spot for phones\n'
            '• Small models that fit your RAM with ~2 GB to spare\n'
            '• Examples: Qwen3 0.6B/1.7B, Qwen2.5 1.5B Instruct\n'
            '\n'
            'Will not work:\n'
            '• Whisper speech models (.bin) — use the Voice tab models\n'
            '• .safetensors / .pt / .onnx files\n'
            '• Embedding-, vision- or audio-only GGUF files\n'
            '• Models too big for your phone RAM (they would be killed)\n'
            '\n'
            'Catalog downloads are SHA-256 verified. Imported/URL models '
            'are checked for the GGUF header only, so download them only '
            'from sources you trust, and check the license (Apache-2.0 '
            'Qwen models are fine to use).',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    LocalModelSpec spec,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete ${spec.displayName}?'),
        content: Text(
          'This removes the downloaded model '
          '(${spec.isCustom ? 'custom GGUF' : spec.sizeLabel}) from this '
          'device. Smart search keeps working without it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: ValueKey('confirm_delete_assistant_model_${spec.id}'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(localModelControllerProvider.notifier).deleteModel(spec);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = ref.watch(localModelControllerProvider);
    final controller = ref.read(localModelControllerProvider.notifier);
    final recommended = LocalModelCatalog.recommendedForRam(
      state.totalMemoryBytes,
    );
    final activeSpec = state.activeModelId == null
        ? null
        : LocalModelCatalog.byId(state.activeModelId!);
    final customGateOpen =
        LocalModelCatalog.fitsRam(
          LocalModelCatalog.customModel,
          state.totalMemoryBytes,
        ) &&
        !state.isDownloading;

    return FractionallySizedBox(
      heightFactor: 0.88,
      child: Padding(
        key: const ValueKey('assistant_model_sheet'),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.smart_toy_outlined, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'On-device AI model',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('assistant_model_info_button'),
                  tooltip: 'Which models work?',
                  icon: const Icon(Icons.info_outline),
                  onPressed: () => _showModelInfo(context),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            Text(
              _formatRam(state.totalMemoryBytes),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (activeSpec != null && state.isInstalled) ...[
              const SizedBox(height: 2),
              Text(
                'Active: ${activeSpec.displayName}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              'Recommended for your phone',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Used offline to understand requests, summarize notes, and '
              'help with your notes. Catalog picks checked 2026-12-31.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView(
                children: [
                  for (final spec in LocalModelCatalog.models)
                    _ModelOptionCard(
                      spec: spec,
                      state: state,
                      recommended: spec.id == recommended?.id,
                      onDownload: () => controller.downloadModel(spec),
                      onCancel: controller.cancelDownload,
                      onDelete: () => _confirmDelete(context, ref, spec),
                    ),
                  if (state.status == LocalModelStatus.failed) ...[
                    const SizedBox(height: 8),
                    Text(
                      _modelErrorText(state.error),
                      key: const ValueKey('assistant_model_error_text'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.error,
                        height: 1.4,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    'Use your own GGUF model',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Any llama.cpp chat GGUF that fits your RAM works — '
                    'tap "Which models work?" (i) above for the short list.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (state.isModelInstalled(LocalModelCatalog.customModel.id))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          const StatusPill(
                            label: 'Your GGUF is installed',
                            tone: StatusTone.accent,
                          ),
                          TextButton.icon(
                            key: const ValueKey(
                              'assistant_custom_delete_button',
                            ),
                            onPressed: state.isDownloading
                                ? null
                                : () => _confirmDelete(
                                    context,
                                    ref,
                                    LocalModelCatalog.customModel,
                                  ),
                            icon: Icon(
                              Icons.delete_outline,
                              color: scheme.error,
                            ),
                            label: Text(
                              'Delete',
                              style: TextStyle(color: scheme.error),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (state.isDownloading &&
                      state.activeModelId ==
                          LocalModelCatalog.customModel.id) ...[
                    LinearProgressIndicator(
                      key: const ValueKey('assistant_custom_progress'),
                      value: state.totalBytes > 0 ? state.fraction : null,
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        key: const ValueKey('assistant_custom_cancel_button'),
                        onPressed: controller.cancelDownload,
                        child: const Text('Cancel download'),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        key: const ValueKey('assistant_model_import_button'),
                        onPressed: customGateOpen
                            ? () => unawaited(_importFromStorage(context, ref))
                            : null,
                        icon: const Icon(Icons.upload_file_outlined),
                        label: const Text('Import from storage'),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey('assistant_model_url_button'),
                        onPressed: customGateOpen
                            ? () => unawaited(_downloadViaUrl(context, ref))
                            : null,
                        icon: const Icon(Icons.link),
                        label: const Text('Download via URL'),
                      ),
                    ],
                  ),
                  if (!customGateOpen && !state.isDownloading) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Import/URL needs a 6 GB-class phone (5 GB+ detected). '
                      'Smart search still works without a model.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModelUrlDialog extends StatefulWidget {
  const _ModelUrlDialog();

  @override
  State<_ModelUrlDialog> createState() => _ModelUrlDialogState();
}

class _ModelUrlDialogState extends State<_ModelUrlDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = Uri.tryParse(_controller.text.trim());
    if (parsed == null || !parsed.hasScheme || parsed.scheme != 'https') {
      setState(
        () => _error = 'Paste a full HTTPS link (starts with https://).',
      );
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Download model via URL'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Paste a direct HTTPS link to a .gguf chat model file. '
            'It downloads to this device only and is checked for the '
            'GGUF header before use.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.4),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('assistant_model_url_field'),
            controller: _controller,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: 'HTTPS link to .gguf file',
              hintText: 'https://…/model.gguf',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('assistant_model_url_download_button'),
          onPressed: _submit,
          child: const Text('Download'),
        ),
      ],
    );
  }
}

class _ModelOptionCard extends StatelessWidget {
  const _ModelOptionCard({
    required this.spec,
    required this.state,
    required this.recommended,
    required this.onDownload,
    required this.onCancel,
    required this.onDelete,
  });

  final LocalModelSpec spec;
  final LocalModelState state;
  final bool recommended;
  final VoidCallback onDownload;
  final VoidCallback onCancel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final installed = state.isModelInstalled(spec.id);
    final downloading = state.isDownloading && state.activeModelId == spec.id;
    final fits = LocalModelCatalog.fitsRam(spec, state.totalMemoryBytes);

    return Card(
      key: ValueKey('assistant_model_card_${spec.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    spec.displayName,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (installed)
                  const StatusPill(label: 'Installed', tone: StatusTone.accent)
                else if (!fits && state.totalMemoryBytes != null)
                  const StatusPill(label: 'Too big for this phone')
                else if (spec.id == LocalModelCatalog.intentModel.id)
                  const StatusPill(
                    label: 'Primary for notes',
                    tone: StatusTone.accent,
                  )
                else if (recommended)
                  const StatusPill(
                    label: 'Best for your phone',
                    tone: StatusTone.accent,
                  )
                else if (spec.id == LocalModelCatalog.qwen3_06b.id)
                  const StatusPill(label: 'Fastest'),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${spec.sizeLabel} · License: ${spec.licenseLabel} · '
              'Source: ${spec.sourceName}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              spec.description,
              style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
            ),
            if (downloading) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(
                key: ValueKey('assistant_model_progress_${spec.id}'),
                value: state.totalBytes > 0 ? state.fraction : null,
              ),
              const SizedBox(height: 4),
              Text(
                '${state.percent}% · ${_formatModelMb(state.receivedBytes)}'
                ' of ${_formatModelMb(state.totalBytes)}',
                style: theme.textTheme.labelMedium,
              ),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                children: [
                  if (downloading)
                    TextButton(
                      key: ValueKey('assistant_model_cancel_${spec.id}'),
                      onPressed: onCancel,
                      child: const Text('Cancel'),
                    )
                  else if (installed)
                    TextButton.icon(
                      key: ValueKey('assistant_model_delete_${spec.id}'),
                      onPressed: onDelete,
                      icon: Icon(Icons.delete_outline, color: scheme.error),
                      label: Text(
                        'Delete',
                        style: TextStyle(color: scheme.error),
                      ),
                    )
                  else
                    FilledButton.icon(
                      key: ValueKey('assistant_model_download_${spec.id}'),
                      onPressed: fits && !state.isDownloading
                          ? onDownload
                          : null,
                      icon: const Icon(Icons.download_outlined),
                      label: const Text('Download'),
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
