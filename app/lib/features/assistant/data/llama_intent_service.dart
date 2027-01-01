import 'dart:async';

import 'package:llamadart/llamadart.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/services/app_notifications.dart';
import '../../../core/services/completion_feedback.dart';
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
  LlamaIntentService(
    this._modelPath, {
    Duration? timeout,
    this.logger,
    this.feedback,
    this.notifications,
  }) : _timeout = timeout ?? const Duration(seconds: 30);

  final String _modelPath;
  final Duration _timeout;

  /// Optional privacy-safe logger: only exception runtime types and
  /// fixed metadata are recorded, never prompts/user text/model output.
  final AppLogger? logger;

  /// Optional completion feedback (vibration/ting when work finishes).
  final CompletionFeedback? feedback;

  /// Optional result notifications (shown even if the user has left the
  /// app while generation was running in the background).
  final AppNotifications? notifications;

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
          'summarize_note',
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
      'tags list), search_notes (query), summarize_note (query: words from '
      'the note title or topic to summarize), dial_phone (phone_number), '
      'open_screen (screen: notes, assistant, settings, trash, pinned, or '
      'archived), none when the request does not clearly match. Reply with '
      'JSON only, no explanation.';

  static const Map<String, Object?> _summarizeSchema = {
    'type': 'object',
    'properties': {
      'summary': {'type': 'string'},
    },
    'required': ['summary'],
    'additionalProperties': false,
  };

  static const String _summarizeSystemPrompt =
      'You summarize one note from a private notes app. Reply with one '
      'short paragraph only (no bullet list, no newlines), covering the '
      'key facts, then if the note lists tasks or deadlines add '
      '"Action items: ..." at the end of the same paragraph. Use only '
      'facts in the note. No preamble like "Here is a summary". Plain text.';

  /// Note text sent to the model is capped so prompt + output fit the
  /// loaded context size.
  static const int _maxSummarizeChars = 6000;

  @override
  Future<AssistantAction?> propose(String input) async {
    if (_disposed || input.trim().isEmpty) {
      return null;
    }
    var beganWork = false;
    try {
      await notifications?.beginModelWork('AI is working…');
      beganWork = notifications != null;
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
      final action = _actionFrom(json);
      if (action != null) {
        unawaited(feedback?.playCompletion() ?? Future<void>.value());
        unawaited(
          notifications?.showCompletion(
                title: 'Assistant suggestion ready',
                body: notificationPreview(action.heading),
              ) ??
              Future<void>.value(),
        );
      }
      return action;
    } catch (error, stackTrace) {
      // Load/generation/timeout/schema failures all mean "no proposal".
      logger?.error(
        'ai.intent_failed',
        error,
        stackTrace,
        data: {'feature': 'local_model'},
      );
      return null;
    } finally {
      if (beganWork) {
        unawaited(notifications!.endModelWork());
      }
    }
  }

  @override
  Future<String?> summarize(String text) async {
    final trimmed = text.trim();
    if (_disposed || trimmed.isEmpty) {
      return null;
    }
    final capped = trimmed.length > _maxSummarizeChars
        ? trimmed.substring(0, _maxSummarizeChars)
        : trimmed;
    var beganWork = false;
    try {
      await notifications?.beginModelWork('AI is working…');
      beganWork = notifications != null;
      final engine = await _ensureEngine();
      if (_disposed) {
        return null;
      }
      // Structured output is the proven generation path on device (the
      // plain completion path returned nothing for this backend).
      final json = await engine
          .createStructuredJson<Map<String, dynamic>>(
            [
              const LlamaChatMessage.fromText(
                role: LlamaChatRole.system,
                text: _summarizeSystemPrompt,
              ),
              LlamaChatMessage.fromText(role: LlamaChatRole.user, text: capped),
            ],
            output: LlamaStructuredOutput<Map<String, dynamic>>.jsonSchema(
              schema: _summarizeSchema,
              decoder: (decoded) => decoded,
            ),
            params: const GenerationParams(maxTokens: 280, temp: 0.2),
            enableThinking: false,
          )
          .timeout(const Duration(seconds: 90));
      if (_disposed) {
        return null;
      }
      final summary = json['summary'];
      if (summary is! String) {
        return null;
      }
      final output = summary.trim();
      if (output.isNotEmpty) {
        unawaited(feedback?.playCompletion() ?? Future<void>.value());
        unawaited(
          notifications?.showCompletion(
                title: 'AI summary ready',
                body: notificationPreview(output),
              ) ??
              Future<void>.value(),
        );
      }
      return output.isEmpty ? null : output;
    } catch (error, stackTrace) {
      // Any failure falls back to the extractive summarizer.
      logger?.error(
        'ai.summarize_failed',
        error,
        stackTrace,
        data: {'feature': 'local_model'},
      );
      return null;
    } finally {
      if (beganWork) {
        unawaited(notifications!.endModelWork());
      }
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
        case 'summarize_note':
          final query = textField('query');
          if (query == null) {
            return null;
          }
          // Carries the query in noteId; the assistant service resolves it
          // to a real note (and never executes it as an id).
          return AssistantAction.summarizeNote(noteId: query).validated();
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
