import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/services/phone_dialer.dart';
import '../../../data/assistant/faq_repository.dart';
import '../../../data/providers/notes_providers.dart';
import '../../../domain/assistant/faq_matcher.dart';
import 'local_assistant_service.dart';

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

/// Deterministic local assistant service wired to the local repository and
/// bundled FAQ. No network or on-device model is involved in Phase 2.
final localAssistantServiceProvider = FutureProvider<LocalAssistantService>((
  ref,
) async {
  final repository = await ref.watch(notesRepositoryProvider.future);
  final faqMatcher = await ref.watch(faqMatcherProvider.future);
  final config = ref.watch(appConfigProvider);
  return LocalAssistantService(
    repository: repository,
    faqMatcher: faqMatcher,
    helpPhoneNumber: config.helpPhoneNumber,
  );
});
