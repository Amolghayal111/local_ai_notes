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

Future<void> _scrollToTile(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('local_model_tile')),
    150,
    scrollable: _settingsScrollable(),
  );
  await tester.pumpAndSettle();
}

const _smartOn = FeatureFlags(localModel: true);

void main() {
  testWidgets('low-RAM device shows the gate message and no download', (
    tester,
  ) async {
    final store = FakeLocalModelStore();
    await pumpTestApp(
      tester,
      features: _smartOn,
      deviceMemory: FakeDeviceMemoryProvider(2_000_000_000),
      localModelStore: store,
    );

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await _scrollToTile(tester);

    expect(find.text('On-device intent model'), findsOneWidget);
    expect(find.textContaining('Needs 6 GB+'), findsOneWidget);
    expect(find.textContaining('2.0 GB RAM'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('local_model_download_button')),
      findsNothing,
    );
    expect(store.downloadCalls, 0);
  });

  testWidgets('6 GB-class device can download, install, and delete', (
    tester,
  ) async {
    final store = FakeLocalModelStore();
    await pumpTestApp(
      tester,
      features: _smartOn,
      deviceMemory: FakeDeviceMemoryProvider(8_000_000_000),
      localModelStore: store,
    );

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await _scrollToTile(tester);

    final download = find.byKey(const ValueKey('local_model_download_button'));
    expect(download, findsOneWidget);
    expect(find.textContaining('Apache-2.0'), findsOneWidget);
    expect(store.downloadCalls, 0, reason: 'nothing downloads automatically');

    await tester.tap(download);
    await tester.pumpAndSettle();
    expect(store.downloadCalls, 1);
    expect(find.byKey(const ValueKey('local_model_progress')), findsOneWidget);

    store.emitProgress(0.5);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('50%'), findsOneWidget);

    store.completeDownload();
    await tester.pumpAndSettle();
    expect(find.text('Installed'), findsOneWidget);

    final delete = find.byKey(const ValueKey('local_model_delete_button'));
    await tester.scrollUntilVisible(
      delete,
      150,
      scrollable: _settingsScrollable(),
    );
    await tester.pumpAndSettle();
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.text('Delete intent model?'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('confirm_delete_local_model_button')),
    );
    await tester.pumpAndSettle();
    expect(store.deleteCalls, 1);
    expect(find.text('Installed'), findsNothing);
  });

  testWidgets('intent model tile is hidden when FEATURE_LOCAL_MODEL is off', (
    tester,
  ) async {
    await pumpTestApp(tester, features: FeatureFlags.disabled);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('local_model_tile')), findsNothing);
    expect(find.text('On-device intent model'), findsNothing);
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
