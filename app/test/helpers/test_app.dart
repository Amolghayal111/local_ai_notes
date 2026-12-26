import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/app.dart';
import 'package:local_ai_notes/core/config/app_config.dart';
import 'package:local_ai_notes/core/config/feature_flags.dart';
import 'package:local_ai_notes/core/logging/app_logger.dart';
import 'package:local_ai_notes/core/providers/app_providers.dart';
import 'package:local_ai_notes/data/db/app_database.dart';
import 'package:local_ai_notes/data/providers/notes_providers.dart';
import 'package:local_ai_notes/data/repositories/drift_notes_repository.dart';

class TestHarness {
  TestHarness({
    required this.database,
    required this.repository,
    required this.logger,
  });

  final AppDatabase database;
  final DriftNotesRepository repository;
  final AppLogger logger;

  Future<void> dispose() => database.close();
}

TestHarness createTestHarness({
  DateTime Function()? clock,
  AppDatabase? database,
}) {
  final db = database ?? AppDatabase.inMemory();
  final logger = AppLogger(name: 'test', enabled: false);
  final repository = DriftNotesRepository(
    database: db,
    logger: logger,
    clock: clock,
  );
  final harness = TestHarness(
    database: db,
    repository: repository,
    logger: logger,
  );
  addTearDown(() async {
    await db.close();
  });
  return harness;
}

Future<TestHarness> pumpTestApp(
  WidgetTester tester, {
  TestHarness? harness,
  FeatureFlags features = FeatureFlags.disabled,
}) async {
  final h = harness ?? createTestHarness();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(
          AppConfig(environment: AppEnvironment.dev, features: features),
        ),
        appLoggerProvider.overrideWithValue(h.logger),
        notesRepositoryProvider.overrideWith((ref) async => h.repository),
      ],
      child: const LocalAiNotesApp(),
    ),
  );
  await tester.pumpAndSettle();
  return h;
}
