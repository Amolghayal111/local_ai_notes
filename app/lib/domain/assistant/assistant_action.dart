/// Strict action schema for the local assistant.
///
/// Every action the assistant proposes is serialized to JSON and re-validated
/// with [AssistantAction.fromJson] before it is confirmed or executed. Unknown
/// actions, unknown fields, wrong types, and out-of-range values are rejected.
library;

enum AssistantActionType {
  createNote('create_note'),
  updateNote('update_note'),
  appendToNote('append_to_note'),
  searchNotes('search_notes'),
  deleteNote('delete_note'),
  summarizeNote('summarize_note'),
  dialPhone('dial_phone'),
  openScreen('open_screen');

  const AssistantActionType(this.wireName);

  final String wireName;

  static AssistantActionType? fromWire(String value) {
    for (final type in values) {
      if (type.wireName == value) {
        return type;
      }
    }
    return null;
  }
}

/// Screens the assistant may open by name.
enum AssistantScreen {
  notes('notes'),
  assistant('assistant'),
  settings('settings'),
  trash('trash'),
  pinned('pinned'),
  archived('archived');

  const AssistantScreen(this.wireName);

  final String wireName;

  static AssistantScreen? fromWire(String value) {
    for (final screen in values) {
      if (screen.wireName == value) {
        return screen;
      }
    }
    return null;
  }
}

/// Raised when an action does not match the strict schema.
///
/// Messages only name fields and rules; they never include user content.
class ActionSchemaException implements Exception {
  const ActionSchemaException(this.message);

  final String message;

  @override
  String toString() => 'ActionSchemaException($message)';
}

/// A validated, JSON-serializable assistant action.
class AssistantAction {
  const AssistantAction._({
    required this.type,
    this.noteId,
    this.title,
    this.body,
    this.tags = const [],
    this.tagsSpecified = false,
    this.text,
    this.query,
    this.phoneNumber,
    this.screen,
  });

  factory AssistantAction.createNote({
    required String title,
    String body = '',
    List<String> tags = const [],
  }) {
    return AssistantAction._(
      type: AssistantActionType.createNote,
      title: title,
      body: body,
      tags: List.unmodifiable(tags),
      tagsSpecified: true,
    );
  }

  factory AssistantAction.updateNote({
    required String noteId,
    String? title,
    String? body,
    List<String>? tags,
  }) {
    return AssistantAction._(
      type: AssistantActionType.updateNote,
      noteId: noteId,
      title: title,
      body: body,
      tags: tags == null ? const [] : List.unmodifiable(tags),
      tagsSpecified: tags != null,
    );
  }

  factory AssistantAction.appendToNote({
    required String noteId,
    required String text,
  }) {
    return AssistantAction._(
      type: AssistantActionType.appendToNote,
      noteId: noteId,
      text: text,
    );
  }

  factory AssistantAction.searchNotes({required String query}) {
    return AssistantAction._(
      type: AssistantActionType.searchNotes,
      query: query,
    );
  }

  factory AssistantAction.deleteNote({required String noteId}) {
    return AssistantAction._(
      type: AssistantActionType.deleteNote,
      noteId: noteId,
    );
  }

  factory AssistantAction.summarizeNote({required String noteId}) {
    return AssistantAction._(
      type: AssistantActionType.summarizeNote,
      noteId: noteId,
    );
  }

  factory AssistantAction.dialPhone({required String phoneNumber}) {
    return AssistantAction._(
      type: AssistantActionType.dialPhone,
      phoneNumber: phoneNumber,
    );
  }

  factory AssistantAction.openScreen({required AssistantScreen screen}) {
    return AssistantAction._(
      type: AssistantActionType.openScreen,
      screen: screen,
    );
  }

  static const int maxTitleLength = 200;
  static const int maxBodyLength = 20000;
  static const int maxTextLength = 5000;
  static const int maxQueryLength = 200;
  static const int maxTags = 20;
  static const int maxTagLength = 40;
  static const int maxNoteIdLength = 100;

  static const Map<AssistantActionType, Set<String>> _allowedFields = {
    AssistantActionType.createNote: {'action', 'title', 'body', 'tags'},
    AssistantActionType.updateNote: {
      'action',
      'note_id',
      'title',
      'body',
      'tags',
    },
    AssistantActionType.appendToNote: {'action', 'note_id', 'text'},
    AssistantActionType.searchNotes: {'action', 'query'},
    AssistantActionType.deleteNote: {'action', 'note_id'},
    AssistantActionType.summarizeNote: {'action', 'note_id'},
    AssistantActionType.dialPhone: {'action', 'phone'},
    AssistantActionType.openScreen: {'action', 'screen'},
  };

  static final RegExp _phonePattern = RegExp(r'^\+?\(?[0-9][0-9 ()\-]{1,22}$');

  final AssistantActionType type;
  final String? noteId;
  final String? title;
  final String? body;
  final List<String> tags;

  /// Whether the action explicitly carries a `tags` field (so an empty list
  /// can clear a note's tags).
  final bool tagsSpecified;

  final String? text;
  final String? query;
  final String? phoneNumber;
  final AssistantScreen? screen;

  /// Mutating or external actions need an explicit confirmation first.
  bool get requiresConfirmation => switch (type) {
    AssistantActionType.createNote ||
    AssistantActionType.updateNote ||
    AssistantActionType.appendToNote ||
    AssistantActionType.deleteNote ||
    AssistantActionType.dialPhone => true,
    AssistantActionType.searchNotes ||
    AssistantActionType.summarizeNote ||
    AssistantActionType.openScreen => false,
  };

  /// Actions that change or leave the device in a way the user should confirm.
  bool get isDestructive =>
      type == AssistantActionType.deleteNote ||
      type == AssistantActionType.dialPhone;

  String get heading => switch (type) {
    AssistantActionType.createNote => 'Create note',
    AssistantActionType.updateNote => 'Update note',
    AssistantActionType.appendToNote => 'Add to note',
    AssistantActionType.searchNotes => 'Search notes',
    AssistantActionType.deleteNote => 'Move to trash',
    AssistantActionType.summarizeNote => 'Summarize note',
    AssistantActionType.dialPhone => 'Open dialer',
    AssistantActionType.openScreen => 'Open screen',
  };

  String get confirmLabel => switch (type) {
    AssistantActionType.createNote => 'Save note',
    AssistantActionType.updateNote => 'Save changes',
    AssistantActionType.appendToNote => 'Add text',
    AssistantActionType.deleteNote => 'Move to trash',
    AssistantActionType.dialPhone => 'Open dialer',
    _ => 'Confirm',
  };

  /// Serializes the action to the strict wire format.
  Map<String, Object?> toJson() {
    return switch (type) {
      AssistantActionType.createNote => {
        'action': type.wireName,
        'title': title,
        'body': body ?? '',
        'tags': List<String>.from(tags),
      },
      AssistantActionType.updateNote => {
        'action': type.wireName,
        'note_id': noteId,
        if (title != null) 'title': title,
        if (body != null) 'body': body,
        if (tagsSpecified) 'tags': List<String>.from(tags),
      },
      AssistantActionType.appendToNote => {
        'action': type.wireName,
        'note_id': noteId,
        'text': text,
      },
      AssistantActionType.searchNotes => {
        'action': type.wireName,
        'query': query,
      },
      AssistantActionType.deleteNote => {
        'action': type.wireName,
        'note_id': noteId,
      },
      AssistantActionType.summarizeNote => {
        'action': type.wireName,
        'note_id': noteId,
      },
      AssistantActionType.dialPhone => {
        'action': type.wireName,
        'phone': phoneNumber,
      },
      AssistantActionType.openScreen => {
        'action': type.wireName,
        'screen': screen?.wireName,
      },
    };
  }

  /// Parses and strictly validates an action. Throws [ActionSchemaException]
  /// on unknown actions, unknown fields, missing fields, or invalid values.
  factory AssistantAction.fromJson(Map<String, Object?> json) {
    final rawAction = json['action'];
    if (rawAction is! String) {
      throw const ActionSchemaException('`action` must be a string');
    }
    final type = AssistantActionType.fromWire(rawAction);
    if (type == null) {
      throw const ActionSchemaException('Unknown action');
    }
    final allowed = _allowedFields[type]!;
    for (final key in json.keys) {
      if (!allowed.contains(key)) {
        throw ActionSchemaException('Unknown field "$key"');
      }
    }

    switch (type) {
      case AssistantActionType.createNote:
        final title = _requiredString(json, 'title', maxLength: maxTitleLength);
        final body = json.containsKey('body')
            ? _string(json['body'], 'body', maxLength: maxBodyLength)
            : '';
        final tags = json.containsKey('tags')
            ? _normalizeTags(json['tags'])
            : const <String>[];
        return AssistantAction._(
          type: type,
          title: title,
          body: body,
          tags: List.unmodifiable(tags),
        );
      case AssistantActionType.updateNote:
        final noteId = _requiredString(
          json,
          'note_id',
          maxLength: maxNoteIdLength,
        );
        final hasTitle = json.containsKey('title');
        final hasBody = json.containsKey('body');
        final hasTags = json.containsKey('tags');
        if (!hasTitle && !hasBody && !hasTags) {
          throw const ActionSchemaException(
            '`update_note` needs at least one change',
          );
        }
        final title = hasTitle
            ? _requiredString(json, 'title', maxLength: maxTitleLength)
            : null;
        final body = hasBody
            ? _string(json['body'], 'body', maxLength: maxBodyLength)
            : null;
        final tags = hasTags ? _normalizeTags(json['tags']) : const <String>[];
        return AssistantAction._(
          type: type,
          noteId: noteId,
          title: title,
          body: body,
          tags: List.unmodifiable(tags),
          tagsSpecified: hasTags,
        );
      case AssistantActionType.appendToNote:
        final noteId = _requiredString(
          json,
          'note_id',
          maxLength: maxNoteIdLength,
        );
        final text = _requiredString(json, 'text', maxLength: maxTextLength);
        return AssistantAction._(type: type, noteId: noteId, text: text);
      case AssistantActionType.searchNotes:
        final query = _requiredString(json, 'query', maxLength: maxQueryLength);
        return AssistantAction._(type: type, query: query);
      case AssistantActionType.deleteNote:
        final noteId = _requiredString(
          json,
          'note_id',
          maxLength: maxNoteIdLength,
        );
        return AssistantAction._(type: type, noteId: noteId);
      case AssistantActionType.summarizeNote:
        final noteId = _requiredString(
          json,
          'note_id',
          maxLength: maxNoteIdLength,
        );
        return AssistantAction._(type: type, noteId: noteId);
      case AssistantActionType.dialPhone:
        final rawPhone = _requiredString(json, 'phone', maxLength: 40);
        final phone = rawPhone.replaceAll(RegExp(r'\s+'), ' ');
        final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
        if (!_phonePattern.hasMatch(phone) ||
            digits.length < 3 ||
            digits.length > 15) {
          throw const ActionSchemaException('`phone` must be a valid number');
        }
        return AssistantAction._(type: type, phoneNumber: phone);
      case AssistantActionType.openScreen:
        final rawScreen = json['screen'];
        if (rawScreen is! String) {
          throw const ActionSchemaException('`screen` must be a string');
        }
        final screen = AssistantScreen.fromWire(rawScreen);
        if (screen == null) {
          throw const ActionSchemaException('Unknown screen');
        }
        return AssistantAction._(type: type, screen: screen);
    }
  }

  /// Returns a freshly validated copy of this action.
  AssistantAction validated() => AssistantAction.fromJson(toJson());

  static String _requiredString(
    Map<String, Object?> json,
    String field, {
    required int maxLength,
  }) {
    final raw = json[field];
    if (raw is! String) {
      throw ActionSchemaException('`$field` must be a string');
    }
    final value = raw.trim();
    if (value.isEmpty) {
      throw ActionSchemaException('`$field` must not be empty');
    }
    if (value.length > maxLength) {
      throw ActionSchemaException('`$field` is too long');
    }
    return value;
  }

  static String _string(Object? raw, String field, {required int maxLength}) {
    if (raw is! String) {
      throw ActionSchemaException('`$field` must be a string');
    }
    if (raw.length > maxLength) {
      throw ActionSchemaException('`$field` is too long');
    }
    return raw;
  }

  static List<String> _normalizeTags(Object? raw) {
    if (raw is! List) {
      throw const ActionSchemaException('`tags` must be a list of strings');
    }
    if (raw.length > maxTags) {
      throw const ActionSchemaException('`tags` has too many items');
    }
    final result = <String>[];
    for (final item in raw) {
      if (item is! String) {
        throw const ActionSchemaException('`tags` must be a list of strings');
      }
      var tag = item.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (tag.startsWith('#')) {
        tag = tag.substring(1).trim();
      }
      if (tag.isEmpty) {
        throw const ActionSchemaException('`tags` must not contain blanks');
      }
      if (tag.length > maxTagLength) {
        throw const ActionSchemaException(
          '`tags` has an item that is too long',
        );
      }
      if (!result.contains(tag)) {
        result.add(tag);
      }
    }
    return result;
  }
}
