import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_notes/features/assistant/data/local_model_store.dart';
import 'package:local_ai_notes/features/assistant/domain/local_model_catalog.dart';

void main() {
  late HttpServer server;
  late Directory tempDir;
  late List<int> payload;

  LocalModelSpec specFor({String? sha256, int? sizeBytes}) {
    return LocalModelSpec(
      id: 'test-model',
      displayName: 'Test model',
      fileName: 'test-model.gguf',
      url: 'http://127.0.0.1:${server.port}/test-model.gguf',
      sha256: sha256 ?? crypto.sha256.convert(payload).toString(),
      sizeBytes: sizeBytes ?? payload.length,
      sourceName: 'test/test-model',
      sourceRevision: 'test-rev',
      licenseLabel: 'Apache-2.0',
      description: 'Test model',
      minRamBytes: 0,
    );
  }

  HttpLocalModelStore store() =>
      HttpLocalModelStore(directoryOverride: tempDir);

  setUpAll(() async {
    payload = List<int>.generate(20000, (index) => index % 251);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.statusCode = HttpStatus.ok;
      request.response.contentLength = payload.length;
      // Write in two chunks so progress events are observable.
      request.response.add(payload.sublist(0, payload.length ~/ 2));
      await request.response.flush();
      request.response.add(payload.sublist(payload.length ~/ 2));
      await request.response.close();
    });
  });

  tearDownAll(() async {
    await server.close(force: true);
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('local_model_store_test');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('real download verifies SHA-256 and installs the file', () async {
    final spec = specFor();
    final progress = await store().download(spec: spec).toList();
    expect(progress, isNotEmpty);
    expect(progress.last.receivedBytes, payload.length);

    expect(await store().isInstalled(spec), isTrue);
    final path = await store().verifiedPathOrNull(spec);
    expect(path, endsWith('test-model.gguf'));
    expect(await File(path!).length(), payload.length);
    expect(await tempDir.list().map((e) => _name(e)).toList(), [
      'test-model.gguf',
    ]);
  });

  test('checksum mismatch throws and leaves no partial file', () async {
    final spec = specFor(sha256: '0' * 64);

    await expectLater(
      store().download(spec: spec).toList(),
      throwsFormatException,
    );
    expect(await store().isInstalled(spec), isFalse);
    final names = await tempDir.list().map((e) => _name(e)).toList();
    expect(names, isEmpty, reason: 'no model or .part file remains');
  });

  test('wrong-size download is rejected like a checksum failure', () async {
    final spec = specFor(sizeBytes: payload.length + 1);

    await expectLater(
      store().download(spec: spec).toList(),
      throwsFormatException,
    );
    expect(await store().isInstalled(spec), isFalse);
  });

  test('delete removes both the model and any partial download', () async {
    final spec = specFor();
    await File('${tempDir.path}/test-model.gguf').writeAsBytes(payload);
    await File('${tempDir.path}/test-model.gguf.part').writeAsBytes([1, 2]);

    await store().delete(spec);

    final names = await tempDir.list().map((e) => _name(e)).toList();
    expect(names, isEmpty);
  });

  test('verifiedPathOrNull throws on a corrupt same-size file', () async {
    final spec = specFor();
    await store().download(spec: spec).toList();
    // Corrupt one byte in place, keeping the exact size.
    final file = File('${tempDir.path}/test-model.gguf');
    final bytes = await file.readAsBytes();
    bytes[0] = (bytes[0] + 1) % 256;
    await file.writeAsBytes(bytes);

    await expectLater(store().verifiedPathOrNull(spec), throwsFormatException);
  });

  test('custom URL download accepts a GGUF-magic file', () async {
    // Serve a >1 MB payload that starts with the GGUF magic header.
    final ggufPayload = <int>[
      0x47,
      0x47,
      0x55,
      0x46,
      ...List<int>.filled(1024 * 1024 + 100, 5),
    ];
    final customServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => customServer.close(force: true));
    customServer.listen((request) async {
      request.response.contentLength = ggufPayload.length;
      request.response.add(ggufPayload);
      await request.response.close();
    });

    final url = Uri.parse(
      'http://127.0.0.1:${customServer.port}/custom-model.gguf',
    );
    const spec = LocalModelCatalog.customModel;
    await store().download(spec: spec, url: url).toList();

    expect(await store().isInstalled(spec), isTrue);
    expect(await File('${tempDir.path}/custom-model.gguf').exists(), isTrue);
  });

  test('importModel copies and verifies a GGUF, rejects other files', () async {
    const spec = LocalModelCatalog.customModel;
    final small = File('${tempDir.path}/source.bin')
      ..writeAsBytesSync(List<int>.filled(1024 * 1024 + 16, 1));
    await expectLater(
      store().importModel(spec, small.path),
      throwsA(isA<InvalidModelFileException>()),
    );

    final good = File('${tempDir.path}/good.gguf')
      ..writeAsBytesSync(<int>[
        0x47,
        0x47,
        0x55,
        0x46,
        ...List<int>.filled(1024 * 1024, 7),
      ]);
    await store().importModel(spec, good.path);

    // The original picked file outside the picker cache is untouched.
    expect(await good.exists(), isTrue);
    expect(await store().isInstalled(spec), isTrue);
    final path = await store().verifiedPathOrNull(spec);
    expect(path, endsWith('custom-model.gguf'));
  });

  test('installedModels lists verified catalog and custom files', () async {
    final spec = specFor();
    await store().download(spec: spec).toList();
    final good = File('${tempDir.path}/good.gguf')
      ..writeAsBytesSync(<int>[
        0x47,
        0x47,
        0x55,
        0x46,
        ...List<int>.filled(1024 * 1024, 3),
      ]);
    await store().importModel(LocalModelCatalog.customModel, good.path);

    final found = await store().installedModels();
    expect(
      found.map((e) => e.$1.id),
      contains(LocalModelCatalog.customModel.id),
    );
    expect(found.length, 1, reason: 'test spec is not a catalog model');
  });
}

String _name(FileSystemEntity entity) =>
    entity.path.split(Platform.pathSeparator).last;
