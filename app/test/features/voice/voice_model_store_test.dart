import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/features/voice/data/voice_model_store.dart';
import 'package:local_ai_notes/features/voice/domain/voice_model.dart';
import 'package:whisper_cpp_flutter_plus/whisper_cpp_flutter_plus.dart';

String _sha256(List<int> bytes) => crypto.sha256.convert(bytes).toString();

VoiceModelSpec _spec({
  required String url,
  required String sha256,
  required int sizeBytes,
}) {
  return VoiceModelSpec(
    id: 'test-model',
    displayName: 'Test model',
    fileName: 'ggml-test.bin',
    url: url,
    sha256: sha256,
    sizeBytes: sizeBytes,
    languageTag: 'en',
    languageLabel: 'English only',
    badge: 'Test',
    description: 'Model used by storage tests.',
  );
}

void main() {
  group('VoiceModelCatalog', () {
    test('pins every model to HTTPS, the upstream revision, and a digest', () {
      final ids = <String>{};
      for (final model in VoiceModelCatalog.models) {
        expect(ids.add(model.id), isTrue, reason: 'duplicate ${model.id}');
        expect(model.url, startsWith('https://huggingface.co/'));
        expect(model.url, contains(VoiceModelSpec.sourceRevision));
        expect(model.url, endsWith('/${model.fileName}'));
        expect(model.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(model.sizeBytes, greaterThan(0));
        expect(model.sizeLabel, isNotEmpty);
        expect(model.shortChecksum, isNotEmpty);
      }
      expect(VoiceModelCatalog.byId('missing'), isNull);
      expect(
        VoiceModelCatalog.byId('tiny-en'),
        same(VoiceModelCatalog.tinyEnglish),
      );
      expect(VoiceModelCatalog.smallMultilingual.isMultilingual, isTrue);
      expect(VoiceModelCatalog.tinyEnglish.isMultilingual, isFalse);
    });
  });

  group('WhisperModelStore', () {
    late Directory tempDir;
    late HttpServer server;
    late List<int> payload;

    String urlFor(String path) =>
        'http://${server.address.address}:${server.port}$path';

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('voice_store_test');
      payload = List<int>.generate(96 * 1024, (i) => (i * 31 + 7) % 256);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final response = request.response;
        response.headers.contentType = ContentType.binary;
        var start = 0;
        final range = request.headers.value(HttpHeaders.rangeHeader);
        if (range != null && range.startsWith('bytes=')) {
          start =
              int.tryParse(range.substring('bytes='.length).split('-').first) ??
              0;
          response.statusCode = HttpStatus.partialContent;
          response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-${payload.length - 1}/${payload.length}',
          );
        }
        final slice = payload.sublist(start);
        response.contentLength = slice.length;
        response.add(slice);
        await response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    WhisperModelStore newStore() {
      final store = WhisperModelStore(
        manager: WhisperModelManager(storageDirectory: tempDir),
        allowInsecureHttp: true,
      );
      addTearDown(store.dispose);
      return store;
    }

    test(
      'downloads with progress, verifies SHA-256, and reports installed',
      () async {
        final store = newStore();
        final spec = _spec(
          url: urlFor('/ggml-test.bin'),
          sha256: _sha256(payload),
          sizeBytes: payload.length,
        );

        expect(await store.installedModelIds([spec]), isEmpty);

        final progress = await store.download(spec).toList();

        expect(progress, isNotEmpty);
        expect(progress.last.receivedBytes, payload.length);
        expect(progress.last.totalBytes, payload.length);
        expect(progress.last.fraction, 1.0);
        expect(await store.installedModelIds([spec]), {spec.id});

        final path = await store.verifiedModelPath(spec);
        expect(path, isNotNull);
        expect(path, startsWith(tempDir.path));
        expect(await File(path!).readAsBytes(), payload);
      },
    );

    test(
      'rejects a checksum mismatch and leaves no installed or partial file',
      () async {
        final store = newStore();
        final spec = _spec(
          url: urlFor('/ggml-test.bin'),
          sha256: List.filled(64, '0').join(),
          sizeBytes: payload.length,
        );

        await expectLater(
          store.download(spec).toList(),
          throwsA(isA<FormatException>()),
        );

        expect(await store.installedModelIds([spec]), isEmpty);
        expect(await store.verifiedModelPath(spec), isNull);
        expect(File('${tempDir.path}/${spec.fileName}').existsSync(), isFalse);
        expect(
          File('${tempDir.path}/${spec.fileName}.part').existsSync(),
          isFalse,
        );
      },
    );

    test(
      'resumes a partial download and delete removes model and partial files',
      () async {
        final store = newStore();
        final spec = _spec(
          url: urlFor('/ggml-test.bin'),
          sha256: _sha256(payload),
          sizeBytes: payload.length,
        );
        final part = File('${tempDir.path}/${spec.fileName}.part');
        await part.writeAsBytes(payload.sublist(0, 1000));

        final progress = await store.download(spec).toList();

        expect(progress.last.receivedBytes, payload.length);
        expect(await store.installedModelIds([spec]), {spec.id});

        await store.delete(spec);
        expect(await store.installedModelIds([spec]), isEmpty);
        expect(File('${tempDir.path}/${spec.fileName}').existsSync(), isFalse);

        // A stale partial download is removed as well, and a missing model
        // makes delete a harmless no-op.
        await part.writeAsBytes(payload.sublist(0, 100));
        await store.delete(spec);
        expect(part.existsSync(), isFalse);
        await store.delete(spec);
      },
    );

    test('imports a picked local file after size and SHA-256 checks', () async {
      final store = newStore();
      final spec = _spec(
        url: urlFor('/ggml-test.bin'),
        sha256: _sha256(payload),
        sizeBytes: payload.length,
      );
      final picked = File('${tempDir.path}/picked-ggml-test.bin');
      await picked.writeAsBytes(payload);

      await store.importModel(spec, picked.path);

      expect(await store.installedModelIds([spec]), {spec.id});
      final path = await store.verifiedModelPath(spec);
      expect(path, isNotNull);
      expect(await File(path!).readAsBytes(), payload);
      expect(File('$path.import').existsSync(), isFalse);
    });

    test('rejects a wrong picked file on import and keeps nothing', () async {
      final store = newStore();
      final spec = _spec(
        url: urlFor('/ggml-test.bin'),
        sha256: _sha256(payload),
        sizeBytes: payload.length,
      );
      final picked = File('${tempDir.path}/hi-mr-ur.tzf.gz');
      await picked.writeAsBytes(payload.sublist(0, 1000));

      await expectLater(
        store.importModel(spec, picked.path),
        throwsA(isA<FormatException>()),
      );
      expect(await store.installedModelIds([spec]), isEmpty);
      expect(File('${tempDir.path}/${spec.fileName}').existsSync(), isFalse);
      expect(
        File('${tempDir.path}/${spec.fileName}.import').existsSync(),
        isFalse,
      );
    });

    test('treats wrong-sized files as absent and rejects corrupted equal-sized files', () async {
      final store = newStore();
      final spec = _spec(
        url: urlFor('/ggml-test.bin'),
        sha256: _sha256(payload),
        sizeBytes: payload.length,
      );
      final file = File('${tempDir.path}/${spec.fileName}');

      await file.writeAsBytes(payload.sublist(0, payload.length - 10));
      expect(await store.installedModelIds([spec]), isEmpty);

      final corrupted = Uint8List.fromList(payload)..[0] ^= 0xFF;
      await file.writeAsBytes(corrupted);
      expect(await store.installedModelIds([spec]), {spec.id});
      await expectLater(
        store.verifiedModelPath(spec),
        throwsA(isA<FormatException>()),
      );
      // The mismatching file is left for the caller to remove.
      expect(file.existsSync(), isTrue);
    });
  });
}
