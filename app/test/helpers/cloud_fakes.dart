import 'package:local_ai_notes/features/assistant/domain/cloud_note_summarizer.dart';
import 'package:local_ai_notes/features/cloud/data/cloud_token_store.dart';
import 'package:local_ai_notes/features/cloud/domain/cloud_gateway.dart';

/// In-memory [CloudGatewayClient] for tests: records calls, returns a
/// canned session/result, or throws a canned [CloudGatewayException].
class FakeCloudGatewayClient implements CloudGatewayClient {
  CloudSession session = const CloudSession(
    accessToken: 'access-test',
    refreshToken: 'refresh-test',
    account: CloudAccount(
      email: 'user@example.com',
      plan: 'free',
      balanceCredits: 1100,
      trialActive: true,
      trialDaysRemaining: 29,
      cloudConsentGranted: false,
    ),
  );

  CloudUsage usageData = const CloudUsage(
    account: CloudAccount(
      email: 'user@example.com',
      plan: 'free',
      balanceCredits: 1100,
      trialActive: true,
      trialDaysRemaining: 29,
      cloudConsentGranted: false,
    ),
    entries: [],
  );

  Object? errorToThrow;
  String summarizeText = 'Cloud summary of the note.';

  final List<String> requestedEmails = [];
  final List<String> verifiedCodes = [];
  final List<bool> consentChanges = [];
  int summarizeCalls = 0;
  int logoutCalls = 0;
  String? lastSummarizeText;
  String? lastSummarizeTitle;

  void _maybeThrow() {
    final error = errorToThrow;
    if (error != null) throw error;
  }

  @override
  Future<OtpRequestResult> requestOtp(String email) async {
    requestedEmails.add(email);
    _maybeThrow();
    return const OtpRequestResult(sent: true, expiresInMinutes: 10);
  }

  @override
  Future<CloudSession> verifyOtp(String email, String code) async {
    verifiedCodes.add(code);
    _maybeThrow();
    return session;
  }

  @override
  Future<CloudSession> refresh(String refreshToken) async {
    _maybeThrow();
    return session;
  }

  @override
  Future<void> logout(String refreshToken) async {
    logoutCalls += 1;
    _maybeThrow();
  }

  @override
  Future<CloudAccount> me(String accessToken) async {
    _maybeThrow();
    return session.account;
  }

  @override
  Future<CloudAccount> setConsent(String accessToken, bool granted) async {
    consentChanges.add(granted);
    _maybeThrow();
    final account = session.account;
    final updated = CloudAccount(
      email: account.email,
      plan: account.plan,
      balanceCredits: account.balanceCredits,
      trialActive: account.trialActive,
      trialDaysRemaining: account.trialDaysRemaining,
      cloudConsentGranted: granted,
    );
    session = CloudSession(
      accessToken: session.accessToken,
      refreshToken: session.refreshToken,
      account: updated,
    );
    return updated;
  }

  @override
  Future<CloudUsage> usage(String accessToken) async {
    _maybeThrow();
    return CloudUsage(account: session.account, entries: usageData.entries);
  }

  @override
  Future<CloudAiResult> summarize(
    String accessToken, {
    required String text,
    String? title,
  }) async {
    summarizeCalls += 1;
    lastSummarizeText = text;
    lastSummarizeTitle = title;
    _maybeThrow();
    return CloudAiResult(
      text: summarizeText,
      creditsCharged: 2,
      balanceCredits: 1098,
      provider: 'fake',
    );
  }

  @override
  Future<CloudAiResult> complete(String accessToken, String text) async {
    _maybeThrow();
    return const CloudAiResult(
      text: 'done',
      creditsCharged: 1,
      balanceCredits: 1099,
      provider: 'fake',
    );
  }
}

/// In-memory [CloudTokenStore] for tests.
class FakeCloudTokenStore implements CloudTokenStore {
  CloudSession? stored;
  int clears = 0;

  @override
  Future<CloudSession?> read() async => stored;

  @override
  Future<void> write(CloudSession session) async {
    stored = session;
  }

  @override
  Future<void> clear() async {
    clears += 1;
    stored = null;
  }
}

/// Controllable [CloudNoteSummarizer] for assistant routing tests.
class FakeCloudNoteSummarizer implements CloudNoteSummarizer {
  FakeCloudNoteSummarizer({this.result = 'Cloud summary.', this.throwError});

  String? result;
  Object? throwError;
  int calls = 0;
  String? lastTitle;
  String? lastBody;

  @override
  Future<String?> summarizeNote({
    required String title,
    required String body,
  }) async {
    calls += 1;
    lastTitle = title;
    lastBody = body;
    final error = throwError;
    if (error != null) throw error;
    return result;
  }
}
