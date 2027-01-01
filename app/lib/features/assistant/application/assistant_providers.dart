import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/services/phone_dialer.dart';
import '../../../data/assistant/faq_repository.dart';
import '../../../data/providers/notes_providers.dart';
import '../../../domain/assistant/faq_matcher.dart';
import '../data/device_memory.dart';
import '../data/llama_intent_service.dart';
import '../data/local_model_store.dart';
import '../data/plugin_local_model_file_picker.dart';
import '../domain/intent_model_service.dart';
import '../domain/local_model_catalog.dart';
import '../domain/local_model_file_picker.dart';
import 'local_assistant_service.dart';
import 'local_model_controller.dart';
import 'local_model_state.dart';

/// Bundled offline FAQ source. Tiny JSON asset only; no model downloads.
final faqRepositoryProvider = Provider<FaqRepository>((ref) {
  return BundledFaqRepository();
});

/// FAQ matcher loaded from the bundled guide.
final faqMatcherProvider = FutureProvider<FaqMatcher>((ref) async {
  final items = await ref.watch(faqRepositoryProvider).load();
  return FaqMatcher(items);
});

/// Platform dialer used after a confirmed `dial_phone` action.
final phoneDialerProvider = Provider<PhoneDialer>((ref) {
  return const UrlLauncherPhoneDialer();
});

/// Total-device-RAM lookup for the Phase 4 intent-model gate.
final deviceMemoryProvider = Provider<DeviceMemoryProvider>((ref) {
  return MethodChannelDeviceMemoryProvider();
});

/// App-storage store for the downloaded intent-model GGUF file.
final localModelStoreProvider = Provider<LocalModelStore>((ref) {
  final store = HttpLocalModelStore();
  ref.onDispose(() => unawaited(store.dispose()));
  return store;
});

/// Intent-model download/gate controller (Phase 4).
final localModelControllerProvider =
    NotifierProvider<LocalModelController, LocalModelState>(
      LocalModelController.new,
    );

/// System picker for importing a user GGUF model (Assistant sheet).
final localModelFilePickerProvider = Provider<LocalModelFilePicker>((ref) {
  return PluginLocalModelFilePicker();
});

/// Optional on-device intent model. Constructed only when the
/// `FEATURE_LOCAL_MODEL` build flag is on, the device clears the RAM
/// gate, and a verified model file is present; otherwise `null` and the
/// deterministic router is used unchanged. Rebuilds when the active
/// installed model changes (download/import/delete) via the controller.
final intentModelServiceProvider = FutureProvider<IntentModelService?>((
  ref,
) async {
  final config = ref.watch(appConfigProvider);
  if (!config.features.localModel) {
    return null;
  }
  // Rebuild only when the installed/active selection changes, not on
  // every download-progress tick.
  ref.watch(
    localModelControllerProvider.select(
      (state) => state.isInstalled
          ? (state.activeModelId ?? state.installedIds.join(','))
          : '',
    ),
  );
  final memory = await ref.watch(deviceMemoryProvider).totalMemoryBytes();
  if (memory == null || memory < LocalModelCatalog.minTotalMemoryBytes) {
    return null;
  }
  final store = ref.watch(localModelStoreProvider);
  String? path;
  try {
    final installed = await store.installedModels();
    if (installed.isNotEmpty) {
      final activeId = ref.read(localModelControllerProvider).activeModelId;
      final preferred = installed.where((e) => e.$1.id == activeId);
      path = (preferred.isEmpty ? installed.first : preferred.first).$2;
    }
  } catch (_) {
    return null;
  }
  if (path == null) {
    return null;
  }
  final service = LlamaIntentService(
    path,
    logger: ref.read(appLoggerProvider),
    feedback: ref.read(completionFeedbackProvider),
    notifications: ref.read(appNotificationsProvider),
  );
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});

/// Deterministic local assistant service wired to the local repository and
/// bundled FAQ, with the optional Phase 4 intent model consulted only
/// after rules and FAQ miss.
final localAssistantServiceProvider = FutureProvider<LocalAssistantService>((
  ref,
) async {
  final repository = await ref.watch(notesRepositoryProvider.future);
  final faqMatcher = await ref.watch(faqMatcherProvider.future);
  final intentService = await ref.watch(intentModelServiceProvider.future);
  final config = ref.watch(appConfigProvider);
  return LocalAssistantService(
    repository: repository,
    faqMatcher: faqMatcher,
    helpPhoneNumber: config.helpPhoneNumber,
    intentService: intentService,
  );
});
