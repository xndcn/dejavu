import 'dart:io';
import 'dart:typed_data';

import 'package:dejavu/core/ocr/models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/image_fixtures.dart';

void main() {
  const model = OcrModel.tiny;
  final first = model.assets.first;
  late ImageHttpFixture http;
  late OcrModelStore store;
  late File stage;

  setUp(() async {
    final root = await Directory.systemTemp.createTemp('dejavu-models-');
    addTearDown(() => root.delete(recursive: true));
    http = ImageHttpFixture();
    store = OcrModelStore(root, client: Dio()..httpClientAdapter = http);
    addTearDown(store.close);
    stage = first.file(Directory('${store.directory(model).path}.download'));
  });

  test(
    'a truncated body retries the mirror once and leaves no bad file',
    () async {
      http.reply(first.url(model), Uint8List(10));
      http.reply(first.mirror(model), Uint8List(first.bytes));
      await expectLater(
        store.install(model, CancelToken(), (_) {}),
        throwsFormatException,
      );
      expect(http.requests.map((r) => r.uri.toString()), [
        first.url(model),
        first.mirror(model),
      ]);
      expect(await stage.exists(), isFalse);
      expect(await store.directory(model).exists(), isFalse);
    },
  );

  test(
    'cancelling an active transfer deletes partial bytes without retrying',
    () async {
      final transfer = http.reply(
        first.url(model),
        Uint8List(100),
        pauseAfter: 12,
      );
      addTearDown(transfer.release);
      final token = CancelToken();
      await store.install(model, token, (_) => token.cancel());
      expect(token.isCancelled, isTrue);
      expect(http.requests, hasLength(1));
      expect(await stage.exists(), isFalse);
      expect(await store.directory(model).exists(), isFalse);
    },
  );
}
