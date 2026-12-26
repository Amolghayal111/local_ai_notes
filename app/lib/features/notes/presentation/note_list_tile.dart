import 'package:material_ui/material_ui.dart';

import '../../../domain/entities/note.dart';

/// Actions available from a note card's overflow menu.
enum NoteCardAction {
  pin,
  unpin,
  archive,
  unarchive,
  trash,
  restore,
  deleteForever,
}

/// One note row in the notes list.
class NoteListTile extends StatelessWidget {
  const NoteListTile({
    super.key,
    required this.entry,
    required this.inTrash,
    required this.onOpen,
    required this.onAction,
  });

  final NoteWithTags entry;
  final bool inTrash;
  final VoidCallback onOpen;
  final ValueChanged<NoteCardAction> onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final note = entry.note;
    final snippet = note.body.replaceAll(RegExp(r'\s+'), ' ').trim();

    return Card(
      key: ValueKey('note_card_${note.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        note.displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                  ),
                  if (note.isPinned)
                    Padding(
                      padding: const EdgeInsets.only(left: 8, top: 2),
                      child: Icon(
                        Icons.push_pin_outlined,
                        size: 18,
                        color: scheme.primary,
                        semanticLabel: 'Pinned',
                      ),
                    ),
                  PopupMenuButton<NoteCardAction>(
                    key: ValueKey('note_menu_${note.id}'),
                    tooltip: 'Note actions',
                    icon: const Icon(Icons.more_horiz),
                    onSelected: onAction,
                    itemBuilder: (context) => _menuItems(context),
                  ),
                ],
              ),
              if (snippet.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 8, top: 2),
                  child: Text(
                    snippet,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ),
              if (entry.tags.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10, right: 8),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final tag in entry.tags)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '#${tag.name}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSecondaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    note.isArchived ? Icons.archive_outlined : Icons.schedule,
                    size: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    note.isArchived
                        ? 'Archived • ${formatNoteTimestamp(note.updatedAt)}'
                        : formatNoteTimestamp(note.updatedAt),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<PopupMenuEntry<NoteCardAction>> _menuItems(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (inTrash) {
      return const [
        PopupMenuItem(
          key: ValueKey('action_restore'),
          value: NoteCardAction.restore,
          child: ListTile(
            leading: Icon(Icons.restore),
            title: Text('Restore'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuDivider(),
        PopupMenuItem(
          key: ValueKey('action_delete_forever'),
          value: NoteCardAction.deleteForever,
          child: ListTile(
            leading: Icon(Icons.delete_forever_outlined),
            title: Text('Delete forever'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ];
    }
    return [
      PopupMenuItem(
        key: ValueKey(entry.note.isPinned ? 'action_unpin' : 'action_pin'),
        value: entry.note.isPinned ? NoteCardAction.unpin : NoteCardAction.pin,
        child: ListTile(
          leading: Icon(
            entry.note.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
          ),
          title: Text(entry.note.isPinned ? 'Unpin' : 'Pin'),
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        key: ValueKey(
          entry.note.isArchived ? 'action_unarchive' : 'action_archive',
        ),
        value: entry.note.isArchived
            ? NoteCardAction.unarchive
            : NoteCardAction.archive,
        child: ListTile(
          leading: Icon(
            entry.note.isArchived
                ? Icons.unarchive_outlined
                : Icons.archive_outlined,
          ),
          title: Text(entry.note.isArchived ? 'Unarchive' : 'Archive'),
          contentPadding: EdgeInsets.zero,
        ),
      ),
      const PopupMenuDivider(),
      PopupMenuItem(
        key: const ValueKey('action_trash'),
        value: NoteCardAction.trash,
        child: ListTile(
          leading: Icon(Icons.delete_outline, color: scheme.error),
          title: Text('Move to trash', style: TextStyle(color: scheme.error)),
          contentPadding: EdgeInsets.zero,
        ),
      ),
    ];
  }
}

const List<String> _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Compact local timestamp for note cards.
String formatNoteTimestamp(DateTime timestamp, {DateTime? now}) {
  final local = timestamp.toLocal();
  final reference = (now ?? DateTime.now()).toLocal();
  final diff = reference.difference(local);
  if (diff.inSeconds < 60 && !diff.isNegative) {
    return 'Just now';
  }
  if (diff.inMinutes < 60 && !diff.isNegative) {
    return '${diff.inMinutes}m ago';
  }
  if (diff.inHours < 24 && !diff.isNegative) {
    final sameDay =
        local.year == reference.year &&
        local.month == reference.month &&
        local.day == reference.day;
    if (sameDay) {
      return '${diff.inHours}h ago';
    }
  }
  final yesterday = DateTime(
    reference.year,
    reference.month,
    reference.day,
  ).subtract(const Duration(days: 1));
  if (local.year == yesterday.year &&
      local.month == yesterday.month &&
      local.day == yesterday.day) {
    return 'Yesterday';
  }
  final month = _months[local.month - 1];
  if (local.year == reference.year) {
    return '$month ${local.day}';
  }
  return '$month ${local.day}, ${local.year}';
}
