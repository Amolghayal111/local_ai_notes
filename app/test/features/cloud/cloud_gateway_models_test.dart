import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/features/cloud/domain/cloud_gateway.dart';

void main() {
  group('cloud wire models', () {
    test('parses account, session, usage, result and OTP receipt', () {
      final account = CloudAccount.fromJson(const {
        'email': 'user@example.com',
        'plan': 'free',
        'balance_credits': 1100,
        'trial_active': true,
        'trial_days_remaining': 29,
        'cloud_consent_granted': true,
      });
      expect(account.balanceCredits, 1100);
      expect(account.trialDaysRemaining, 29);
      expect(account.cloudConsentGranted, isTrue);

      final session = CloudSession.fromJson(const {
        'access_token': 'a',
        'refresh_token': 'r',
        'account': {
          'email': 'user@example.com',
          'plan': 'pro',
          'balance_credits': 5,
          'trial_active': false,
          'trial_days_remaining': 0,
          'cloud_consent_granted': false,
        },
      });
      expect(session.accessToken, 'a');
      expect(session.account.plan, 'pro');
      expect(session.toJson()['refresh_token'], 'r');

      final usage = CloudUsage.fromJson(const {
        'account': {
          'email': 'user@example.com',
          'plan': 'free',
          'balance_credits': 1098,
          'trial_active': true,
          'trial_days_remaining': 28,
          'cloud_consent_granted': true,
        },
        'entries': [
          {
            'delta': -2,
            'balance_after': 1098,
            'reason': 'ai_summarize',
            'created_at': '2027-01-01T10:00:00+00:00',
          },
        ],
      });
      expect(usage.entries, hasLength(1));
      expect(usage.entries.single.delta, -2);
      expect(usage.entries.single.balanceAfter, 1098);

      final result = CloudAiResult.fromJson(const {
        'text': 'Summary.',
        'credits_charged': 2,
        'balance_credits': 1098,
        'provider': 'mock',
      });
      expect(result.text, 'Summary.');
      expect(result.creditsCharged, 2);

      final otp = OtpRequestResult.fromJson(const {
        'sent': true,
        'expires_in_minutes': 10,
      });
      expect(otp.sent, isTrue);
      expect(otp.expiresInMinutes, 10);
    });

    test('defaults are safe for missing/malformed fields', () {
      final account = CloudAccount.fromJson(const {});
      expect(account.balanceCredits, 0);
      expect(account.cloudConsentGranted, isFalse);
      expect(CloudUsage.fromJson(const {}).entries, isEmpty);
    });

    test('error kinds carry user-facing messages', () {
      for (final kind in CloudGatewayErrorKind.values) {
        expect(kind.userMessage, isNotEmpty);
      }
      const error = CloudGatewayException(CloudGatewayErrorKind.credits);
      expect(error.displayMessage, contains('credits'));
      expect(error.toString(), contains('credits'));
    });
  });
}
