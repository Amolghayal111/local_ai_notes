import '../../assistant/domain/cloud_note_summarizer.dart';
import '../domain/cloud_gateway.dart';

/// [CloudNoteSummarizer] backed by the cloud gateway.
///
/// Used by the assistant as the opt-in cloud step after rules/FAQ/on-device
/// model. It only calls the gateway when the user is signed in and has
/// granted cloud consent, so no note text leaves the device otherwise. Any
/// failure returns `null`, letting the assistant fall back to on-device or
/// extractive summaries.
class GatewayCloudSummarizer implements CloudNoteSummarizer {
  GatewayCloudSummarizer({required this.client, required this.sessionProvider});

  final CloudGatewayClient client;

  /// Returns the current signed-in session, or null when signed out.
  final Future<CloudSession?> Function() sessionProvider;

  @override
  Future<String?> summarizeNote({
    required String title,
    required String body,
  }) async {
    final session = await sessionProvider();
    if (session == null || !session.account.cloudConsentGranted) {
      return null;
    }
    try {
      final result = await client.summarize(
        session.accessToken,
        text: body,
        title: title,
      );
      final text = result.text.trim();
      return text.isEmpty ? null : text;
    } catch (_) {
      // Any gateway/provider failure: fall back to on-device/extractive.
      return null;
    }
  }
}
