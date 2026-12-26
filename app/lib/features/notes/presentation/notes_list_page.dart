import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/router/app_routes.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../data/providers/notes_providers.dart';
import '../../../domain/entities/note.dart';
import 'note_list_tile.dart';

/// Shows one feedback snackbar at a time so "Undo" is never queued behind an
/// old message.
void _showSnack(ScaffoldMessengerState messenger, SnackBar snackBar) {
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(snackBar);
}

/// Notes home: search, view tabs, tag filter, and the local notes list.
class NotesListPage extends ConsumerStatefulWidget {
  const NotesListPage({super.key});

  @override
  ConsumerState<NotesListPage> createState() => _NotesListPageState();
}

class _NotesListPageState extends ConsumerState<NotesListPage> {
  late final TextEditingController _searchController;
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    final initialQuery = ref.read(notesFilterProvider).query;
    _searchController = TextEditingController(text: initialQuery);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) {
        return;
      }
      ref.read(notesFilterProvider.notifier).setQuery(value);
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    ref.read(notesFilterProvider.notifier).clearSearch();
  }

  Future<void> _handleAction(NoteWithTags entry, NoteCardAction action) async {
    final messenger = ScaffoldMessenger.of(context);
    final logger = ref.read(appLoggerProvider);
    final note = entry.note;
    try {
      final repository = await ref.read(notesRepositoryProvider.future);
      switch (action) {
        case NoteCardAction.pin:
          await repository.updateNote(note.id, isPinned: true);
          _showSnack(messenger, const SnackBar(content: Text('Note pinned')));
        case NoteCardAction.unpin:
          await repository.updateNote(note.id, isPinned: false);
          _showSnack(messenger, const SnackBar(content: Text('Note unpinned')));
        case NoteCardAction.archive:
          await repository.updateNote(note.id, isArchived: true);
          _showSnack(messenger, const SnackBar(content: Text('Note archived')));
        case NoteCardAction.unarchive:
          await repository.updateNote(note.id, isArchived: false);
          _showSnack(
            messenger,
            const SnackBar(content: Text('Note unarchived')),
          );
        case NoteCardAction.trash:
          await repository.softDeleteNote(note.id);
          _showSnack(
            messenger,
            SnackBar(
              content: const Text('Note moved to trash'),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => _restoreFromUndo(note.id),
              ),
            ),
          );
        case NoteCardAction.restore:
          await repository.restoreNote(note.id);
          _showSnack(messenger, const SnackBar(content: Text('Note restored')));
        case NoteCardAction.deleteForever:
          if (!mounted) {
            return;
          }
          final confirmed = await _confirm(
            context,
            title: 'Delete forever?',
            message:
                'This note will be permanently removed from this device. '
                'This cannot be undone.',
            confirmLabel: 'Delete forever',
            confirmKey: const ValueKey('confirm_delete_button'),
          );
          if (confirmed != true) {
            return;
          }
          await repository.permanentlyDeleteNote(note.id);
          _showSnack(
            messenger,
            const SnackBar(content: Text('Note deleted forever')),
          );
      }
    } catch (error, stackTrace) {
      logger.error(
        'note.action_failed',
        error,
        stackTrace,
        data: {'mode': action.name},
      );
      _showSnack(
        messenger,
        const SnackBar(
          content: Text('Something went wrong. Please try again.'),
        ),
      );
    }
  }

  Future<void> _restoreFromUndo(String noteId) async {
    final messenger = ScaffoldMessenger.of(context);
    final logger = ref.read(appLoggerProvider);
    try {
      final repository = await ref.read(notesRepositoryProvider.future);
      await repository.restoreNote(noteId);
      _showSnack(messenger, const SnackBar(content: Text('Note restored')));
    } catch (error, stackTrace) {
      logger.error(
        'note.action_failed',
        error,
        stackTrace,
        data: {'mode': 'undo'},
      );
      _showSnack(
        messenger,
        const SnackBar(
          content: Text('Something went wrong. Please try again.'),
        ),
      );
    }
  }

  Future<void> _emptyTrash() async {
    final messenger = ScaffoldMessenger.of(context);
    final logger = ref.read(appLoggerProvider);
    final confirmed = await _confirm(
      context,
      title: 'Empty trash?',
      message:
          'All notes in trash will be permanently removed from this device. '
          'This cannot be undone.',
      confirmLabel: 'Empty trash',
      confirmKey: const ValueKey('confirm_empty_trash_button'),
    );
    if (confirmed != true) {
      return;
    }
    try {
      final repository = await ref.read(notesRepositoryProvider.future);
      await repository.emptyTrash();
      _showSnack(messenger, const SnackBar(content: Text('Trash emptied')));
    } catch (error, stackTrace) {
      logger.error('trash.empty_failed', error, stackTrace);
      _showSnack(
        messenger,
        const SnackBar(
          content: Text('Something went wrong. Please try again.'),
        ),
      );
    }
  }

  Future<bool?> _confirm(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
    required Key confirmKey,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: confirmKey,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final filter = ref.watch(notesFilterProvider);
    final controller = ref.read(notesFilterProvider.notifier);
    final notesAsync = ref.watch(notesListProvider);
    final tags = ref
        .watch(tagsProvider)
        .when(
          data: (value) => value,
          error: (_, _) => const <Tag>[],
          loading: () => const <Tag>[],
        );

    ref.listen<NotesFilter>(notesFilterProvider, (previous, next) {
      if (next.query != _searchController.text) {
        _searchController.value = TextEditingValue(
          text: next.query,
          selection: TextSelection.collapsed(offset: next.query.length),
        );
      }
    });

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppConfig.appName,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            Text(
              'Private, offline-first notes',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: filter.view == NotesView.trash
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey('new_note_fab'),
              onPressed: () => context.push(AppRoutes.newNote),
              icon: const Icon(Icons.add),
              label: const Text('New note'),
            ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      StatusPill(
                        label: 'Works offline',
                        icon: Icons.offline_bolt_outlined,
                        tone: StatusTone.accent,
                      ),
                      StatusPill(
                        label: 'Private by default',
                        icon: Icons.lock_outline,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('notes_search_field'),
                    controller: _searchController,
                    onChanged: _onSearchChanged,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Search notes',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: filter.query.isEmpty
                          ? null
                          : IconButton(
                              key: const ValueKey('clear_search_field_button'),
                              tooltip: 'Clear search',
                              onPressed: _clearSearch,
                              icon: const Icon(Icons.close),
                            ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final view in NotesView.values) ...[
                          ChoiceChip(
                            key: ValueKey('view_chip_${view.name}'),
                            label: Text(_viewLabel(view)),
                            selected: filter.view == view,
                            onSelected: (_) => controller.setView(view),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                  if (tags.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final tag in tags) ...[
                              FilterChip(
                                key: ValueKey('tag_filter_${tag.name}'),
                                label: Text('#${tag.name}'),
                                selected: filter.tagId == tag.id,
                                onSelected: (selected) =>
                                    controller.setTag(selected ? tag.id : null),
                              ),
                              const SizedBox(width: 8),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: notesAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => _LoadError(
                  onRetry: () => ref.invalidate(notesListProvider),
                ),
                data: (entries) {
                  if (entries.isEmpty) {
                    return _buildEmptyState(filter);
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                    itemCount:
                        entries.length +
                        (filter.view == NotesView.trash ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (filter.view == NotesView.trash && index == 0) {
                        return Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            key: const ValueKey('empty_trash_button'),
                            onPressed: _emptyTrash,
                            icon: const Icon(Icons.delete_sweep_outlined),
                            label: const Text('Empty trash'),
                          ),
                        );
                      }
                      final entry =
                          entries[filter.view == NotesView.trash
                              ? index - 1
                              : index];
                      return NoteListTile(
                        entry: entry,
                        inTrash: filter.view == NotesView.trash,
                        onOpen: () =>
                            context.push(AppRoutes.noteEditor(entry.note.id)),
                        onAction: (action) => _handleAction(entry, action),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(NotesFilter filter) {
    if (filter.isSearching) {
      return _EmptyState(
        icon: Icons.search_off,
        title: 'No notes found',
        message: 'Try a different word or clear the search.',
        actionLabel: 'Clear search',
        actionKey: const ValueKey('empty_clear_search_button'),
        onAction: _clearSearch,
      );
    }
    if (filter.tagId != null) {
      return _EmptyState(
        icon: Icons.sell_outlined,
        title: 'No notes with this tag',
        message: 'Choose another tag or show every note again.',
        actionLabel: 'Show all notes',
        actionKey: const ValueKey('empty_clear_tag_button'),
        onAction: () => ref.read(notesFilterProvider.notifier).setTag(null),
      );
    }
    switch (filter.view) {
      case NotesView.active:
        return const _EmptyState(
          icon: Icons.edit_note_rounded,
          title: 'A quiet place for your thoughts',
          message:
              'Create a note and it stays on this device. '
              'No account and no cloud needed.',
          actionLabel: 'Create your first note',
          actionKey: ValueKey('empty_new_note_button'),
          pushNewNote: true,
        );
      case NotesView.pinned:
        return const _EmptyState(
          icon: Icons.push_pin_outlined,
          title: 'No pinned notes',
          message: 'Pin important notes from a note menu to keep them here.',
        );
      case NotesView.archived:
        return const _EmptyState(
          icon: Icons.archive_outlined,
          title: 'Nothing archived',
          message:
              'Archive notes you want out of the way without deleting them.',
        );
      case NotesView.trash:
        return const _EmptyState(
          icon: Icons.delete_outline,
          title: 'Trash is empty',
          message: 'Deleted notes appear here until you remove them forever.',
        );
    }
  }

  static String _viewLabel(NotesView view) {
    return switch (view) {
      NotesView.active => 'Notes',
      NotesView.pinned => 'Pinned',
      NotesView.archived => 'Archived',
      NotesView.trash => 'Trash',
    };
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.actionKey,
    this.onAction,
    this.pushNewNote = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final Key? actionKey;
  final VoidCallback? onAction;
  final bool pushNewNote;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(icon, size: 32, color: scheme.onPrimaryContainer),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              if (actionLabel != null) ...[
                const SizedBox(height: 14),
                FilledButton.icon(
                  key: actionKey,
                  onPressed: pushNewNote
                      ? () => context.push(AppRoutes.newNote)
                      : onAction,
                  icon: Icon(pushNewNote ? Icons.add : Icons.refresh),
                  label: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 42, color: theme.colorScheme.error),
            const SizedBox(height: 12),
            Text(
              "Couldn't load your notes",
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Your notes are still on this device. Try again.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.tonal(
              key: const ValueKey('notes_retry_button'),
              onPressed: onRetry,
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
