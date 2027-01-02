import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/app.dart';
import 'package:local_ai_notes/core/config/app_config.dart';
import 'package:local_ai_notes/core/config/feature_flags.dart';
import 'package:local_ai_notes/core/logging/app_logger.dart';
import 'package:local_ai_notes/core/providers/app_providers.dart';
import 'package:local_ai_notes/core/services/app_notifications.dart';
import 'package:local_ai_notes/core/services/app_permissions.dart';
import 'package:local_ai_notes/core/services/app_update_service.dart';
import 'package:local_ai_notes/core/services/completion_feedback.dart';
import 'package:local_ai_notes/features/settings/application/backup_providers.dart';
import 'package:local_ai_notes/features/settings/domain/backup_file_picker.dart';
import 'package:local_ai_notes/core/services/phone_dialer.dart';
import 'package:local_ai_notes/data/db/app_database.dart';
import 'package:local_ai_notes/data/providers/notes_providers.dart';
import 'package:local_ai_notes/data/repositories/drift_notes_repository.dart';
import 'package:local_ai_notes/features/assistant/application/assistant_providers.dart';
import 'package:local_ai_notes/features/assistant/data/device_memory.dart';
import 'package:local_ai_notes/features/assistant/data/local_model_store.dart';
import 'package:local_ai_notes/features/assistant/domain/intent_model_service.dart';
import 'package:local_ai_notes/features/assistant/domain/local_model_file_picker.dart';
import 'package:local_ai_notes/features/cloud/application/cloud_providers.dart';
import 'package:local_ai_notes/features/cloud/data/cloud_token_store.dart';
import 'package:local_ai_notes/features/cloud/domain/cloud_gateway.dart';
import 'package:local_ai_notes/features/voice/application/voice_providers.dart';
import 'package:local_ai_notes/features/voice/data/voice_model_store.dart';
import 'package:local_ai_notes/features/voice/domain/voice_model_file_picker.dart';
import 'package:local_ai_notes/features/voice/domain/voice_recorder.dart';
import 'package:local_ai_notes/features/voice/domain/voice_transcriber.dart';

import 'cloud_fakes.dart';
import 'local_model_fakes.dart';
import 'voice_fakes.dart';

/// Records dialer calls instead of touching a real phone app.
class FakePhoneDialer implements PhoneDialer {
  FakePhoneDialer({this.result = true});

  bool result;
  final List<String> dialed = [];

  @override
  Future<bool> dial(String phoneNumber) async {
    dialed.add(phoneNumber);
    return result;
  }
}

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
  AppLogger? logger,
}) {
  final db = database ?? AppDatabase.inMemory();
  final resolvedLogger = logger ?? AppLogger(name: 'test', enabled: false);
  final repository = DriftNotesRepository(
    database: db,
    logger: resolvedLogger,
    clock: clock,
  );
  final harness = TestHarness(
    database: db,
    repository: repository,
    logger: resolvedLogger,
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
  AppConfig? config,
  PhoneDialer? dialer,
  VoiceRecorder? recorder,
  VoiceTranscriber? transcriber,
  VoiceModelStore? modelStore,
  VoiceModelFilePicker? modelFilePicker,
  DeviceMemoryProvider? deviceMemory,
  LocalModelStore? localModelStore,
  IntentModelService? intentService,
  LocalModelFilePicker? localModelPicker,
  CompletionFeedback? completionFeedback,
  AppNotifications? appNotifications,
  AppPermissionsService? appPermissions,
  AppUpdateService? appUpdateService,
  BackupFilePicker? backupFilePicker,
  CloudGatewayClient? cloudClient,
  CloudTokenStore? cloudTokenStore,
}) async {
  final h = harness ?? createTestHarness();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(
          config ??
              AppConfig(environment: AppEnvironment.dev, features: features),
        ),
        appLoggerProvider.overrideWithValue(h.logger),
        notesRepositoryProvider.overrideWith((ref) async => h.repository),
        if (dialer != null) phoneDialerProvider.overrideWithValue(dialer),
        voiceRecorderProvider.overrideWithValue(
          recorder ?? FakeVoiceRecorder(),
        ),
        voiceTranscriberProvider.overrideWithValue(
          transcriber ?? FakeVoiceTranscriber(),
        ),
        voiceModelStoreProvider.overrideWithValue(
          modelStore ?? FakeVoiceModelStore(),
        ),
        voiceModelFilePickerProvider.overrideWithValue(
          modelFilePicker ?? FakeVoiceModelFilePicker(),
        ),
        deviceMemoryProvider.overrideWithValue(
          deviceMemory ?? FakeDeviceMemoryProvider(null),
        ),
        localModelStoreProvider.overrideWithValue(
          localModelStore ?? FakeLocalModelStore(),
        ),
        if (intentService != null)
          intentModelServiceProvider.overrideWith((ref) async => intentService),
        if (localModelPicker != null)
          localModelFilePickerProvider.overrideWithValue(localModelPicker),
        completionFeedbackProvider.overrideWithValue(
          completionFeedback ?? FakeCompletionFeedback(),
        ),
        appNotificationsProvider.overrideWithValue(
          appNotifications ?? FakeAppNotifications(),
        ),
        appPermissionsProvider.overrideWithValue(
          appPermissions ?? FakeAppPermissionsService(),
        ),
        appUpdateServiceProvider.overrideWithValue(
          appUpdateService ?? FakeAppUpdateService(),
        ),
        backupFilePickerProvider.overrideWithValue(
          backupFilePicker ?? FakeBackupFilePicker(),
        ),
        cloudGatewayClientProvider.overrideWithValue(
          cloudClient ?? FakeCloudGatewayClient(),
        ),
        cloudTokenStoreProvider.overrideWithValue(
          cloudTokenStore ?? FakeCloudTokenStore(),
        ),
      ],
      child: const LocalAiNotesApp(),
    ),
  );
  await tester.pumpAndSettle();
  return h;
}
