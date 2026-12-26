import 'note.dart';

/// Raised when a backup JSON string is malformed or unsupported.
class BackupFormatException implements Exception {
  const BackupFormatException(this.message);

  final String message;

  @override
  String toString() => 'BackupFormatException: $message';
}

class BackupPayload {
  const BackupPayload({
    required this.exportedAt,
    required this.notes,
    required this.tags,
  });

  static const String formatId = 'local_ai_notes.backup';
  static const int currentVersion = 1;

  final DateTime exportedAt;
  final List<BackupNote> notes;
  final List<String> tags;

  Map<String, Object?> toJson() {
    return {
      'format': formatId,
      'version': currentVersion,
      'exportedAt': exportedAt.toUtc().toIso8601String(),
      'tags': tags,
      'notes': notes.map((note) => note.toJson()).toList(growable: false),
    };
  }

  factory BackupPayload.fromJson(Object? decoded) {
    if (decoded is! Map<String, dynamic>) {
      throw const BackupFormatException('Backup must be a JSON object.');
    }
    if (decoded['format'] != formatId) {
      throw const BackupFormatException('Unsupported backup format.');
    }
    final version = decoded['version'];
    if (version is! int || version != currentVersion) {
      throw const BackupFormatException('Unsupported backup version.');
    }
    final rawNotes = decoded['notes'];
    if (rawNotes is! List) {
      throw const BackupFormatException('Backup notes must be a list.');
    }
    final rawTags = decoded['tags'];
    final tags = <String>[];
    if (rawTags is List) {
      for (final rawTag in rawTags) {
        if (rawTag is! String) {
          throw const BackupFormatException('Backup tags must be text.');
        }
        tags.add(rawTag);
      }
    }
    final notes = <BackupNote>[];
    for (final rawNote in rawNotes) {
      notes.add(BackupNote.fromJson(rawNote));
    }
    final rawExportedAt = decoded['exportedAt'];
    final exportedAt = rawExportedAt is String
        ? DateTime.tryParse(rawExportedAt)?.toUtc()
        : null;
    return BackupPayload(
      exportedAt: exportedAt ?? DateTime.now().toUtc(),
      notes: notes,
      tags: tags,
    );
  }
}

class BackupNote {
  const BackupNote({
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
    required this.tags,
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
  final List<String> tags;

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'title': title,
      'body': body,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
      'deletedAt': deletedAt?.toUtc().toIso8601String(),
      'isPinned': isPinned,
      'isArchived': isArchived,
      'source': source.name,
      'version': version,
      'tags': tags,
    };
  }

  factory BackupNote.fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      throw const BackupFormatException('Each note must be a JSON object.');
    }
    final id = raw['id'];
    if (id is! String || id.trim().isEmpty) {
      throw const BackupFormatException('A note is missing its id.');
    }
    final title = raw['title'];
    final body = raw['body'];
    if (title is! String || body is! String) {
      throw const BackupFormatException('Note title and body must be text.');
    }
    final createdAt = _parseDate(raw['createdAt'], 'createdAt');
    final updatedAt = _parseDate(raw['updatedAt'], 'updatedAt');
    final rawDeletedAt = raw['deletedAt'];
    final deletedAt = rawDeletedAt == null
        ? null
        : _parseDate(rawDeletedAt, 'deletedAt');
    final rawVersion = raw['version'];
    final version = rawVersion is int && rawVersion > 0 ? rawVersion : 1;
    final rawTags = raw['tags'];
    final tags = <String>[];
    if (rawTags is List) {
      for (final rawTag in rawTags) {
        if (rawTag is! String) {
          throw const BackupFormatException('Note tags must be text.');
        }
        tags.add(rawTag);
      }
    } else if (rawTags != null) {
      throw const BackupFormatException('Note tags must be a list.');
    }
    return BackupNote(
      id: id,
      title: title,
      body: body,
      createdAt: createdAt,
      updatedAt: updatedAt,
      deletedAt: deletedAt,
      isPinned: raw['isPinned'] == true,
      isArchived: raw['isArchived'] == true,
      source: NoteSource.parse(raw['source']),
      version: version,
      tags: tags,
    );
  }

  static DateTime _parseDate(Object? value, String field) {
    if (value is! String) {
      throw BackupFormatException('Note $field must be an ISO-8601 string.');
    }
    final parsed = DateTime.tryParse(value);
    if (parsed == null) {
      throw BackupFormatException('Note $field is not a valid date.');
    }
    return parsed.toUtc();
  }
}

class ImportResult {
  const ImportResult({
    required this.imported,
    required this.updated,
    required this.skipped,
  });

  final int imported;
  final int updated;
  final int skipped;

  int get total => imported + updated + skipped;
}
