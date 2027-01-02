import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:local_ai_notes/features/cloud/application/cloud_providers.dart';
import 'package:local_ai_notes/features/cloud/application/cloud_state.dart';
import 'package:local_ai_notes/features/cloud/data/http_cloud_gateway_client.dart';
import 'package:local_ai_notes/features/cloud/domain/cloud_gateway.dart';

import '../../helpers/cloud_fakes.dart';

void main() {
  group('CloudController', () {
    late FakeCloudGatewayClient client;
    late FakeCloudTokenStore store;
    late ProviderContainer container;

    setUp(() async {
      client = FakeCloudGatewayClient();
      store = FakeCloudTokenStore();
      container = ProviderContainer(
        overrides: [
          cloudGatewayClientProvider.overrideWithValue(client),
          cloudTokenStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);
      // Access once so build() runs (and its restore microtask settles).
      container.read(cloudControllerProvider);
      await Future<void>.delayed(Duration.zero);
    });

    test('requestOtp moves to awaitingCode and records the email', () async {
      final controller = container.read(cloudControllerProvider.notifier);
      await controller.requestOtp('user@example.com');
      final state = container.read(cloudControllerProvider);
      expect(state.status, CloudAuthStatus.awaitingCode);
      expect(state.codeSent, isTrue);
      expect(client.requestedEmails, ['user@example.com']);
    });

    test('verifyOtp signs in, persists the session, loads usage', () async {
      final controller = container.read(cloudControllerProvider.notifier);
      await controller.requestOtp('user@example.com');
      await controller.verifyOtp('user@example.com', '123456');
      final state = container.read(cloudControllerProvider);
      expect(state.isSignedIn, isTrue);
      expect(state.account?.balanceCredits, 1100);
      expect(store.stored?.accessToken, 'access-test');
      expect(client.verifiedCodes, ['123456']);
    });

    test('setConsent toggles server-side consent', () async {
      final controller = container.read(cloudControllerProvider.notifier);
      await controller.verifyOtp('user@example.com', '123456');
      await controller.setConsent(true);
      expect(
        container.read(cloudControllerProvider).account?.cloudConsentGranted,
        isTrue,
      );
      await controller.setConsent(false);
      expect(
        container.read(cloudControllerProvider).account?.cloudConsentGranted,
        isFalse,
      );
      expect(client.consentChanges, [true, false]);
    });

    test('signOut clears stored tokens and resets state', () async {
      final controller = container.read(cloudControllerProvider.notifier);
      await controller.verifyOtp('user@example.com', '123456');
      await controller.signOut();
      final state = container.read(cloudControllerProvider);
      expect(state.isSignedIn, isFalse);
      expect(store.stored, isNull);
      expect(client.logoutCalls, 1);
    });

    test('gateway failures surface an error without throwing', () async {
      client.errorToThrow = const CloudGatewayException(
        CloudGatewayErrorKind.network,
      );
      final controller = container.read(cloudControllerProvider.notifier);
      await controller.requestOtp('user@example.com');
      final state = container.read(cloudControllerProvider);
      expect(state.error, isNotNull);
      expect(state.status, CloudAuthStatus.signedOut);
    });

    test('restore picks up a previously stored session', () async {
      store.stored = client.session;
      final fresh = ProviderContainer(
        overrides: [
          cloudGatewayClientProvider.overrideWithValue(client),
          cloudTokenStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(fresh.dispose);
      fresh.read(cloudControllerProvider);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(fresh.read(cloudControllerProvider).isSignedIn, isTrue);
    });
  });

  group('HttpCloudGatewayClient', () {
    test('summarize posts to the gateway and parses the result', () async {
      late http.Request seen;
      final fakeHttp = MockClient((request) async {
        seen = request;
        return http.Response(
          '{"text":"Hi.","credits_charged":2,"balance_credits":9,"provider":"mock"}',
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final gateway = HttpCloudGatewayClient(
        baseUrl: 'https://gw.example.test/',
        client: fakeHttp,
      );
      final result = await gateway.summarize(
        'tok',
        text: 'Body text',
        title: 'T',
      );
      expect(result.text, 'Hi.');
      expect(seen.url.toString(), 'https://gw.example.test/v1/ai/summarize');
      expect(seen.headers['Authorization'], 'Bearer tok');
      expect(seen.body, contains('Body text'));
    });

    test('maps 402 to a credits error', () async {
      final fakeHttp = MockClient(
        (request) async =>
            http.Response('{"detail":"insufficient credits"}', 402),
      );
      final gateway = HttpCloudGatewayClient(
        baseUrl: 'https://gw.example.test',
        client: fakeHttp,
      );
      await expectLater(
        gateway.summarize('tok', text: 'x'),
        throwsA(
          isA<CloudGatewayException>().having(
            (e) => e.kind,
            'kind',
            CloudGatewayErrorKind.credits,
          ),
        ),
      );
    });

    test('maps 403 to a consent error', () async {
      final fakeHttp = MockClient(
        (request) async => http.Response('{"detail":"consent required"}', 403),
      );
      final gateway = HttpCloudGatewayClient(
        baseUrl: 'https://gw.example.test',
        client: fakeHttp,
      );
      await expectLater(
        gateway.complete('tok', 'x'),
        throwsA(
          isA<CloudGatewayException>().having(
            (e) => e.kind,
            'kind',
            CloudGatewayErrorKind.consent,
          ),
        ),
      );
    });
  });
}
