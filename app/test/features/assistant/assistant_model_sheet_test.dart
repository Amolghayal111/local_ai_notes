import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/core/config/feature_flags.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/local_model_fakes.dart';
import '../../helpers/test_app.dart';

Future<void> _openAssistant(WidgetTester tester) async {
  await tester.tap(find.text('Assistant'));
  await tester.pumpAndSettle();
}

/// Drags the sheet's list until [finder] is built (ListView is lazy).
Future<void> _scrollSheetTo(
  WidgetTester tester,
  Finder finder, {
  bool reverse = false,
}) async {
  for (var i = 0; i < 15; i++) {
    if (finder.evaluate().isNotEmpty) {
      // Built is not enough: it may sit partly outside the sheet viewport.
      await tester.ensureVisible(finder);
      await tester.pump(const Duration(milliseconds: 120));
      return;
    }
    await tester.drag(
      find.byType(ListView).last,
      reverse ? const Offset(0, 260) : const Offset(0, -260),
    );
    await tester.pump(const Duration(milliseconds: 120));
  }
}

void main() {
  testWidgets('bottom tab taps vibrate and model completion notifies', (
    tester,
  ) async {
    final feedback = FakeCompletionFeedback();
    final store = FakeLocalModelStore();
    await pumpTestApp(
      tester,
      features: const FeatureFlags(localModel: true),
      deviceMemory: FakeDeviceMemoryProvider(8000000000),
      localModelStore: store,
      completionFeedback: feedback,
    );

    await tester.tap(find.text('Assistant'));
    await tester.pumpAndSettle();
    expect(feedback.tabTapCalls, 1);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(feedback.tabTapCalls, 2);

    // Download completion in the chat sheet pings exactly once.
    await tester.tap(find.text('Assistant'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('assistant_model_button')));
    await tester.pumpAndSettle();
    final download = find.byKey(
      const ValueKey('assistant_model_download_qwen3-0.6b-q4'),
    );
    await tester.tap(download);
    await tester.pumpAndSettle();
    expect(feedback.completionCalls, 0);
    store.completeDownload();
    await tester.pumpAndSettle();
    expect(feedback.completionCalls, 1);
  });

  testWidgets('suggestion chips hide after ten seconds', (tester) async {
    await pumpTestApp(tester);
    await _openAssistant(tester);

    expect(
      find.byKey(const ValueKey('assistant_suggestion_0')),
      findsOneWidget,
    );
    expect(find.text('Is my data private?'), findsOneWidget);

    await tester.pump(const Duration(seconds: 10));
    await tester.pump();

    expect(find.byKey(const ValueKey('assistant_suggestion_0')), findsNothing);
    expect(find.text('Is my data private?'), findsNothing);
    // The chat input stays available after the chips hide.
    expect(find.byKey(const ValueKey('assistant_input_field')), findsOneWidget);
  });

  testWidgets('FAQ button opens saved questions and answers only', (
    tester,
  ) async {
    await pumpTestApp(tester);
    await _openAssistant(tester);

    await tester.tap(find.byKey(const ValueKey('assistant_faq_button')));
    await tester.pumpAndSettle();

    expect(find.text('Saved questions & answers'), findsOneWidget);
    expect(find.byKey(const ValueKey('faq_item_privacy')), findsOneWidget);
    expect(find.byKey(const ValueKey('faq_item_backup')), findsOneWidget);
    // The dialog is Q&A only: no chat input inside it.
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byKey(const ValueKey('assistant_input_field')),
      ),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('faq_item_privacy')));
    await tester.pumpAndSettle();
    expect(find.textContaining('stored only in this app'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('faq_close_button')));
    await tester.pumpAndSettle();
    expect(find.text('Saved questions & answers'), findsNothing);
    expect(find.byKey(const ValueKey('assistant_input_field')), findsOneWidget);
  });

  testWidgets('model sheet recommends by RAM and downloads the Qwen model', (
    tester,
  ) async {
    final store = FakeLocalModelStore();
    await pumpTestApp(
      tester,
      features: const FeatureFlags(localModel: true),
      deviceMemory: FakeDeviceMemoryProvider(8000000000),
      localModelStore: store,
    );
    await _openAssistant(tester);

    await tester.tap(find.byKey(const ValueKey('assistant_model_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('assistant_model_sheet')), findsOneWidget);
    expect(find.textContaining('8.0 GB RAM'), findsOneWidget);
    expect(find.text('Fastest'), findsOneWidget);
    // Largest fitting catalog model is badged best; 0.6B is fastest.
    // (The best-fit card is below the fold; scroll it into view first.)
    await _scrollSheetTo(tester, find.text('Best for your phone'));
    await tester.pumpAndSettle();
    expect(find.text('Best for your phone'), findsOneWidget);
    expect(store.downloadCalls, 0, reason: 'nothing downloads automatically');

    final download = find.byKey(
      const ValueKey('assistant_model_download_qwen3-0.6b-q4'),
    );
    await _scrollSheetTo(tester, download, reverse: true);
    await tester.tap(download);
    await tester.pumpAndSettle();
    expect(store.downloadCalls, 1);
    expect(store.lastDownloadSpec?.id, 'qwen3-0.6b-q4');

    store.emitProgress(0.5);
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey('assistant_model_progress_qwen3-0.6b-q4')),
      findsOneWidget,
    );

    store.completeDownload();
    await tester.pumpAndSettle();
    expect(find.text('Installed'), findsOneWidget);
    expect(find.textContaining('Active: Qwen3 0.6B'), findsWidgets);
  });

  testWidgets('model sheet import and URL flows fill the custom slot', (
    tester,
  ) async {
    final store = FakeLocalModelStore();
    final picker = FakeLocalModelFilePicker('/picked/my-model.gguf');
    await pumpTestApp(
      tester,
      features: const FeatureFlags(localModel: true),
      deviceMemory: FakeDeviceMemoryProvider(8000000000),
      localModelStore: store,
      localModelPicker: picker,
    );
    await _openAssistant(tester);
    await tester.tap(find.byKey(const ValueKey('assistant_model_button')));
    await tester.pumpAndSettle();

    // URL first: http is refused, https starts a custom download.
    final urlButton = find.byKey(const ValueKey('assistant_model_url_button'));
    await _scrollSheetTo(tester, urlButton);
    await tester.tap(urlButton);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('assistant_model_url_field')),
      'http://example.com/model.gguf',
    );
    await tester.tap(
      find.byKey(const ValueKey('assistant_model_url_download_button')),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Paste a full HTTPS link'), findsOneWidget);
    expect(store.downloadCalls, 0);

    await tester.enterText(
      find.byKey(const ValueKey('assistant_model_url_field')),
      'https://example.com/model.gguf',
    );
    await tester.tap(
      find.byKey(const ValueKey('assistant_model_url_download_button')),
    );
    // Indeterminate progress (unknown total) never settles; pump a few
    // frames instead of pumpAndSettle.
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(store.downloadCalls, 1);
    expect(store.lastDownloadUrl.toString(), 'https://example.com/model.gguf');
    expect(store.lastDownloadSpec?.id, 'custom');
    expect(
      find.byKey(const ValueKey('assistant_custom_progress')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('assistant_custom_cancel_button')),
    );
    await tester.pumpAndSettle();

    // Import from storage fills the same custom slot.
    final importButton = find.byKey(
      const ValueKey('assistant_model_import_button'),
    );
    await _scrollSheetTo(tester, importButton);
    await tester.tap(importButton);
    await tester.pumpAndSettle();
    expect(picker.calls, 1);
    expect(store.importCalls, 1);
    expect(find.text('Your GGUF is installed'), findsOneWidget);
  });

  testWidgets('which-models info explains what will and will not work', (
    tester,
  ) async {
    await pumpTestApp(
      tester,
      features: const FeatureFlags(localModel: true),
      deviceMemory: FakeDeviceMemoryProvider(8000000000),
    );
    await _openAssistant(tester);
    await tester.tap(find.byKey(const ValueKey('assistant_model_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('assistant_model_info_button')));
    await tester.pumpAndSettle();

    expect(find.text('Which models work?'), findsOneWidget);
    expect(find.textContaining('GGUF chat/instruct'), findsWidgets);
    expect(find.textContaining('Q4_K_M'), findsWidgets);
    expect(find.textContaining('Will not work'), findsOneWidget);
    expect(find.textContaining('Whisper speech models'), findsWidgets);
    expect(find.textContaining('.safetensors'), findsWidgets);
  });

  testWidgets('low-RAM phones see too-big badges and disabled custom options', (
    tester,
  ) async {
    final store = FakeLocalModelStore();
    await pumpTestApp(
      tester,
      features: const FeatureFlags(localModel: true),
      deviceMemory: FakeDeviceMemoryProvider(2000000000),
      localModelStore: store,
    );
    await _openAssistant(tester);
    await tester.tap(find.byKey(const ValueKey('assistant_model_button')));
    await tester.pumpAndSettle();

    expect(find.text('Too big for this phone'), findsWidgets);
    await _scrollSheetTo(
      tester,
      find.byKey(const ValueKey('assistant_model_import_button')),
    );
    await tester.pumpAndSettle();
    final importButton = tester.widget<FilledButton>(
      find.byKey(const ValueKey('assistant_model_import_button')),
    );
    expect(importButton.onPressed, isNull);
    final urlButton = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('assistant_model_url_button')),
    );
    expect(urlButton.onPressed, isNull);
    expect(store.downloadCalls, 0);
  });
}
