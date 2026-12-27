import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/image_save_service.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/features/reader/post_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/painting.dart';
import 'package:forum_store/forum_store.dart' show MediaCacheStore;

Future<Uint8List> photoBytes(int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawColor(const ui.Color(0xfff0dabc), ui.BlendMode.src);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width / 2, height / 2),
    ui.Paint()..color = const ui.Color(0xff345678),
  );
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      return (await image.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

class ImageHttpFixture implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final responses = <String, ImageResponseFixture>{};

  ImageResponseFixture reply(
    String url,
    Uint8List bytes, {
    int? pauseAfter,
    bool withLength = true,
  }) => responses[url] = ImageResponseFixture(bytes, pauseAfter, withLength);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final response = responses[options.uri.toString()];
    if (response == null) return ResponseBody.fromString('', 404);
    final stream = StreamController<Uint8List>();
    final pauseAfter = response.pauseAfter;
    if (pauseAfter == null || response.remainder.isCompleted) {
      stream.add(response.bytes);
      unawaited(stream.close());
    } else {
      stream.add(Uint8List.sublistView(response.bytes, 0, pauseAfter));
      unawaited(
        response.remainder.future.then((_) {
          if (stream.isClosed) return;
          stream.add(Uint8List.sublistView(response.bytes, pauseAfter));
          unawaited(stream.close());
        }),
      );
      unawaited(cancelFuture?.then((_) => stream.close()));
    }
    return ResponseBody(
      stream.stream,
      200,
      headers: {
        if (response.withLength)
          HttpHeaders.contentLengthHeader: ['${response.bytes.length}'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class ImageResponseFixture {
  ImageResponseFixture(this.bytes, this.pauseAfter, this.withLength);

  final Uint8List bytes;
  final int? pauseAfter;
  final bool withLength;
  final remainder = Completer<void>();

  void release() {
    if (!remainder.isCompleted) remainder.complete();
  }
}

class ImageStoreFixture {
  ImageStoreFixture._(this.directory, this.http, this.dio, this.store);

  final Directory directory;
  final ImageHttpFixture http;
  final Dio dio;
  final ForumImageStore store;

  static Future<ImageStoreFixture> create({
    MediaCacheStore? indexStore,
    int? maxBytes,
    int concurrency = 2,
  }) async {
    final dir = await Directory.systemTemp.createTemp('dejavu-image-test-');
    final http = ImageHttpFixture();
    final dio = Dio()..httpClientAdapter = http;
    final store = ForumImageStore(
      dir,
      dio: dio,
      indexStore: indexStore,
      maxBytes: maxBytes ?? ForumImageStore.defaultMaxBytes,
      fullConcurrency: concurrency,
      forumBase: Uri.parse('https://forum.test/forum/'),
      cookieHeader: (_) async => 'session=fixture',
    );
    return ImageStoreFixture._(dir, http, dio, store);
  }

  Future<void> dispose() async {
    await store.clearAll();
    close();
  }

  // Widget tests can leave background I/O scheduled on their fake clock.
  void close() {
    store.dispose();
    dio.close(force: true);
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  }
}

Future<ImageTransfer> waitImageState(
  ForumImageStore store,
  String url,
  bool Function(ImageTransfer) ready,
) async {
  final watch = store.watch(url);
  if (ready(watch.value)) return watch.value;
  final result = Completer<ImageTransfer>();
  void update() {
    if (!result.isCompleted && ready(watch.value)) result.complete(watch.value);
  }

  watch.addListener(update);
  try {
    return await result.future.timeout(const Duration(seconds: 4));
  } finally {
    watch.removeListener(update);
  }
}

Future<void> settleImageFrames(WidgetTester tester) async {
  // File reads and engine decode both complete outside the fake clock.
  for (var i = 0; i < 4; i++) {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();
}

Future<void> warmPhoto(ImageProvider<Object> provider) async {
  final result = Completer<void>();
  final stream = provider.resolve(ImageConfiguration.empty);
  final listener = ImageStreamListener(
    (info, _) {
      info.dispose();
      if (!result.isCompleted) result.complete();
    },
    onError: (error, stack) {
      if (!result.isCompleted) result.completeError(error, stack);
    },
  );
  stream.addListener(listener);
  try {
    await result.future.timeout(const Duration(seconds: 4));
  } finally {
    stream.removeListener(listener);
  }
}

ReaderImageEnvironment testImageEnvironment(
  ImageStoreFixture fixture,
  NetworkPolicyMonitor network,
) => (
  store: fixture.store,
  saver: ImageSaveService(fixture.store),
  network: network,
  mode: AutoFullImageMode.off,
  referer: null,
);

Future<ImageStoreFixture> createImageFixture(WidgetTester tester) async {
  final fixture = (await tester.runAsync(() async {
    final fixture = await ImageStoreFixture.create();
    // As in the app, where the index lands long before a reader mounts.
    // Requests deferred on the fake clock would never reach the real I/O
    // that `runAsync` drives; `forum_image_store_test` covers that window.
    await fixture.store.ready;
    return fixture;
  }))!;
  addTearDown(fixture.close);
  return fixture;
}
