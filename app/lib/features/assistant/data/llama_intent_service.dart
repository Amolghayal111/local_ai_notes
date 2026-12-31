import 'dart:async';

import 'package:llamadart/llamadart.dart';

import '../../../domain/assistant/assistant_action.dart';
import '../domain/intent_model_service.dart';

/// [IntentModelService] backed by llama.cpp via `llamadart`.
///
/// The model is loaded lazily from an already-downloaded, verified GGUF
/// file and asked for one schema-constrained JSON action. Output is
/// decoded defensively (types checked here, then re-validated by
/// [AssistantAction.fromJson] semantics via the factories + `validated()`)
/// and restricted to id-free actions. Every failure path returns `null`
/// so the deterministic rule/FAQ router remains the fallback. No logger
/// is involved: user text and model output never leave this class.
class LlamaIntentService implements IntentModelService {
  LlamaIntentService(this._modelPath, {Duration? timeout})
    : _timeout = timeout ?? const Duration(seconds: 30);

  final String _modelPath;
  final Duration _timeout;

  LlamaEngine? _engine;
  Future<LlamaEngine>? _loading;
  bool _disposed = false;

  static const Map<String, Object?> _schema = {
    'type': 'object',
    'properties': {
      'action': {
        'type': 'string',
        'enum': [
          'create_note',
          'search_notes',
          'dial_phone',
          'open_screen',
          'none',
        ],
      },
      'title': {'type': 'string'},
      'body': {'type': 'string'},
      'tags': {
        'type': 'array',
        'items': {'type': 'string'},
      },
      'query': {'type': 'string'},
      'screen': {
        'type': 'string',
        'enum': [
          'notes',
          'assistant',
          'settings',
          'trash',
          'pinned',
          'archived',
        ],
      },
      'phone_number': {'type': 'string'},
    },
    'required': ['action'],
    'additionalProperties': false,
  };

  static const String _systemPrompt =
      'You convert one request for an offline notes app into a single JSON '
      'action. Allowed actions: create_note (title, optional body, optional '
      'tags list), search_notes (query), dial_phone (phone_number), '
      'open_screen (screen: notes, assistant, settings, trash, pinned, or '
      'archived), none when the request does not clearly match. Reply with '
      'JSON only, no explanation.';

  @override
  Future<AssistantAction?> propose(String input) async {
    if (_disposed || input.trim().isEmpty) {
      return null;
    }
    try {
      final engine = await _ensureEngine();
      if (_disposed) {
        return null;
      }
      final json = await engine
          .createStructuredJson<Map<String, dynamic>>(
            [
              const LlamaChatMessage.fromText(
                role: LlamaChatRole.system,
                text: _systemPrompt,
              ),
              LlamaChatMessage.fromText(role: LlamaChatRole.user, text: input),
            ],
            output: LlamaStructuredOutput<Map<String, dynamic>>.jsonSchema(
              schema: _schema,
              decoder: (decoded) => decoded,
            ),
            params: const GenerationParams(maxTokens: 180, temp: 0),
            enableThinking: false,
          )
          .timeout(_timeout);
      if (_disposed) {
        return null;
      }
      return _actionFrom(json);
    } catch (_) {
      // Load/generation/timeout/schema failures all mean "no proposal".
      return null;
    }
  }

  Future<LlamaEngine> _ensureEngine() {
    final existing = _engine;
    if (existing != null) {
      return Future<LlamaEngine>.value(existing);
    }
    return _loading ??=
        LlamaEngine.load(
              LlamaModel(ModelSource.path(_modelPath)),
              params: const ModelParams(contextSize: 2048),
            )
            .then((engine) {
              _engine = engine;
              _loading = null;
              return engine;
            })
            .catchError((Object error) {
              _loading = null;
              throw error;
            });
  }

  AssistantAction? _actionFrom(Map<String, dynamic> json) {
    String? textField(String key) {
      final value = json[key];
      return value is String && value.trim().isNotEmpty ? value.trim() : null;
    }

    try {
      switch (json['action']) {
        case 'create_note':
          final title = textField('title');
          if (title == null) {
            return null;
          }
          final rawTags = json['tags'];
          final tags = rawTags is List
              ? rawTags.whereType<String>().toList(growable: false)
              : const <String>[];
          return AssistantAction.createNote(
            title: title,
            body: textField('body') ?? '',
            tags: tags,
          ).validated();
        case 'search_notes':
          final query = textField('query');
          if (query == null) {
            return null;
          }
          return AssistantAction.searchNotes(query: query).validated();
        case 'dial_phone':
          final phone = textField('phone_number');
          if (phone == null) {
            return null;
          }
          return AssistantAction.dialPhone(phoneNumber: phone).validated();
        case 'open_screen':
          final screen = AssistantScreen.fromWire(textField('screen') ?? '');
          if (screen == null) {
            return null;
          }
          return AssistantAction.openScreen(screen: screen).validated();
        default:
          return null;
      }
    } on ActionSchemaException {
      return null;
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    final engine = _engine;
    _engine = null;
    _loading = null;
    if (engine != null) {
      try {
        await engine.dispose();
      } catch (_) {
        // Engine teardown errors must not fail app shutdown.
      }
    }
  }
}
