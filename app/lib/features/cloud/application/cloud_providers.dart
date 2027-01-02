import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/app_providers.dart';
import '../data/cloud_token_store.dart';
import '../data/http_cloud_gateway_client.dart';
import '../domain/cloud_gateway.dart';
import 'cloud_controller.dart';
import 'cloud_state.dart';

/// Secure storage for the cloud session (tokens live in the OS keystore,
/// never in the notes database).
final cloudTokenStoreProvider = Provider<CloudTokenStore>((ref) {
  return SecureCloudTokenStore();
});

/// The HTTP cloud-gateway client. Constructed only when `FEATURE_CLOUD_AI`
/// is on AND a gateway URL is configured (`CLOUD_GATEWAY_URL`); otherwise
/// `null` and cloud AI stays inactive. Cloud content is never sent unless
/// the user has also granted per-feature consent.
final cloudGatewayClientProvider = Provider<CloudGatewayClient?>((ref) {
  final config = ref.watch(appConfigProvider);
  if (!config.features.cloudAi || !config.cloudConfigured) {
    return null;
  }
  final client = HttpCloudGatewayClient(baseUrl: config.cloudGatewayUrl);
  ref.onDispose(client.dispose);
  return client;
});

/// Cloud AI screen state/controller (sign-in, consent, usage, summaries).
final cloudControllerProvider = NotifierProvider<CloudController, CloudState>(
  CloudController.new,
);
