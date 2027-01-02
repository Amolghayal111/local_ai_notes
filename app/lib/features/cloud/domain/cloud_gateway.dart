/// Phase 5 cloud-gateway contracts and wire models.
///
/// The app never talks to an AI provider directly. Everything below speaks
/// to the owner's own gateway (`CLOUD_GATEWAY_URL`), which in turn routes to
/// an OpenAI-compatible provider. Only the text the user explicitly sends is
/// transmitted; personal details are redacted server-side before the provider
/// sees them. Implementations must never log note text, emails, or results.
library;

/// A signed-in cloud account (credits/trial/consent snapshot).
class CloudAccount {
  const CloudAccount({
    required this.email,
    required this.plan,
    required this.balanceCredits,
    required this.trialActive,
    required this.trialDaysRemaining,
    required this.cloudConsentGranted,
  });

  factory CloudAccount.fromJson(Map<String, Object?> json) {
    return CloudAccount(
      email: json['email'] as String? ?? '',
      plan: json['plan'] as String? ?? 'free',
      balanceCredits: _asInt(json['balance_credits']),
      trialActive: json['trial_active'] as bool? ?? false,
      trialDaysRemaining: _asInt(json['trial_days_remaining']),
      cloudConsentGranted: json['cloud_consent_granted'] as bool? ?? false,
    );
  }

  final String email;
  final String plan;
  final int balanceCredits;
  final bool trialActive;
  final int trialDaysRemaining;
  final bool cloudConsentGranted;
}

/// Access + refresh tokens returned by sign-in/refresh, plus the account.
class CloudSession {
  const CloudSession({
    required this.accessToken,
    required this.refreshToken,
    required this.account,
  });

  factory CloudSession.fromJson(Map<String, Object?> json) {
    return CloudSession(
      accessToken: json['access_token'] as String? ?? '',
      refreshToken: json['refresh_token'] as String? ?? '',
      account: CloudAccount.fromJson(
        json['account'] as Map<String, Object?>? ?? const {},
      ),
    );
  }

  final String accessToken;
  final String refreshToken;
  final CloudAccount account;

  Map<String, Object?> toJson() => {
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'account': {
      'email': account.email,
      'plan': account.plan,
      'balance_credits': account.balanceCredits,
      'trial_active': account.trialActive,
      'trial_days_remaining': account.trialDaysRemaining,
      'cloud_consent_granted': account.cloudConsentGranted,
    },
  };
}

/// One metadata-only credit movement shown on the usage screen.
class CloudUsageEntry {
  const CloudUsageEntry({
    required this.delta,
    required this.balanceAfter,
    required this.reason,
    required this.createdAt,
  });

  factory CloudUsageEntry.fromJson(Map<String, Object?> json) {
    return CloudUsageEntry(
      delta: _asInt(json['delta']),
      balanceAfter: _asInt(json['balance_after']),
      reason: json['reason'] as String? ?? '',
      createdAt:
          DateTime.tryParse(json['created_at'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  final int delta;
  final int balanceAfter;
  final String reason;
  final DateTime createdAt;
}

/// Account + recent ledger entries from `GET /v1/usage`.
class CloudUsage {
  const CloudUsage({required this.account, required this.entries});

  factory CloudUsage.fromJson(Map<String, Object?> json) {
    final raw = json['entries'];
    return CloudUsage(
      account: CloudAccount.fromJson(
        json['account'] as Map<String, Object?>? ?? const {},
      ),
      entries: raw is List
          ? raw
                .whereType<Map<String, Object?>>()
                .map(CloudUsageEntry.fromJson)
                .toList(growable: false)
          : const [],
    );
  }

  final CloudAccount account;
  final List<CloudUsageEntry> entries;
}

/// Result of a cloud AI call (summarize/complete).
class CloudAiResult {
  const CloudAiResult({
    required this.text,
    required this.creditsCharged,
    required this.balanceCredits,
    required this.provider,
  });

  factory CloudAiResult.fromJson(Map<String, Object?> json) {
    return CloudAiResult(
      text: json['text'] as String? ?? '',
      creditsCharged: _asInt(json['credits_charged']),
      balanceCredits: _asInt(json['balance_credits']),
      provider: json['provider'] as String? ?? '',
    );
  }

  final String text;
  final int creditsCharged;
  final int balanceCredits;
  final String provider;
}

/// Receipt for `POST /v1/auth/otp/request`.
class OtpRequestResult {
  const OtpRequestResult({required this.sent, required this.expiresInMinutes});

  factory OtpRequestResult.fromJson(Map<String, Object?> json) {
    return OtpRequestResult(
      sent: json['sent'] as bool? ?? false,
      expiresInMinutes: _asInt(json['expires_in_minutes']),
    );
  }

  final bool sent;
  final int expiresInMinutes;
}

/// Failure kinds the client distinguishes for user-facing messaging.
enum CloudGatewayErrorKind {
  network,
  auth,
  consent,
  credits,
  rateLimited,
  provider,
  server,
  unknown;

  String get userMessage => switch (this) {
    CloudGatewayErrorKind.network =>
      'Could not reach the cloud gateway. Check your connection and try again.',
    CloudGatewayErrorKind.auth =>
      'That did not work. Please check the code and try again.',
    CloudGatewayErrorKind.consent =>
      'Cloud AI consent is required before anything is sent.',
    CloudGatewayErrorKind.credits =>
      'You have run out of cloud credits. Top up or try an on-device action.',
    CloudGatewayErrorKind.rateLimited =>
      'Too many cloud requests. Please wait a moment and try again.',
    CloudGatewayErrorKind.provider =>
      'The AI provider is unavailable right now. Please try again later.',
    CloudGatewayErrorKind.server =>
      'The cloud gateway is unavailable. Please try again later.',
    CloudGatewayErrorKind.unknown =>
      'The cloud request failed. Nothing was sent twice.',
  };
}

/// Raised for any gateway failure. [message] is safe to show and never
/// contains note text or personal data.
class CloudGatewayException implements Exception {
  const CloudGatewayException(this.kind, [this.message]);

  final CloudGatewayErrorKind kind;
  final String? message;

  String get displayMessage => message ?? kind.userMessage;

  @override
  String toString() => 'CloudGatewayException(${kind.name})';
}

/// The cloud gateway boundary. The access token is passed per call so the
/// client stays stateless (and trivially fakeable in tests).
abstract interface class CloudGatewayClient {
  Future<OtpRequestResult> requestOtp(String email);

  Future<CloudSession> verifyOtp(String email, String code);

  Future<CloudSession> refresh(String refreshToken);

  Future<void> logout(String refreshToken);

  Future<CloudAccount> me(String accessToken);

  Future<CloudAccount> setConsent(String accessToken, bool granted);

  Future<CloudUsage> usage(String accessToken);

  Future<CloudAiResult> summarize(
    String accessToken, {
    required String text,
    String? title,
  });

  Future<CloudAiResult> complete(String accessToken, String text);
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}
