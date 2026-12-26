/// Where a note came from. AI/voice sources are reserved for later phases.
enum NoteSource {
  manual,
  voice,
  ai;

  static NoteSource parse(Object? raw) {
    return switch (raw) {
      'voice' => NoteSource.voice,
      'ai' => NoteSource.ai,
      _ => NoteSource.manual,
    };
  }
}

/// List views available in Phase 1.
enum NotesView { active, pinned, archived, trash }

/// Domain note entity used by UI and repositories (not the Drift row class).
class Note {
  const Note({
    required this.id,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.updatedAt,
    required this.deletedAt,
    required this.isPinned,
    required this.isArchived,
    required this.source,
    required this.version,
  });

  final String id;
  final String title;
  final String body;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final bool isPinned;
  final bool isArchived;
  final NoteSource source;
  final int version;

  bool get isDeleted => deletedAt != null;

  String get displayTitle =>
      title.trim().isEmpty ? 'Untitled note' : title.trim();

  Note copyWith({
    String? title,
    String? body,
    DateTime? updatedAt,
    Object? deletedAt = _unset,
    bool? isPinned,
    bool? isArchived,
    NoteSource? source,
    int? version,
  }) {
    return Note(
      id: id,
      title: title ?? this.title,
      body: body ?? this.body,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt == _unset ? this.deletedAt : deletedAt as DateTime?,
      isPinned: isPinned ?? this.isPinned,
      isArchived: isArchived ?? this.isArchived,
      source: source ?? this.source,
      version: version ?? this.version,
    );
  }

  static const Object _unset = Object();
}

class Tag {
  const Tag({required this.id, required this.name, required this.createdAt});

  final String id;
  final String name;
  final DateTime createdAt;
}

class NoteWithTags {
  const NoteWithTags({required this.note, required this.tags});

  final Note note;
  final List<Tag> tags;
}
