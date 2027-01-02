import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:local_ai_notes/core/config/app_config.dart';
import 'package:local_ai_notes/core/config/feature_flags.dart';
import 'package:local_ai_notes/core/router/app_routes.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/cloud_fakes.dart';
import '../../helpers/test_app.dart';

AppConfig _cloudConfig({required bool configured}) {
  return AppConfig(
    environment: AppEnvironment.dev,
    features: const FeatureFlags(
      cloudAi: true,
      voice: false,
      localModel: false,
    ),
    cloudGatewayUrl: configured ? 'https://gw.example.test' : '',
  );
}

Future<void> _openCloud(WidgetTester tester) async {
  final context = tester.element(find.byType(Scaffold).first);
  GoRouter.of(context).push(AppRoutes.cloud);
  await tester.pumpAndSettle();
}

Future<void> _openSettingsCloudTile(WidgetTester tester) async {
  await tester.tap(find.text('Settings').last);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('cloud_ai_tile')),
    250,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('cloud tile is off and inert when the flag is off', (
    tester,
  ) async {
    await pumpTestApp(tester);
    await _openSettingsCloudTile(tester);
    await tester.tap(find.byKey(const ValueKey('cloud_ai_tile')));
    await tester.pumpAndSettle();
    expect(find.text('Cloud AI'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('flag on but no gateway URL explains not configured', (
    tester,
  ) async {
    await pumpTestApp(
      tester,
      config: _cloudConfig(configured: false),
      cloudClient: FakeCloudGatewayClient(),
    );
    await _openCloud(tester);
    expect(find.textContaining('not configured'), findsOneWidget);
    expect(find.byKey(const ValueKey('cloud_email_field')), findsNothing);
  });

  testWidgets('OTP sign-in flow reaches signed-in account view', (
    tester,
  ) async {
    final client = FakeCloudGatewayClient();
    await pumpTestApp(
      tester,
      config: _cloudConfig(configured: true),
      cloudClient: client,
    );
    await _openCloud(tester);

    await tester.enterText(
      find.byKey(const ValueKey('cloud_email_field')),
      'user@example.com',
    );
    await tester.tap(find.byKey(const ValueKey('cloud_request_otp_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cloud_code_field')), findsOneWidget);
    expect(client.requestedEmails, ['user@example.com']);

    await tester.enterText(
      find.byKey(const ValueKey('cloud_code_field')),
      '123456',
    );
    await tester.tap(find.byKey(const ValueKey('cloud_verify_otp_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('cloud_account_tile')), findsOneWidget);
    expect(find.textContaining('1100 credits'), findsOneWidget);
    expect(find.byKey(const ValueKey('cloud_consent_switch')), findsOneWidget);

    // Consent on, then off again (withdrawal is as easy as granting).
    await tester.ensureVisible(
      find.byKey(const ValueKey('cloud_consent_switch')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cloud_consent_switch')));
    await tester.pumpAndSettle();
    expect(client.consentChanges, [true]);
    await tester.ensureVisible(
      find.byKey(const ValueKey('cloud_consent_switch')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cloud_consent_switch')));
    await tester.pumpAndSettle();
    expect(client.consentChanges, [true, false]);
    expect(find.text('Consent off'), findsOneWidget);
  });

  testWidgets('settings cloud tile opens the cloud page when flag is on', (
    tester,
  ) async {
    await pumpTestApp(
      tester,
      config: _cloudConfig(configured: true),
      cloudClient: FakeCloudGatewayClient(),
    );
    await _openSettingsCloudTile(tester);
    expect(find.byKey(const ValueKey('cloud_ai_tile')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cloud_ai_tile')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cloud_email_field')), findsOneWidget);
  });
}
