import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/core/logging/app_logger.dart';

void main() {
  group('AppLogger', () {
    test('writes valid events with whitelisted metadata', () {
      final records = <LogRecord>[];
      final logger = AppLogger(name: 'test', sink: records.add);

      logger.info('app.start', {'environment': 'dev', 'phase': 'phase0'});

      expect(records, hasLength(1));
      final record = records.single;
      expect(record.name, 'test');
      expect(record.level, LogLevel.info);
      expect(record.event, 'app.start');
      expect(record.data['environment'], 'dev');
      expect(record.data['phase'], 'phase0');
    });

    test('redacts unknown keys and user-like string values', () {
      final records = <LogRecord>[];
      final logger = AppLogger(name: 'test', sink: records.add);

      logger.info('note.created', {
        'body': 'My private note',
        'mode': 'My private note',
        'route': '/notes',
        'count': 1,
      });

      final data = records.single.data;
      expect(data['body'], AppLogger.redacted);
      expect(data['mode'], AppLogger.redacted);
      expect(data['route'], '/notes');
      expect(data['count'], 1);
      expect(data.toString(), isNot(contains('private')));
    });

    test('replaces unsafe event names and never logs error messages', () {
      final records = <LogRecord>[];
      final logger = AppLogger(name: 'test', sink: records.add);

      logger.error(
        'save failed: secret note text',
        StateError('secret note text'),
        StackTrace.current,
        data: const {'body': 'secret note text'},
      );

      final record = records.single;
      expect(record.event, 'invalid_event');
      expect(record.errorType, 'StateError');
      expect(record.data.toString(), isNot(contains('secret')));
    });

    test('does not emit when disabled', () {
      final records = <LogRecord>[];
      final logger = AppLogger(name: 'test', sink: records.add, enabled: false);

      logger.error('flutter.error', StateError('x'), StackTrace.current);

      expect(records, isEmpty);
    });
  });
}
