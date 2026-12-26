import 'dart:developer' as developer;

enum LogLevel { debug, info, warning, error }

typedef LogSink = void Function(LogRecord record);

/// A single privacy-safe log entry.
///
/// Callers must only pass event names and whitelisted metadata. Message text
/// from errors is intentionally never stored, because it can contain note
/// content or user data.
class LogRecord {
  const LogRecord({
    required this.name,
    required this.timestamp,
    required this.level,
    required this.event,
    required this.data,
    this.errorType,
    this.stackTrace,
  });

  final String name;
  final DateTime timestamp;
  final LogLevel level;
  final String event;
  final Map<String, Object?> data;
  final String? errorType;
  final StackTrace? stackTrace;
}

/// Privacy-first application logger.
///
/// - Event names outside `[a-z0-9_.-]` are replaced with `invalid_event`.
/// - Only whitelisted metadata keys are kept.
/// - String values must look like identifiers/paths; anything else is redacted.
/// - Exception messages are never logged, only the exception type.
class AppLogger {
  AppLogger({this.name = 'local_ai_notes', LogSink? sink, this.enabled = true})
    : _sink = sink ?? _consoleSink;

  final String name;
  final bool enabled;
  final LogSink _sink;

  static const String redacted = '[redacted]';

  static const Set<String> _safeKeys = {
    'environment',
    'route',
    'screen',
    'feature',
    'mode',
    'status',
    'phase',
    'count',
    'duration_ms',
  };

  static final RegExp _eventPattern = RegExp(
    r'^[a-z0-9_.-]{1,64}$',
    caseSensitive: false,
  );

  static final RegExp _safeValuePattern = RegExp(r'^[A-Za-z0-9_./:-]{1,80}$');

  static final RegExp _errorTypePattern = RegExp(r'^[A-Za-z0-9_]{1,64}$');

  void debug(String event, [Map<String, Object?> data = const {}]) {
    _write(LogLevel.debug, event, data);
  }

  void info(String event, [Map<String, Object?> data = const {}]) {
    _write(LogLevel.info, event, data);
  }

  void warning(String event, [Map<String, Object?> data = const {}]) {
    _write(LogLevel.warning, event, data);
  }

  void error(
    String event,
    Object error,
    StackTrace stackTrace, {
    Map<String, Object?> data = const {},
  }) {
    final rawType = error.runtimeType.toString();
    final safeType = _errorTypePattern.hasMatch(rawType) ? rawType : 'Error';
    _write(
      LogLevel.error,
      event,
      data,
      errorType: safeType,
      stackTrace: stackTrace,
    );
  }

  void _write(
    LogLevel level,
    String event,
    Map<String, Object?> data, {
    String? errorType,
    StackTrace? stackTrace,
  }) {
    if (!enabled) {
      return;
    }
    _sink(
      LogRecord(
        name: name,
        timestamp: DateTime.now().toUtc(),
        level: level,
        event: _sanitizeEvent(event),
        data: _sanitizeData(data),
        errorType: errorType,
        stackTrace: stackTrace,
      ),
    );
  }

  static String _sanitizeEvent(String event) {
    return _eventPattern.hasMatch(event) ? event : 'invalid_event';
  }

  static Map<String, Object?> _sanitizeData(Map<String, Object?> data) {
    if (data.isEmpty) {
      return const {};
    }
    final cleaned = <String, Object?>{};
    for (final entry in data.entries) {
      if (!_safeKeys.contains(entry.key)) {
        cleaned[entry.key] = redacted;
        continue;
      }
      final value = entry.value;
      if (value == null || value is bool || value is num) {
        cleaned[entry.key] = value;
      } else if (value is String) {
        cleaned[entry.key] = _safeValuePattern.hasMatch(value)
            ? value
            : redacted;
      } else {
        cleaned[entry.key] = redacted;
      }
    }
    return Map.unmodifiable(cleaned);
  }

  static void _consoleSink(LogRecord record) {
    final data = record.data.isEmpty ? '' : ' ${record.data}';
    developer.log(
      '${record.event}$data',
      name: record.name,
      level: switch (record.level) {
        LogLevel.debug => 500,
        LogLevel.info => 800,
        LogLevel.warning => 900,
        LogLevel.error => 1000,
      },
      error: record.errorType,
      stackTrace: record.stackTrace,
    );
  }
}
