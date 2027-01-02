import '../domain/cloud_gateway.dart';

/// Sign-in stage of the cloud AI feature.
enum CloudAuthStatus {
  /// No stored session.
  signedOut,

  /// An OTP was requested; waiting for the user to enter the code.
  awaitingCode,

  /// Signed in with a stored session.
  signedIn,
}

/// In-memory state for the Cloud AI screen. Nothing here is persisted except
/// the session itself (via [CloudTokenStore]); emails and results are never
/// written to logs or the database.
class CloudState {
  const CloudState({
    this.status = CloudAuthStatus.signedOut,
    this.email = '',
    this.codeSent = false,
    this.session,
    this.usage,
    this.busy = false,
    this.error,
    this.lastResult,
    this.summarizeRunning = false,
  });

  static const CloudState initial = CloudState();

  final CloudAuthStatus status;

  /// The email the user is signing in with (in-memory only; never logged).
  final String email;

  /// True once an OTP has been requested for [email].
  final bool codeSent;

  /// The active signed-in session (tokens + account snapshot).
  final CloudSession? session;

  /// Latest account + credit ledger from the gateway.
  final CloudUsage? usage;

  /// True while any gateway call is in flight.
  final bool busy;

  /// User-facing error message (content-free), or null.
  final String? error;

  /// Result of the most recent cloud summarize/complete call.
  final CloudAiResult? lastResult;

  /// True while a cloud summary is running.
  final bool summarizeRunning;

  CloudAccount? get account => session?.account;

  bool get isSignedIn => status == CloudAuthStatus.signedIn && session != null;

  static const Object _unset = Object();

  CloudState copyWith({
    CloudAuthStatus? status,
    String? email,
    bool? codeSent,
    CloudSession? session,
    CloudUsage? usage,
    bool? busy,
    Object? error = _unset,
    CloudAiResult? lastResult,
    bool? summarizeRunning,
  }) {
    return CloudState(
      status: status ?? this.status,
      email: email ?? this.email,
      codeSent: codeSent ?? this.codeSent,
      session: session ?? this.session,
      usage: usage ?? this.usage,
      busy: busy ?? this.busy,
      error: identical(error, _unset) ? this.error : error as String?,
      lastResult: lastResult ?? this.lastResult,
      summarizeRunning: summarizeRunning ?? this.summarizeRunning,
    );
  }
}
