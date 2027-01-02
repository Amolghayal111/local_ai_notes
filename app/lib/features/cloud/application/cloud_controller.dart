import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/app_providers.dart';
import '../data/cloud_token_store.dart' show CloudTokenStore;
import '../domain/cloud_gateway.dart';
import 'cloud_providers.dart';
import 'cloud_state.dart';

/// Drives the Phase 5 cloud AI screen: OTP sign-in, consent, credit/usage
/// views, and cloud summaries.
///
/// Privacy rules followed here:
/// - The user's email, note text, and AI results are never logged; only
///   whitelisted metadata (status/kind) reaches [AppLogger].
/// - Tokens are persisted only via [CloudTokenStore] (secure storage), not
///   the notes database.
/// - A cloud summary sends only the selected note's text to the gateway,
///   which redacts personal details before any provider sees them.
class CloudController extends Notifier<CloudState> {
  CloudGatewayClient? _client;
  late final CloudTokenStore _tokenStore;
  bool _disposed = false;

  @override
  CloudState build() {
    _client = ref.read(cloudGatewayClientProvider);
    _tokenStore = ref.read(cloudTokenStoreProvider);
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    // Restore any stored session after build returns.
    Future.microtask(_restore);
    return CloudState.initial;
  }

  /// True when a gateway URL is configured and the flag is on.
  bool get isConfigured => _client != null;

  /// Returns to the email-entry step (before an OTP is verified).
  void backToEmail() {
    state = state.copyWith(
      status: CloudAuthStatus.signedOut,
      codeSent: false,
      error: null,
    );
  }

  Future<void> _restore() async {
    if (_disposed) return;
    final session = await _tokenStore.read();
    if (session == null || _disposed) return;
    state = state.copyWith(
      status: CloudAuthStatus.signedIn,
      session: session,
      email: session.account.email,
      error: null,
    );
    await refreshUsage();
  }

  Future<void> _persist(CloudSession session) async {
    await _tokenStore.write(session);
  }

  /// Requests a one-time sign-in code for [email].
  Future<void> requestOtp(String email) async {
    final client = _client;
    if (client == null) {
      state = state.copyWith(
        error: 'Cloud AI is not configured in this build.',
      );
      return;
    }
    final clean = email.trim();
    if (clean.isEmpty || !clean.contains('@')) {
      state = state.copyWith(error: 'Enter a valid email address.');
      return;
    }
    state = state.copyWith(busy: true, error: null, email: clean);
    try {
      final result = await client.requestOtp(clean);
      if (_disposed) return;
      state = state.copyWith(
        busy: false,
        status: CloudAuthStatus.awaitingCode,
        codeSent: true,
        email: clean,
      );
      ref.read(appLoggerProvider).info('cloud.auth_otp_requested', {
        'status': result.sent ? 'sent' : 'failed',
      });
    } on CloudGatewayException catch (error) {
      if (_disposed) return;
      state = state.copyWith(busy: false, error: error.displayMessage);
      ref.read(appLoggerProvider).warning('cloud.auth_otp_failed', {
        'status': error.kind.name,
      });
    } catch (error, stackTrace) {
      if (_disposed) return;
      ref
          .read(appLoggerProvider)
          .error('cloud.auth_otp_failed', error, stackTrace);
      state = state.copyWith(
        busy: false,
        error: 'Could not send the sign-in code. Please try again.',
      );
    }
  }

  /// Verifies the OTP code and signs the user in.
  Future<void> verifyOtp(String email, String code) async {
    final client = _client;
    if (client == null) {
      state = state.copyWith(
        error: 'Cloud AI is not configured in this build.',
      );
      return;
    }
    final cleanEmail = (email.trim().isEmpty ? state.email : email).trim();
    final cleanCode = code.trim();
    if (cleanEmail.isEmpty || cleanCode.length != 6) {
      state = state.copyWith(error: 'Enter the 6-digit code from your email.');
      return;
    }
    state = state.copyWith(busy: true, error: null);
    try {
      final session = await client.verifyOtp(cleanEmail, cleanCode);
      if (_disposed) return;
      await _persist(session);
      if (_disposed) return;
      state = state.copyWith(
        status: CloudAuthStatus.signedIn,
        session: session,
        email: cleanEmail,
        codeSent: false,
        busy: false,
        error: null,
      );
      ref.read(appLoggerProvider).info('cloud.auth_otp_verified', {
        'status': 'ok',
      });
      await refreshUsage();
    } on CloudGatewayException catch (error) {
      if (_disposed) return;
      state = state.copyWith(busy: false, error: error.displayMessage);
      ref.read(appLoggerProvider).warning('cloud.auth_verify_failed', {
        'status': error.kind.name,
      });
    } catch (error, stackTrace) {
      if (_disposed) return;
      ref
          .read(appLoggerProvider)
          .error('cloud.auth_verify_failed', error, stackTrace);
      state = state.copyWith(
        busy: false,
        error: 'Could not sign you in. Please try again.',
      );
    }
  }

  /// Signs out and clears stored tokens.
  Future<void> signOut() async {
    final session = state.session;
    if (session != null) {
      try {
        await _client?.logout(session.refreshToken);
      } catch (_) {
        // Best-effort logout; local clear still happens.
      }
    }
    await _tokenStore.clear();
    if (_disposed) return;
    state = CloudState.initial;
    ref.read(appLoggerProvider).info('cloud.signout', {'status': 'ok'});
  }

  /// Grants or withdraws cloud consent. Withdrawal is as easy as granting.
  Future<void> setConsent(bool granted) async {
    final client = _client;
    final session = state.session;
    if (client == null || session == null) return;
    state = state.copyWith(busy: true, error: null);
    try {
      final account = await client.setConsent(session.accessToken, granted);
      if (_disposed) return;
      final updated = CloudSession(
        accessToken: session.accessToken,
        refreshToken: session.refreshToken,
        account: account,
      );
      await _persist(updated);
      if (_disposed) return;
      state = state.copyWith(session: updated, busy: false);
      ref.read(appLoggerProvider).info('cloud.consent_changed', {
        'mode': granted ? 'on' : 'off',
      });
      await refreshUsage();
    } on CloudGatewayException catch (error) {
      if (_disposed) return;
      state = state.copyWith(busy: false, error: error.displayMessage);
      ref.read(appLoggerProvider).warning('cloud.consent_failed', {
        'status': error.kind.name,
      });
    } catch (error, stackTrace) {
      if (_disposed) return;
      ref
          .read(appLoggerProvider)
          .error('cloud.consent_failed', error, stackTrace);
      state = state.copyWith(busy: false);
    }
  }

  /// Reloads the credit balance + usage ledger from the gateway.
  Future<void> refreshUsage() async {
    final client = _client;
    final session = state.session;
    if (client == null || session == null) return;
    try {
      final usage = await client.usage(session.accessToken);
      if (_disposed) return;
      final updated = CloudSession(
        accessToken: session.accessToken,
        refreshToken: session.refreshToken,
        account: usage.account,
      );
      await _persist(updated);
      if (_disposed) return;
      state = state.copyWith(usage: usage, session: updated, error: null);
      ref.read(appLoggerProvider).info('cloud.usage_loaded', {'status': 'ok'});
    } on CloudGatewayException catch (error) {
      if (_disposed) return;
      state = state.copyWith(error: error.displayMessage);
      ref.read(appLoggerProvider).warning('cloud.usage_failed', {
        'status': error.kind.name,
      });
    } catch (error, stackTrace) {
      if (_disposed) return;
      ref
          .read(appLoggerProvider)
          .error('cloud.usage_failed', error, stackTrace);
    }
  }

  /// Runs a cloud summary for one note's text. Returns the result, or null
  /// on failure (the error is surfaced in [CloudState.error]).
  Future<CloudAiResult?> summarizeNote({
    required String title,
    required String body,
  }) async {
    final client = _client;
    final session = state.session;
    if (client == null || session == null) {
      state = state.copyWith(error: 'Sign in to use cloud AI.');
      return null;
    }
    state = state.copyWith(summarizeRunning: true, error: null);
    try {
      final result = await client.summarize(
        session.accessToken,
        text: body,
        title: title,
      );
      if (_disposed) return result;
      final account = session.account;
      final updatedAccount = CloudAccount(
        email: account.email,
        plan: account.plan,
        balanceCredits: result.balanceCredits,
        trialActive: account.trialActive,
        trialDaysRemaining: account.trialDaysRemaining,
        cloudConsentGranted: account.cloudConsentGranted,
      );
      final updated = CloudSession(
        accessToken: session.accessToken,
        refreshToken: session.refreshToken,
        account: updatedAccount,
      );
      await _persist(updated);
      if (_disposed) return result;
      state = state.copyWith(
        summarizeRunning: false,
        lastResult: result,
        session: updated,
      );
      ref.read(appLoggerProvider).info('cloud.summarize', {'status': 'ok'});
      return result;
    } on CloudGatewayException catch (error) {
      if (_disposed) return null;
      state = state.copyWith(
        summarizeRunning: false,
        error: error.displayMessage,
      );
      ref.read(appLoggerProvider).warning('cloud.summarize_failed', {
        'status': error.kind.name,
      });
      return null;
    } catch (error, stackTrace) {
      if (_disposed) return null;
      ref
          .read(appLoggerProvider)
          .error('cloud.summarize_failed', error, stackTrace);
      state = state.copyWith(
        summarizeRunning: false,
        error: 'The cloud summary failed. Please try again.',
      );
      return null;
    }
  }
}
