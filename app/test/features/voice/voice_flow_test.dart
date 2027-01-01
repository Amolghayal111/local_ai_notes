import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/core/config/app_config.dart';
import 'package:local_ai_notes/core/config/feature_flags.dart';
import 'package:local_ai_notes/core/providers/app_providers.dart';
import 'package:local_ai_notes/domain/entities/note.dart';
import 'package:local_ai_notes/features/settings/presentation/settings_page.dart';
import 'package:local_ai_notes/features/voice/domain/voice_model.dart';
import 'package:local_ai_notes/features/voice/presentation/voice_model_info.dart';
import 'package:local_ai_notes/features/voice/presentation/voice_models_page.dart';
import 'package:local_ai_notes/features/voice/presentation/voice_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/local_model_fakes.dart';
import '../../helpers/test_app.dart';
import '../../helpers/voice_fakes.dart';

const FeatureFlags _voiceOn = FeatureFlags(voice: true);

Finder _settingsScrollable() => find
    .descendant(
      of: find.byType(SettingsPage),
      matching: find.byType(Scrollable),
    )
    .first;

Finder _voiceScrollable() => find
    .descendant(of: find.byType(VoicePage), matching: find.byType(Scrollable))
    .first;

Finder _modelsScrollable() => find
    .descendant(
      of: find.byType(VoiceModelsPage),
      matching: find.byType(Scrollable),
    )
    .first;

Future<void> _scrollSettingsTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    150,
    scrollable: _settingsScrollable(),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollVoiceTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 150, scrollable: _voiceScrollable());
  await tester.pumpAndSettle();
}

Future<void> _scrollModelsTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200, scrollable: _modelsScrollable());
  await tester.pumpAndSettle();
}

Future<void> _openVoiceTab(WidgetTester tester) async {
  await tester.tap(find.text('Voice'));
  await tester.pumpAndSettle();
}

Future<void> _enableVoice(WidgetTester tester) async {
  final enable = find.byKey(const ValueKey('voice_enable_button'));
  await _scrollVoiceTo(tester, enable);
  await tester.tap(enable);
  await tester.pumpAndSettle();
}

Future<void> _openModelsFromSettings(WidgetTester tester) async {
  await tester.tap(find.text('Settings'));
  await tester.pumpAndSettle();
  final tile = find.byKey(const ValueKey('on_device_models_tile'));
  await _scrollSettingsTo(tester, tile);
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

Future<TestGesture> _holdMic(
  WidgetTester tester,
  FakeVoiceRecorder recorder,
) async {
  final ptt = find.byKey(const ValueKey('voice_ptt_button'));
  await _scrollVoiceTo(tester, ptt);
  final gesture = await tester.startGesture(tester.getCenter(ptt));
  await tester.pump();
  await tester.pump();
  expect(recorder.isRecording, isTrue);
  return gesture;
}

void main() {
  testWidgets(
    'voice tab, settings entry, and model manager are hidden without FEATURE_VOICE',
    (tester) async {
      final store = FakeVoiceModelStore();
      await pumpTestApp(tester, modelStore: store);

      expect(find.byType(NavigationDestination), findsNWidgets(3));
      expect(find.text('Voice'), findsNothing);

      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await _scrollSettingsTo(tester, find.text('Speech model'));

      expect(find.text('Speech model'), findsOneWidget);
      expect(find.text('Soon'), findsOneWidget);
      expect(find.byKey(const ValueKey('on_device_models_tile')), findsNothing);
      final tile = tester.widget<ListTile>(
        find.widgetWithText(ListTile, 'Speech model'),
      );
      expect(tile.enabled, isFalse);
      expect(tile.onTap, isNull);
      expect(store.downloadRequests, isEmpty);
      expect(store.installedRequests, isEmpty);
    },
  );

  testWidgets(
    'FEATURE_VOICE opens the model manager from Settings and lists model details',
    (tester) async {
      final store = FakeVoiceModelStore();
      await pumpTestApp(tester, features: _voiceOn, modelStore: store);

      expect(find.byType(NavigationDestination), findsNWidgets(4));
      expect(find.text('Voice'), findsOneWidget);

      await _openModelsFromSettings(tester);

      expect(find.byType(VoiceModelsPage), findsOneWidget);
      expect(find.text('On-device models'), findsOneWidget);
      // Nothing downloads until the user asks for it.
      expect(store.downloadRequests, isEmpty);

      for (final model in VoiceModelCatalog.models) {
        final card = find.byKey(ValueKey('model_card_${model.id}'));
        await _scrollModelsTo(tester, card);
        expect(card, findsOneWidget);
        expect(find.textContaining(model.sizeLabel), findsWidgets);
        expect(find.textContaining(model.languageLabel), findsWidgets);
        expect(find.textContaining(model.sha256), findsOneWidget);
        expect(find.textContaining('License: MIT'), findsWidgets);
        expect(
          find.textContaining('Source: ggerganov/whisper.cpp'),
          findsWidgets,
        );
        expect(
          find.byKey(ValueKey('download_model_${model.id}')),
          findsOneWidget,
        );
        expect(find.byKey(ValueKey('delete_model_${model.id}')), findsNothing);
      }
      await _scrollModelsTo(tester, find.textContaining('No model is bundled'));
      expect(find.textContaining('No model is bundled'), findsOneWidget);
      expect(store.downloadRequests, isEmpty);

      // Back in Settings, then the Voice tab offers model setup.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);

      await _openVoiceTab(tester);
      expect(find.text('No speech model yet'), findsOneWidget);
      final choose = find.byKey(const ValueKey('voice_choose_model_button'));
      await _scrollVoiceTo(tester, choose);
      await tester.tap(choose);
      await tester.pumpAndSettle();
      expect(find.byType(VoiceModelsPage), findsOneWidget);
    },
  );

  testWidgets('voice input starts on and can be switched off and back on', (
    tester,
  ) async {
    final store = FakeVoiceModelStore();
    await pumpTestApp(tester, features: _voiceOn, modelStore: store);

    await _openVoiceTab(tester);
    expect(find.text('No speech model yet'), findsOneWidget);
    expect(find.byKey(const ValueKey('voice_enable_button')), findsNothing);

    // Turn Voice input off in Settings.
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    final voiceSwitch = find.byKey(const ValueKey('voice_input_switch'));
    expect(tester.widget<SwitchListTile>(voiceSwitch).value, isTrue);
    await tester.tap(voiceSwitch);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(voiceSwitch).value, isFalse);

    // Text cleanup starts on and can be switched off and back on.
    final cleanupSwitch = find.byKey(const ValueKey('voice_cleanup_switch'));
    await _scrollSettingsTo(tester, cleanupSwitch);
    expect(tester.widget<SwitchListTile>(cleanupSwitch).value, isTrue);
    await tester.tap(cleanupSwitch);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(cleanupSwitch).value, isFalse);
    await tester.tap(cleanupSwitch);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(cleanupSwitch).value, isTrue);

    // The Voice tab explains the switch is off and can turn it back on.
    await _openVoiceTab(tester);
    expect(find.text('Voice input is off'), findsOneWidget);
    expect(find.text('No speech model yet'), findsNothing);
    await _enableVoice(tester);
    expect(find.text('No speech model yet'), findsOneWidget);
    expect(store.downloadRequests, isEmpty);
  });

  testWidgets(
    'model download shows progress, recovers from a checksum failure, and deletes after confirmation',
    (tester) async {
      final store = FakeVoiceModelStore();
      await pumpTestApp(tester, features: _voiceOn, modelStore: store);
      await _openModelsFromSettings(tester);

      // Download starts on tap and shows determinate progress.
      final download = find.byKey(const ValueKey('download_model_tiny-en'));
      await _scrollModelsTo(tester, download);
      await tester.tap(download);
      await tester.pumpAndSettle();
      expect(store.downloadRequests, ['tiny-en']);
      expect(
        find.byKey(const ValueKey('download_progress_tiny-en')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('delete_model_tiny-en')), findsNothing);

      store.emitDownloadProgress('tiny-en', 0.5);
      await tester.pumpAndSettle();
      expect(find.text('50% · 37.1 MB of 74.1 MB'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byKey(const ValueKey('download_progress_tiny-en')),
      );
      expect(bar.value, closeTo(0.5, 0.0001));

      // Cancelling stops the transfer and returns to the download button.
      await tester.tap(
        find.byKey(const ValueKey('cancel_download_model_tiny-en')),
      );
      await tester.pumpAndSettle();
      expect(store.cancelledDownloads, ['tiny-en']);
      expect(download, findsOneWidget);
      expect(
        find.byKey(const ValueKey('download_progress_tiny-en')),
        findsNothing,
      );

      // A bad checksum is reported with a retry action.
      store.downloadError = const FormatException('digest mismatch');
      await tester.tap(download);
      await tester.pumpAndSettle();
      final error = tester.widget<Text>(
        find.byKey(const ValueKey('model_error_tiny-en')),
      );
      expect(error.data, contains('SHA-256 checksum'));
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Installed'), findsNothing);
      expect(find.byKey(const ValueKey('delete_model_tiny-en')), findsNothing);

      // Retrying completes and marks the model installed.
      await tester.tap(download);
      await tester.pumpAndSettle();
      expect(store.downloadRequests, ['tiny-en', 'tiny-en', 'tiny-en']);
      store.emitDownloadProgress('tiny-en', 1);
      await tester.pumpAndSettle();
      expect(find.text('100% · 74.1 MB of 74.1 MB'), findsOneWidget);
      await store.completeDownload('tiny-en');
      await tester.pumpAndSettle();
      expect(find.text('Installed'), findsOneWidget);
      expect(store.installedIds, contains('tiny-en'));
      final delete = find.byKey(const ValueKey('delete_model_tiny-en'));
      expect(delete, findsOneWidget);

      // Cancelling the confirmation keeps the model.
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(find.text('Delete model?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(store.deleteRequests, isEmpty);
      expect(find.text('Installed'), findsOneWidget);

      // Confirming deletes the model from this device.
      await tester.tap(delete);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('confirm_delete_model_button')),
      );
      await tester.pumpAndSettle();
      expect(store.deleteRequests, ['tiny-en']);
      expect(store.installedIds, isEmpty);
      expect(find.text('Installed'), findsNothing);
      expect(find.text('Not downloaded'), findsWidgets);
      expect(download, findsOneWidget);
    },
  );

  testWidgets('dictate, edit the transcript, and save it as a voice note', (
    tester,
  ) async {
    final harness = createTestHarness();
    final recorder = FakeVoiceRecorder();
    final transcriber = FakeVoiceTranscriber()
      ..transcript = 'call the clinic tomorrow at noon';
    final store = FakeVoiceModelStore(installed: ['tiny-en']);
    await pumpTestApp(
      tester,
      harness: harness,
      features: _voiceOn,
      recorder: recorder,
      transcriber: transcriber,
      modelStore: store,
    );

    await _openVoiceTab(tester);

    expect(find.text('Speech model ready'), findsOneWidget);
    expect(find.textContaining('Tiny English'), findsOneWidget);
    // Language line plus the can/cannot capability line both say this.
    expect(find.textContaining('English only'), findsWidgets);

    // Hold the mic, speak for 1.5 seconds, then release.
    final gesture = await _holdMic(tester, recorder);
    expect(find.text('Recording… release to transcribe'), findsOneWidget);
    recorder.emitSeconds(1.5);
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey('voice_recording_duration')),
      findsOneWidget,
    );
    expect(find.text('1.5s'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();

    // The transcript goes into the note body only; the title stays empty
    // for the user (with an add-a-title hint), never auto-filled.
    final review = find.byKey(const ValueKey('voice_review_card'));
    await _scrollVoiceTo(tester, review);
    expect(review, findsOneWidget);
    expect(find.text('Transcript ready'), findsOneWidget);
    final transcriptField = find.byKey(
      const ValueKey('voice_transcript_field'),
    );
    final titleField = find.byKey(const ValueKey('voice_title_field'));
    // Default cleanup polish capitalizes and adds the final period.
    expect(
      tester.widget<TextField>(transcriptField).controller!.text,
      'Call the clinic tomorrow at noon.',
    );
    expect(tester.widget<TextField>(titleField).controller!.text, '');
    expect(find.byKey(const ValueKey('voice_add_title_hint')), findsOneWidget);
    expect(transcriber.lastSamples!.length, 24000);
    expect(transcriber.loadedPath, '/fake/whisper_models/ggml-tiny.en.bin');
    expect(transcriber.loadedLanguage, 'en');

    // Edit both fields and save.
    await tester.enterText(titleField, 'Clinic reminder');
    await tester.enterText(
      transcriptField,
      'Call the clinic tomorrow at noon and ask about refills.',
    );
    final save = find.byKey(const ValueKey('voice_save_button'));
    await _scrollVoiceTo(tester, save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    // Saved locally with the voice source and the review form is reset.
    final notes = await harness.repository.watchNotes().first;
    expect(notes, hasLength(1));
    expect(notes.single.note.title, 'Clinic reminder');
    expect(
      notes.single.note.body,
      'Call the clinic tomorrow at noon and ask about refills.',
    );
    expect(notes.single.note.source, NoteSource.voice);
    expect(find.text('Saved to Notes'), findsOneWidget);
    expect(find.byKey(const ValueKey('voice_review_card')), findsNothing);

    // The snackbar action opens the saved note in the editor.
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Edit note'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('note_title_field')))
          .controller!
          .text,
      'Clinic reminder',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('note_body_field')))
          .controller!
          .text,
      'Call the clinic tomorrow at noon and ask about refills.',
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Notes tab lists the saved voice note.
    await tester.tap(find.text('Notes'));
    await tester.pumpAndSettle();
    expect(find.text('Clinic reminder'), findsOneWidget);
    expect(find.textContaining('ask about refills'), findsOneWidget);
  });

  testWidgets(
    'shows actionable notices for denied permission, short takes, and silence',
    (tester) async {
      final recorder = FakeVoiceRecorder();
      final transcriber = FakeVoiceTranscriber();
      final store = FakeVoiceModelStore(installed: ['tiny-en']);
      await pumpTestApp(
        tester,
        features: _voiceOn,
        recorder: recorder,
        transcriber: transcriber,
        modelStore: store,
      );
      await _openVoiceTab(tester);
      final ptt = find.byKey(const ValueKey('voice_ptt_button'));

      // 1. Microphone permission is denied.
      recorder.permissionGranted = false;
      await _scrollVoiceTo(tester, ptt);
      var gesture = await tester.startGesture(tester.getCenter(ptt));
      await tester.pump();
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('voice_notice_banner')), findsOneWidget);
      expect(
        find.textContaining('Microphone permission is needed to dictate'),
        findsOneWidget,
      );
      expect(recorder.startCalls, 0);
      expect(transcriber.transcribeCalls, 0);

      // 2. Releasing immediately is too short, and the old notice is cleared
      // as soon as a new take starts.
      recorder.permissionGranted = true;
      await _scrollVoiceTo(tester, ptt);
      gesture = await tester.startGesture(tester.getCenter(ptt));
      await tester.pump();
      await tester.pump();
      expect(recorder.isRecording, isTrue);
      expect(find.byKey(const ValueKey('voice_notice_banner')), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        find.textContaining('That was too short. Hold the mic and speak'),
        findsOneWidget,
      );
      expect(transcriber.transcribeCalls, 0);

      // 3. Silence produces only whisper's marker, which is treated as no speech.
      transcriber.transcript = '[BLANK_AUDIO]';
      gesture = await _holdMic(tester, recorder);
      recorder.emitSeconds(1);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        find.textContaining('No speech was recognized. Try again'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('voice_review_card')), findsNothing);
      expect(transcriber.transcribeCalls, 1);
    },
  );

  testWidgets('tap-to-toggle capture uses distinct keys for start and stop', (
    tester,
  ) async {
    final recorder = FakeVoiceRecorder();
    final transcriber = FakeVoiceTranscriber();
    final store = FakeVoiceModelStore(installed: ['tiny-en']);
    await pumpTestApp(
      tester,
      features: _voiceOn,
      recorder: recorder,
      transcriber: transcriber,
      modelStore: store,
    );
    await _openVoiceTab(tester);

    final start = find.byKey(const ValueKey('voice_start_tap_button'));
    final stop = find.byKey(const ValueKey('voice_stop_tap_button'));
    await _scrollVoiceTo(tester, start);

    // The two capture buttons must never share a key: a duplicate would make
    // `find` ambiguous and hide which control the user actually pressed.
    expect(start, findsOneWidget);
    expect(stop, findsNothing);

    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(recorder.isRecording, isTrue);
    expect(find.byKey(const ValueKey('voice_start_tap_button')), findsNothing);
    expect(stop, findsOneWidget);

    recorder.emitSeconds(1);
    await tester.pump();
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(recorder.isRecording, isFalse);
    expect(transcriber.transcribeCalls, 1);
    expect(find.byKey(const ValueKey('voice_review_card')), findsOneWidget);
  });

  testWidgets(
    'a vanished model file shows a notice that opens the model manager',
    (tester) async {
      final recorder = FakeVoiceRecorder();
      final transcriber = FakeVoiceTranscriber();
      final store = FakeVoiceModelStore(installed: ['tiny-en']);
      await pumpTestApp(
        tester,
        features: _voiceOn,
        recorder: recorder,
        transcriber: transcriber,
        modelStore: store,
      );
      await _openVoiceTab(tester);
      expect(find.text('Speech model ready'), findsOneWidget);

      // The model file disappears between takes.
      store.installedIds.clear();
      final gesture = await _holdMic(tester, recorder);
      recorder.emitSeconds(1);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('No speech model yet'), findsOneWidget);
      expect(
        find.textContaining('Download a speech model first'),
        findsOneWidget,
      );
      expect(transcriber.transcribeCalls, 0);
      expect(find.byKey(const ValueKey('voice_review_card')), findsNothing);

      final openModels = find.byKey(
        const ValueKey('voice_notice_models_button'),
      );
      await _scrollVoiceTo(tester, openModels);
      await tester.tap(openModels);
      await tester.pumpAndSettle();
      expect(find.byType(VoiceModelsPage), findsOneWidget);
      final download = find.byKey(const ValueKey('download_model_tiny-en'));
      await _scrollModelsTo(tester, download);
      expect(download, findsOneWidget);
      expect(find.text('Not downloaded'), findsWidgets);
    },
  );

  testWidgets(
    'cancelling an in-flight transcription returns to idle and ignores late text',
    (tester) async {
      final recorder = FakeVoiceRecorder();
      final pending = Completer<String>();
      final transcriber = FakeVoiceTranscriber()
        ..pendingTranscription = pending;
      final store = FakeVoiceModelStore(installed: ['tiny-en']);
      await pumpTestApp(
        tester,
        features: _voiceOn,
        recorder: recorder,
        transcriber: transcriber,
        modelStore: store,
      );
      await _openVoiceTab(tester);

      final gesture = await _holdMic(tester, recorder);
      recorder.emitSeconds(1);
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump();

      expect(find.text('Transcribing on this device…'), findsOneWidget);
      expect(find.text('35%'), findsOneWidget);
      final cancel = find.byKey(
        const ValueKey('voice_cancel_transcribe_button'),
      );
      await _scrollVoiceTo(tester, cancel);
      await tester.tap(cancel);
      await tester.pumpAndSettle();

      expect(transcriber.cancelCalls, 1);
      expect(
        find.text('Hold the mic and speak, then release.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('voice_review_card')), findsNothing);

      // Text that arrives after cancellation is ignored.
      pending.complete('late transcript');
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('voice_review_card')), findsNothing);
      expect(
        find.text('Hold the mic and speak, then release.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('choosing the multilingual model loads it for the next take', (
    tester,
  ) async {
    final recorder = FakeVoiceRecorder();
    final transcriber = FakeVoiceTranscriber()..transcript = 'नमस्ते दोस्त';
    final store = FakeVoiceModelStore(installed: ['tiny-en', 'small-multi']);
    await pumpTestApp(
      tester,
      features: _voiceOn,
      recorder: recorder,
      transcriber: transcriber,
      modelStore: store,
    );
    await _openVoiceTab(tester);
    expect(find.textContaining('Tiny English'), findsWidgets);
    final chip = find.byKey(const ValueKey('voice_model_chip_small-multi'));
    await _scrollVoiceTo(tester, chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
    expect(find.textContaining('Small Multilingual'), findsWidgets);
    expect(find.textContaining('Multilingual (incl. Hindi)'), findsWidgets);

    final gesture = await _holdMic(tester, recorder);
    recorder.emitSeconds(0.5);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(transcriber.loadedPath, '/fake/whisper_models/ggml-small-q5_1.bin');
    expect(transcriber.loadedLanguage, 'auto');
    final transcriptField = find.byKey(
      const ValueKey('voice_transcript_field'),
    );
    await _scrollVoiceTo(tester, transcriptField);
    // Polish only appends the final period; Devanagari text is untouched.
    expect(
      tester.widget<TextField>(transcriptField).controller!.text,
      'नमस्ते दोस्त.',
    );
  });

  testWidgets(
    'models page has import and URL side by side, imports, and opens info',
    (tester) async {
      // A tall surface keeps the side-by-side selector mounted while the
      // first model card is also on screen.
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      final store = FakeVoiceModelStore();
      final picker = FakeVoiceModelFilePicker();
      await pumpTestApp(
        tester,
        features: _voiceOn,
        modelStore: store,
        modelFilePicker: picker,
      );
      await _openModelsFromSettings(tester);

      // The two ways to add a model sit side by side at the top.
      expect(
        find.byKey(const ValueKey('model_source_import_option')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('model_source_url_option')),
        findsOneWidget,
      );
      expect(find.text('Import from storage'), findsOneWidget);
      expect(find.text('Download from URL'), findsWidgets);

      // Switch to Import: cards now offer Import instead of Download.
      await tester.tap(
        find.byKey(const ValueKey('model_source_import_option')),
      );
      await tester.pumpAndSettle();
      final importTiny = find.byKey(const ValueKey('import_model_tiny-en'));
      await _scrollModelsTo(tester, importTiny);
      expect(importTiny, findsOneWidget);
      expect(
        find.byKey(const ValueKey('download_model_tiny-en')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('custom_model_url_field')),
        findsNothing,
      );

      // A wrong file is rejected with instructions, not installed.
      store.importError = const FormatException('size mismatch');
      await tester.tap(importTiny);
      await tester.pumpAndSettle();
      expect(picker.pickCalls, 1);
      expect(store.importRequests, ['tiny-en']);
      final error = tester.widget<Text>(
        find.byKey(const ValueKey('model_error_tiny-en')),
      );
      expect(error.data, contains('will not'));
      expect(error.data, contains('TinyASR'));
      expect(find.text('Installed'), findsNothing);

      // Picking the right file imports and installs the model.
      await tester.tap(importTiny);
      await tester.pumpAndSettle();
      expect(store.importRequests, ['tiny-en', 'tiny-en']);
      expect(find.text('Installed'), findsOneWidget);

      // Back to URL mode: official download buttons return.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('model_source_url_option')),
        200,
        scrollable: _modelsScrollable(),
      );
      await tester.tap(find.byKey(const ValueKey('model_source_url_option')));
      await tester.pumpAndSettle();
      final customField = find.byKey(const ValueKey('custom_model_url_field'));
      await _scrollModelsTo(tester, customField);
      expect(customField, findsOneWidget);

      // The top-right info button explains which models cannot be used.
      await tester.tap(find.byKey(const ValueKey('voice_model_info_button')));
      await tester.pumpAndSettle();
      expect(find.text('Which models work?'), findsOneWidget);
      expect(
        find.textContaining('Works in this app (whisper.cpp .bin only)'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(TextButton, 'Close'));
      await tester.pumpAndSettle();
      expect(find.text('Which models work?'), findsNothing);
    },
  );

  testWidgets('custom URL download validates HTTPS and forwards the link', (
    tester,
  ) async {
    final store = FakeVoiceModelStore();
    await pumpTestApp(tester, features: _voiceOn, modelStore: store);
    await _openModelsFromSettings(tester);

    final field = find.byKey(const ValueKey('custom_model_url_field'));
    await _scrollModelsTo(tester, field);
    final button = find.byKey(const ValueKey('custom_url_download_button'));
    await _scrollModelsTo(tester, button);

    // Plain HTTP is refused before anything is downloaded.
    await tester.enterText(field, 'http://example.com/ggml-base.en.bin');
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.textContaining('Paste a full HTTPS link'), findsOneWidget);
    expect(store.downloadRequests, isEmpty);

    // A valid HTTPS link for the picked model starts its download.
    final chip = find.byKey(const ValueKey('custom_url_model_base-en'));
    await _scrollModelsTo(tester, chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    await tester.enterText(field, 'https://example.com/ggml-base.en.bin');
    await _scrollModelsTo(tester, button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(store.downloadRequests, ['base-en']);
    expect(store.downloadUrls, [
      Uri.parse('https://example.com/ggml-base.en.bin'),
    ]);
    expect(
      find.byKey(const ValueKey('download_progress_base-en')),
      findsOneWidget,
    );
  });

  testWidgets('voice page info button and per-model can/cannot instructions', (
    tester,
  ) async {
    final store = FakeVoiceModelStore(installed: ['tiny-en', 'small-multi']);
    await pumpTestApp(tester, features: _voiceOn, modelStore: store);
    await _openVoiceTab(tester);

    // Selected (Tiny) model: English works, Hindi does not.
    final capability = find.byKey(
      const ValueKey('voice_model_capability_label'),
    );
    await _scrollVoiceTo(tester, capability);
    expect(tester.widget<Text>(capability).data, contains('English only'));
    expect(tester.widget<Text>(capability).data, contains('Cannot: Hindi'));

    // Switching to Small Multilingual flips the instruction.
    final chip = find.byKey(const ValueKey('voice_model_chip_small-multi'));
    await _scrollVoiceTo(tester, chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(capability).data,
      contains('Hindi and many other languages'),
    );

    // The top-right info button opens the same can/cannot guidance.
    await tester.tap(find.byKey(const ValueKey('voice_model_info_button')));
    await tester.pumpAndSettle();
    expect(find.text('Which models work?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Close'));
    await tester.pumpAndSettle();
    expect(find.text('Which models work?'), findsNothing);
  });

  testWidgets('info content compares Whisper models with TinyASR', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: VoiceModelInfoContent())),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Tiny English'), findsOneWidget);
    expect(find.textContaining('ggml-small-q5_1.bin'), findsOneWidget);
    expect(
      find.textContaining('Only Small Multilingual understands Hindi'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Telegram TinyASR (.tzf.gz / .gguf packs'),
      findsOneWidget,
    );
    expect(find.textContaining('GPL-3.0'), findsWidgets);
    expect(find.textContaining('.safetensors'), findsWidgets);
  });

  testWidgets('spoken Title and Note markers split into title and body', (
    tester,
  ) async {
    final harness = createTestHarness();
    final recorder = FakeVoiceRecorder();
    final transcriber = FakeVoiceTranscriber()
      ..transcript =
          'Title: Clinic visit. Note: Bring reports and insurance card tomorrow';
    final store = FakeVoiceModelStore(installed: ['tiny-en']);
    final notifications = FakeAppNotifications();
    await pumpTestApp(
      tester,
      harness: harness,
      features: _voiceOn,
      recorder: recorder,
      transcriber: transcriber,
      modelStore: store,
      appNotifications: notifications,
    );

    await _openVoiceTab(tester);
    final gesture = await _holdMic(tester, recorder);
    recorder.emitSeconds(1.5);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    final review = find.byKey(const ValueKey('voice_review_card'));
    await _scrollVoiceTo(tester, review);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('voice_title_field')))
          .controller!
          .text,
      'Clinic visit',
    );
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('voice_transcript_field')),
          )
          .controller!
          .text,
      'Bring reports and insurance card tomorrow.',
    );

    // Transcription completion posts a result notification.
    expect(notifications.calls, hasLength(1));
    expect(notifications.calls.single.title, 'Voice note transcribed');
    expect(notifications.calls.single.body, contains('Bring reports'));

    final save = find.byKey(const ValueKey('voice_save_button'));
    await _scrollVoiceTo(tester, save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    final notes = await harness.repository.watchNotes().first;
    expect(notes.single.note.title, 'Clinic visit');
    expect(
      notes.single.note.body,
      'Bring reports and insurance card tomorrow.',
    );
  });

  testWidgets('saving without a title prompts user to add one', (tester) async {
    final harness = createTestHarness();
    final recorder = FakeVoiceRecorder();
    final transcriber = FakeVoiceTranscriber()
      ..transcript = 'call mum about dinner plans';
    final store = FakeVoiceModelStore(installed: ['tiny-en']);
    await pumpTestApp(
      tester,
      harness: harness,
      features: _voiceOn,
      recorder: recorder,
      transcriber: transcriber,
      modelStore: store,
    );

    await _openVoiceTab(tester);
    final gesture = await _holdMic(tester, recorder);
    recorder.emitSeconds(1);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    final save = find.byKey(const ValueKey('voice_save_button'));
    await _scrollVoiceTo(tester, save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    // Nothing saved yet: a title prompt dialog appears instead.
    expect(find.text('Add a title'), findsOneWidget);
    expect((await harness.repository.watchNotes().first), isEmpty);

    await tester.enterText(
      find.byKey(const ValueKey('voice_title_prompt_field')),
      'Call mum',
    );
    await tester.tap(
      find.byKey(const ValueKey('voice_title_prompt_save_button')),
    );
    await tester.pumpAndSettle();

    final notes = await harness.repository.watchNotes().first;
    expect(notes, hasLength(1));
    expect(notes.single.note.title, 'Call mum');
    expect(notes.single.note.body, contains('Call mum about dinner plans'));
  });

  testWidgets('voice pages render a gated message when FEATURE_VOICE is off', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          const AppConfig(
            environment: AppEnvironment.dev,
            features: FeatureFlags.disabled,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: VoicePage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Voice input is off in this build.'), findsOneWidget);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: VoiceModelsPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Voice input is off in this build'),
      findsOneWidget,
    );
  });
}
