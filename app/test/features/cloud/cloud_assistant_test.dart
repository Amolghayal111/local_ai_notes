import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/data/assistant/faq_repository.dart';
import 'package:local_ai_notes/domain/assistant/assistant_reply.dart';
import 'package:local_ai_notes/domain/assistant/faq_matcher.dart';
import 'package:local_ai_notes/features/assistant/application/local_assistant_service.dart';
import 'package:local_ai_notes/features/cloud/application/cloud_assistant_summarizer.dart';
import 'package:local_ai_notes/features/cloud/domain/cloud_gateway.dart';

import '../../helpers/cloud_fakes.dart';
import '../../helpers/test_app.dart';

FaqMatcher _matcher() {
  final source = File('assets/faq/faq_en.json').readAsStringSync();
  return FaqMatcher(parseFaqCatalog(source));
}

void main() {
  group('assistant cloud summary step (Phase 5)', () {
    test('cloud summary is used after the on-device model', () async {
      final harness = createTestHarness();
      final note = await harness.repository.createNote(
        title: 'Clinic reminder',
        body: 'Bring insurance card on Friday. Confirm the blood test.',
      );
      final cloud = FakeCloudNoteSummarizer(result: 'Friday checkup summary.');
      final service = LocalAssistantService(
        repository: harness.repository,
        faqMatcher: _matcher(),
        cloudSummarizer: cloud,
      );

      final reply = await service.handle('summarize Clinic reminder');

      expect(reply.kind, AssistantReplyKind.summary);
      expect(reply.text, contains('(cloud)'));
      expect(reply.text, contains('Friday checkup summary.'));
      expect(reply.notes.single.note.id, note.id);
      expect(cloud.calls, 1);
      expect(cloud.lastBody, contains('insurance card'));
    });

    test('falls back to extractive when the cloud returns null', () async {
      final harness = createTestHarness();
      await harness.repository.createNote(
        title: 'Clinic reminder',
        body: 'Bring insurance card on Friday. Confirm the blood test.',
      );
      final service = LocalAssistantService(
        repository: harness.repository,
        faqMatcher: _matcher(),
        cloudSummarizer: FakeCloudNoteSummarizer(result: null),
      );

      final reply = await service.handle('summarize Clinic reminder');

      expect(reply.kind, AssistantReplyKind.summary);
      expect(reply.text, isNot(contains('(cloud)')));
    });

    test('falls back to extractive when the cloud throws', () async {
      final harness = createTestHarness();
      await harness.repository.createNote(
        title: 'Clinic reminder',
        body: 'Bring insurance card on Friday. Confirm the blood test.',
      );
      final service = LocalAssistantService(
        repository: harness.repository,
        faqMatcher: _matcher(),
        cloudSummarizer: FakeCloudNoteSummarizer(
          throwError: StateError('down'),
        ),
      );

      final reply = await service.handle('summarize Clinic reminder');

      expect(reply.kind, AssistantReplyKind.summary);
      expect(reply.text, isNot(contains('(cloud)')));
    });

    test('ambiguous notes never reach the cloud', () async {
      final harness = createTestHarness();
      await harness.repository.createNote(
        title: 'Clinic reminder',
        body: 'one',
      );
      await harness.repository.createNote(title: 'Clinic visit', body: 'two');
      final cloud = FakeCloudNoteSummarizer();
      final service = LocalAssistantService(
        repository: harness.repository,
        faqMatcher: _matcher(),
        cloudSummarizer: cloud,
      );

      final reply = await service.handle('summarize Clinic');

      expect(cloud.calls, 0);
      expect(reply.kind, AssistantReplyKind.noteResults);
    });
  });

  group('GatewayCloudSummarizer consent gate', () {
    const consentAccount = CloudAccount(
      email: 'user@example.com',
      plan: 'free',
      balanceCredits: 1100,
      trialActive: true,
      trialDaysRemaining: 29,
      cloudConsentGranted: true,
    );
    const noConsentAccount = CloudAccount(
      email: 'user@example.com',
      plan: 'free',
      balanceCredits: 1100,
      trialActive: true,
      trialDaysRemaining: 29,
      cloudConsentGranted: false,
    );

    test('sends only with consent and returns the gateway text', () async {
      final client = FakeCloudGatewayClient();
      final summarizer = GatewayCloudSummarizer(
        client: client,
        sessionProvider: () async => const CloudSession(
          accessToken: 't',
          refreshToken: 'r',
          account: consentAccount,
        ),
      );

      final text = await summarizer.summarizeNote(title: 'T', body: 'Body.');

      expect(text, 'Cloud summary of the note.');
      expect(client.summarizeCalls, 1);
      expect(client.lastSummarizeText, 'Body.');
    });

    test('without consent nothing is sent', () async {
      final client = FakeCloudGatewayClient();
      final summarizer = GatewayCloudSummarizer(
        client: client,
        sessionProvider: () async => const CloudSession(
          accessToken: 't',
          refreshToken: 'r',
          account: noConsentAccount,
        ),
      );

      final text = await summarizer.summarizeNote(title: 'T', body: 'Body.');

      expect(text, isNull);
      expect(client.summarizeCalls, 0);
    });

    test('signed out returns null without calling the gateway', () async {
      final client = FakeCloudGatewayClient();
      final summarizer = GatewayCloudSummarizer(
        client: client,
        sessionProvider: () async => null,
      );

      expect(await summarizer.summarizeNote(title: 'T', body: 'Body.'), isNull);
      expect(client.summarizeCalls, 0);
    });
  });
}
