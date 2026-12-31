import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/core/config/feature_flags.dart';
import 'package:local_ai_notes/features/settings/presentation/settings_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/local_model_fakes.dart';
import '../../helpers/test_app.dart';

Finder _settingsScrollable() => find
    .descendant(
      of: find.byType(SettingsPage),
      matching: find.byType(Scrollable),
    )
    .first;

/// Drags the chat-model page list until [finder] is built.
Future<void> _scrollPageTo(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 15; i++) {
    if (finder.evaluate().isNotEmpty) {
      await tester.ensureVisible(finder);
      await tester.pump(const Duration(milliseconds: 120));
      return;
    }
    await tester.drag(find.byType(ListView).last, const Offset(0, -260));
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Future<void> _openChatModelPage(WidgetTester tester) async {
  await tester.tap(find.text('Settings'));
  await tester.pumpAndSettle();
  final tile = find.byKey(const ValueKey('chat_model_tile'));
  await tester.scrollUntilVisible(tile, 150, scrollable: _settingsScrollable());
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

const _smartOn = FeatureFlags(localModel: true);

void main() {
  testWidgets('settings stacks Speech model and Chat model tiles', (
    tester,
  ) async {
    await pumpTestApp(tester, features: _smartOn);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    final speech = find.byKey(const ValueKey('on_device_models_tile'));
    await tester.scrollUntilVisible(
      speech,
      200,
      scrollable: _settingsScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('Speech model'), findsWidgets);

    final chat = find.byKey(const ValueKey('chat_model_tile'));
    await tester.scrollUntilVisible(
      chat,
      200,
      scrollable: _settingsScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('Chat model'), findsWidgets);
    expect(chat, findsOneWidget);
  });

  testWidgets('low-RAM device shows too-big models on the chat page', (
    tester,
  ) async {
    final store = FakeLocalModelStore();
    await pumpTestApp(
      tester,
      features: _smartOn,
      deviceMemory: FakeDeviceMemoryProvider(2000000000),
      localModelStore: store,
    );
    await _openChatModelPage(tester);

    expect(find.text('Chat model'), findsWidgets);
    expect(find.textContaining('about 2.0 GB RAM'), findsOneWidget);
    expect(find.text('Too big for this phone'), findsWidgets);
    expect(store.downloadCalls, 0);
  });

  testWidgets('6 GB-class device can download, install, and delete', (
    tester,
  ) async {
    final store = FakeLocalModelStore();
    await pumpTestApp(
      tester,
      features: _smartOn,
      deviceMemory: FakeDeviceMemoryProvider(8000000000),
      localModelStore: store,
    );
    await _openChatModelPage(tester);

    final download = find.byKey(
      const ValueKey('assistant_model_download_qwen3-0.6b-q4'),
    );
    expect(download, findsOneWidget);
    expect(find.textContaining('Apache-2.0'), findsWidgets);
    expect(store.downloadCalls, 0, reason: 'nothing downloads automatically');

    await tester.tap(download);
    await tester.pumpAndSettle();
    expect(store.downloadCalls, 1);
    expect(
      find.byKey(const ValueKey('assistant_model_progress_qwen3-0.6b-q4')),
      findsOneWidget,
    );

    store.emitProgress(0.5);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('50%'), findsOneWidget);

    store.completeDownload();
    await tester.pumpAndSettle();
    expect(find.text('Installed'), findsOneWidget);

    final delete = find.byKey(
      const ValueKey('assistant_model_delete_qwen3-0.6b-q4'),
    );
    await _scrollPageTo(tester, delete);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.text('Delete Qwen3 0.6B (Q4)?'), findsOneWidget);

    await tester.tap(
      find.byKey(
        const ValueKey('confirm_delete_assistant_model_qwen3-0.6b-q4'),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.deleteCalls, 1);
    expect(find.text('Installed'), findsNothing);
  });

  testWidgets('chat model tile is hidden when FEATURE_LOCAL_MODEL is off', (
    tester,
  ) async {
    await pumpTestApp(tester, features: FeatureFlags.disabled);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('chat_model_tile')), findsNothing);
    expect(find.text('Chat model'), findsNothing);
  });

  testWidgets('developer card shows GitHub info and help button', (
    tester,
  ) async {
    await pumpTestApp(tester);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    final card = find.byKey(const ValueKey('developer_card'));
    await tester.scrollUntilVisible(
      card,
      200,
      scrollable: _settingsScrollable(),
    );
    await tester.pumpAndSettle();

    expect(card, findsOneWidget);
    expect(find.text('@Amolghayal111'), findsOneWidget);
    expect(find.textContaining('github.com/Amolghayal111'), findsWidgets);
    expect(find.byKey(const ValueKey('developer_help_button')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('developer_github_button')),
      findsOneWidget,
    );

    // Tapping help must never crash the page (in tests there is no
    // browser plugin, so it reports in-app or no-ops).
    await tester.ensureVisible(
      find.byKey(const ValueKey('developer_help_button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('developer_help_button')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('developer_card')), findsOneWidget);
  });

  testWidgets('semantic fallback finds notes despite a search typo', (
    tester,
  ) async {
    final harness = createTestHarness();
    await harness.repository.createNote(
      title: 'Doctor visit',
      body: 'Bring insurance card and reports',
    );
    await pumpTestApp(tester, harness: harness);

    await tester.enterText(
      find.byKey(const ValueKey('notes_search_field')),
      'insurence',
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(find.text('Doctor visit'), findsOneWidget);
  });
}
