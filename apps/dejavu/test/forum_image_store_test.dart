import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_core/ai_core.dart';
import 'package:dio/dio.dart';
import 'package:forum_core/forum_core.dart' show ImageBlock;
import 'package:dejavu/core/ai_image_loader_bridge.dart';
import 'package:image/image.dart' as im;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/debug/image_trace.dart';
import 'package:dejavu/core/image_save_service.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:forum_store/forum_store.dart';

import 'dart:async';

import 'support/image_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MediaCacheStore media;
  setUp(() {
    final db = DejavuDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    media = MediaCacheStore(db, '4d4y');
  });
  group('vision original', () {
    const url = 'https://192.0.2.1/original.jpg?aid=private';
    const target = AiImageTarget(
      threadId: '202',
      postId: '777',
      floor: 101,
      imageIndex: 1,
      image: ImageBlock(url: url),
      ref: 'T2#101·1',
    );
    late ImageStoreFixture fixture;
    late AiImageLoaderBridge loader;
    setUp(() async {
      fixture = await ImageStoreFixture.create(indexStore: media);
      addTearDown(fixture.dispose);
      loader = AiImageLoaderBridge(
        fixture.store,
        (_) => Uri.parse('https://forum.test/forum/'),
      );
    });
    Future<LlmImageAttachment> read() => loader.load(
      target,
      detail: LlmImageDetail.high,
      cancelToken: LlmCancelToken(),
    );

    test('two waiters share one retry after receive timeout', () async {
      var calls = 0;
      fixture.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (++calls == 1) {
              handler.reject(
                DioException.receiveTimeout(
                  timeout: const Duration(seconds: 20),
                  requestOptions: options,
                ),
              );
            } else {
              handler.next(options);
            }
          },
        ),
      );
      fixture.http.reply(url, await photoBytes(64, 90));
      final results = await Future.wait([read(), read()]);
      expect(results.map((a) => a.width), [64, 64]);
      expect(calls, 2);
      await read();
      expect(calls, 2);
    });

    test(
      'timeouts stop after one retry without publishing a cache entry',
      () async {
        var calls = 0;
        fixture.dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              calls++;
              handler.reject(
                DioException.receiveTimeout(
                  timeout: const Duration(seconds: 20),
                  requestOptions: options,
                ),
              );
            },
          ),
        );
        await expectLater(
          read(),
          throwsA(
            isA<LlmOtherException>().having(
              (e) => e.message,
              'message',
              '原图下载超时',
            ),
          ),
        );
        expect(calls, 2);
        expect(fixture.store.cached(url), isNull);
      },
    );
    test('cancelling the only waiter prevents retry', () async {
      final token = LlmCancelToken();
      var calls = 0;
      fixture.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            calls++;
            token.cancel();
            handler.reject(
              DioException.receiveTimeout(
                timeout: const Duration(seconds: 20),
                requestOptions: options,
              ),
            );
          },
        ),
      );
      await expectLater(
        loader.load(target, detail: LlmImageDetail.high, cancelToken: token),
        throwsA(isA<LlmCancelledException>()),
      );
      await waitImageState(fixture.store, url, (s) => !s.pending);
      expect(calls, 1);
    });
    test(
      '404 identifies the failure without a retry or disclosing the URL',
      () async {
        await expectLater(
          read(),
          throwsA(
            isA<LlmOtherException>().having(
              (e) => e.message,
              'message',
              allOf(contains('404'), isNot(contains('private'))),
            ),
          ),
        );
        expect(fixture.http.requests, hasLength(1));
      },
    );
  });

  test(
    'vision preprocessing strips EXIF and bounds decoded RGB dimensions',
    () async {
      final dir = await Directory.systemTemp.createTemp('dj-rgb');
      addTearDown(() => dir.delete(recursive: true));
      final src = im.Image(width: 1600, height: 1600);
      src.exif.imageIfd['Make'] = 'PrivateCamera';
      final file = await File(
        '${dir.path}/in.jpg',
      ).writeAsBytes(im.encodeJpg(src));
      expect(im.decodeJpg(await file.readAsBytes())!.exif.isEmpty, isFalse);
      for (final (detail, max) in [
        (LlmImageDetail.low, 768),
        (LlmImageDetail.auto, 1024),
        (LlmImageDetail.high, 1448),
      ]) {
        final prepared = await prepareImageAttachment(file.path, false, detail);
        final output = im.decodeJpg(base64Decode(prepared.base64Data))!;
        expect(output.width, max);
        expect(output.height, max);
        expect(prepared.width, output.width);
        expect(output.exif.isEmpty, isTrue);
        expect(output.numChannels, 3);
      }
    },
  );

  test('image requests carry RFC 9218 priority by task urgency', () async {
    final fixture = await ImageStoreFixture.create(indexStore: media);
    addTearDown(fixture.dispose);
    final bytes = await photoBytes(8, 8);
    const urgentUrl = 'https://cdn.test/urgent.png';
    const visibleUrl = 'https://cdn.test/visible.png';
    const backgroundUrl = 'https://cdn.test/background.png';
    const previewUrl = 'https://cdn.test/preview.png';
    for (final url in [urgentUrl, visibleUrl, backgroundUrl, previewUrl]) {
      fixture.http.reply(url, bytes);
    }
    await fixture.store.ensureFullImage(const ForumImageSource(urgentUrl));
    await fixture.store.ensureFullImage(
      const ForumImageSource(visibleUrl),
      priority: ImagePriority.visible,
    );
    await fixture.store.ensureFullImage(
      const ForumImageSource(backgroundUrl),
      priority: ImagePriority.background,
    );
    await fixture.store.ensureThumbnail(
      const ForumImageSource('https://cdn.test/full.png', thumbUrl: previewUrl),
    );
    String priority(String uri) => fixture.http.requests
        .singleWhere((request) => request.uri.toString() == uri)
        .headers['priority']!
        .toString();
    expect(priority(urgentUrl), 'u=0, i');
    expect(priority(visibleUrl), 'u=2, i');
    expect(priority(backgroundUrl), 'u=6, i');
    expect(priority(previewUrl), 'u=0, i');
  });

  test(
    'signed attachment WebP uses forum credentials and preserves the original bytes',
    () async {
      final fixture = await ImageStoreFixture.create(indexStore: media);
      addTearDown(fixture.dispose);
      const url = 'https://forum.test/forum/attachment.php?aid=signed';
      final referer = Uri.parse(
        'https://forum.test/forum/viewthread.php?tid=42',
      );
      final bytes = base64Decode(
        'UklGRjIAAABXRUJQVlA4ICYAAACQAQCdASoCAAIAAUAmJYgCdLoAA5gA/vKIfrvFpRr8koUP/tgAAA==',
      );
      fixture.http.reply(url, bytes);
      final image = (await fixture.store.ensureFullImage(
        ForumImageSource(url, referer: referer),
      ))!;
      expect(image.info.mimeExt, 'webp');
      expect(image.info.dimensions.width, 2);
      expect(await image.file.readAsBytes(), bytes);
      final headers = fixture.http.requests.single.headers;
      expect(headers[HttpHeaders.cookieHeader], 'session=fixture');
      expect(headers[HttpHeaders.userAgentHeader], kDiscuzDesktopUserAgent);
      expect(headers[HttpHeaders.refererHeader], referer.toString());
    },
  );

  test(
    'AVIF attachment decodes through the store and exports unchanged bytes',
    () async {
      final fixture = await ImageStoreFixture.create(indexStore: media);
      addTearDown(fixture.dispose);
      const source = ForumImageSource(
        'https://forum.test/forum/attachment.php?aid=avif-signed',
      );
      final bytes = base64Decode(
        'AAAAIGZ0eXBhdmlmAAAAAGF2aWZtaWYxbWlhZk1BMUIAAADrbWV0YQAAAAAAAAAhaGRscgAAAAAAAAAAcGljdAAAAAAAAAAAAAAAAAAAAAAOcGl0bQAAAAAAAQAAAB5pbG9jAAAAAEQAAAEAAQAAAAEAAAETAAAAJwAAAChpaW5mAAAAAAABAAAAGmluZmUCAAAAAAEAAGF2MDFDb2xvcgAAAABqaXBycAAAAEtpcGNvAAAAFGlzcGUAAAAAAAAAAgAAAAIAAAAQcGl4aQAAAAADCAgIAAAADGF2MUOBAAwAAAAAE2NvbHJuY2x4AAEADQAGgAAAABdpcG1hAAAAAAAAAAEAAQQBAoMEAAAAL21kYXQSAAoIGAA2iAhoNCAyGRTHh4ZlAgggnkAAAJBLsrmrxkXHgK2HG/A=',
      );
      fixture.http.reply(source.fullUrl, bytes);
      final image = (await fixture.store.ensureFullImage(source))!;
      expect(image.info.mimeExt, 'avif');
      final prepared = await prepareImageAttachment(
        image.file.path,
        true,
        LlmImageDetail.high,
      );
      expect(im.decodeJpg(base64Decode(prepared.base64Data))!.width, 2);
      expect(image.info.dimensions, (width: 2, height: 2));
      for (final provider in [
        fixture.store.provider(image),
        fixture.store.provider(image, width: 1),
      ]) {
        final info = Completer<ImageInfo>();
        final stream = provider.resolve(ImageConfiguration.empty);
        final listener = ImageStreamListener(
          (image, _) => info.complete(image),
          onError: (error, stack) => info.completeError(error, stack),
        );
        stream.addListener(listener);
        try {
          final decoded = await info.future;
          expect(
            decoded.image.width,
            provider == fixture.store.provider(image) ? 2 : 1,
          );
          decoded.dispose();
        } finally {
          stream.removeListener(listener);
        }
      }
      final destination = File('${fixture.directory.path}/export.avif');
      final saver = ImageSaveService(
        fixture.store,
        target: ImageSaveTarget.linux,
        chooseLocation: (name, extension) async {
          expect(name, 'dejavu_17_42.avif');
          expect(extension, 'avif');
          return destination.path;
        },
      );
      expect(
        await saver.save(source, postId: '17', attachmentId: '42'),
        isA<ImageSaved>(),
      );
      expect(await destination.readAsBytes(), bytes);
      await destination.delete();
    },
  );

  const original = 'https://forum.test/forum/full.jpg';
  const preview = 'https://forum.test/forum/preview.jpg';
  const source = ForumImageSource(original, thumbUrl: preview);

  group('reader previews', () {
    late ImageStoreFixture fixture;
    late ForumImageStore store;
    late Uint8List bytes;
    setUp(() async {
      fixture = await ImageStoreFixture.create(indexStore: media);
      addTearDown(fixture.dispose);
      store = fixture.store;
      await store.ready;
      bytes = await photoBytes(407, 600);
    });

    test(
      'one shared retry replaces a truncated response from byte zero',
      () async {
        var calls = 0;
        fixture.dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              if (++calls == 1) {
                handler.resolve(
                  Response<ResponseBody>(
                    requestOptions: options,
                    statusCode: 200,
                    headers: Headers.fromMap({
                      'content-length': ['${bytes.length}'],
                    }),
                    data: ResponseBody.fromBytes(bytes.sublist(0, 100), 200),
                  ),
                );
              } else {
                handler.next(options);
              }
            },
          ),
        );
        fixture.http.reply(preview, bytes);
        final first = store.ensureThumbnail(source);
        expect(store.ensureThumbnail(source), same(first));
        final saved = await first;
        expect(calls, 2);
        expect(await saved!.file.readAsBytes(), bytes);
        expect(
          fixture.directory.listSync().where((f) => f.path.endsWith('.part')),
          isEmpty,
        );
      },
    );

    test(
      'a preview stops after two timeouts and never retries a 404',
      () async {
        var calls = 0;
        fixture.dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              if (++calls <= 2) {
                handler.reject(
                  DioException.receiveTimeout(
                    timeout: const Duration(seconds: 6),
                    requestOptions: options,
                  ),
                );
              } else {
                handler.next(options);
              }
            },
          ),
        );
        expect(await store.ensureThumbnail(source), isNull);
        expect(calls, 2);
        expect(store.watch(preview).value.phase, ImageTransferPhase.failed);
        expect(await store.ensureThumbnail(source), isNull);
        expect(calls, 3);
        expect(fixture.directory.listSync(), isEmpty);
      },
    );

    test(
      'many small chunks do not invalidate the reader on every packet',
      () async {
        fixture.dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              handler.resolve(
                Response<ResponseBody>(
                  requestOptions: options,
                  statusCode: 200,
                  data: ResponseBody(
                    Stream.fromIterable([
                      for (var i = 0; i < bytes.length; i += 32)
                        Uint8List.sublistView(
                          bytes,
                          i,
                          (i + 32).clamp(0, bytes.length),
                        ),
                    ]),
                    200,
                  ),
                ),
              );
            },
          ),
        );
        final state = store.watch(preview);
        var updates = 0;
        state.addListener(() => updates++);
        final saved = await store.ensureThumbnail(source);
        expect(await saved!.file.readAsBytes(), bytes);
        expect(state.value.receivedBytes, bytes.length);
        expect(updates, lessThan(bytes.length ~/ 64));
      },
    );

    test(
      'scrolling an eight-image plate drops only unowned queued previews',
      () async {
        final sources = [
          for (var i = 0; i < 8; i++)
            ForumImageSource('$original/$i', thumbUrl: '$preview/$i'),
        ];
        final reader = Object(), secondReader = Object();
        final gates = [
          for (final source in sources)
            fixture.http.reply(source.thumbUrl!, bytes, pauseAfter: 32),
        ];
        for (final source in sources) {
          store.setThumbnailVisible(source, reader, true);
        }
        await Future.wait([
          for (final source in sources.take(4))
            waitImageState(store, source.thumbUrl!, (s) => s.receivedBytes > 0),
        ]);
        expect(fixture.http.requests, hasLength(4));
        store.setThumbnailVisible(sources[5], secondReader, true);
        final gallery = store.ensureThumbnail(
          sources[6],
          priority: ImagePriority.urgent,
        );
        for (final source in sources.take(7)) {
          store.setThumbnailVisible(source, reader, false);
        }
        expect(
          store.watch(sources[4].thumbUrl!).value.phase,
          ImageTransferPhase.idle,
        );
        gates.first.release();
        await waitImageState(
          store,
          sources[6].thumbUrl!,
          (s) => s.receivedBytes > 0,
        );
        expect(fixture.http.requests.last.uri.toString(), sources[6].thumbUrl);
        for (final gate in gates) {
          gate.release();
        }
        expect(await gallery, isNotNull);
        await Future.wait([
          for (final source in sources.where((s) => s != sources[4]))
            waitImageState(store, source.thumbUrl!, (s) => s.image != null),
        ]);
        expect(fixture.http.requests, hasLength(7));
        store.setThumbnailVisible(sources[4], reader, true);
        await waitImageState(
          store,
          sources[4].thumbUrl!,
          (s) => s.image != null,
        );
        expect(fixture.http.requests, hasLength(8));
      },
    );

    test('a stalled preview cannot starve an automatic original', () async {
      final hold = fixture.http.reply(preview, bytes, pauseAfter: 32);
      fixture.http.reply(original, bytes);
      final owner = Object();
      store.setThumbnailVisible(source, owner, true);
      store.setVisible(source, owner, true);
      await waitImageState(store, original, (s) => s.image != null);
      hold.release();
      expect(fixture.http.requests, hasLength(2));
      expect(store.cached(preview), isNull);
    });

    test(
      'a visible preview gets a head start but a tap bypasses the wait',
      () async {
        final pending = fixture.http.reply(preview, bytes, pauseAfter: 32);
        fixture.http.reply(original, bytes);
        final owner = Object();
        final thumb = store.ensureThumbnail(source);
        store.setVisible(source, owner, true);
        await waitImageState(store, preview, (s) => s.receivedBytes == 32);
        expect(store.watch(original).value.phase, ImageTransferPhase.queued);
        expect(fixture.http.requests, hasLength(1));
        expect(await store.ensureFullImage(source), isNotNull);
        pending.release();
        await thumb;
        expect(fixture.http.requests, hasLength(2));
      },
    );
  });

  test(
    'a missing SQLite-indexed thumbnail retains layout only, then an original supersedes it',
    () async {
      final f = await ImageStoreFixture.create(indexStore: media);
      addTearDown(f.dispose);
      f.http.reply(preview, await photoBytes(64, 90));
      final thumb = (await f.store.ensureThumbnail(source))!;
      await f.store.enforceCap();
      final first = await media.images();
      expect(first.singleWhere((r) => r.thumbnail).fileBytes, thumb.bytes);
      expect(first.singleWhere((r) => !r.thumbnail).fileBytes, isNull);
      await thumb.file.delete();
      final restored = ForumImageStore(
        f.directory,
        dio: f.dio,
        indexStore: media,
      );
      addTearDown(restored.dispose);
      await restored.initialize();
      expect(restored.bestCached(source), isNull);
      expect(restored.imageInfo(source)?.dimensions, (width: 64, height: 90));
      expect((await media.images()).every((r) => r.fileBytes == null), isTrue);
      f.http.reply(original, await photoBytes(128, 180));
      await restored.ensureFullImage(source);
      final full = (await media.images()).singleWhere(
        (r) => r.fileBytes != null,
      );
      expect(full.imageKey, ForumImageStore.fileKey(original));
      expect(full.width, 128);
      expect(full.thumbnail, isFalse);
      expect(f.http.requests, hasLength(2));
    },
  );

  test(
    'atomic promotion is shared, evicts the decoded thumbnail and reopens offline',
    () async {
      final fixture = await ImageStoreFixture.create(indexStore: media);
      addTearDown(fixture.dispose);
      final store = fixture.store;
      final fullBytes = await photoBytes(320, 900);
      fixture.http.reply(preview, await photoBytes(64, 180));
      final response = fixture.http.reply(
        original,
        fullBytes,
        pauseAfter: fullBytes.length ~/ 2,
      );

      final thumb = (await store.ensureThumbnail(source))!;
      final originalKey = ForumImageStore.fileKey(original);
      expect(store.byKey(originalKey), isNull);
      expect(store.previewByKey(originalKey), same(thumb));
      expect(fixture.http.requests, hasLength(1));
      final provider = store.provider(thumb, width: 160);
      final key = await provider.obtainKey(ImageConfiguration.empty);
      final imageInfo = Completer<ImageInfo>();
      final stream = provider.resolve(ImageConfiguration.empty);
      final listener = ImageStreamListener(
        (info, _) => imageInfo.complete(info),
      );
      stream.addListener(listener);
      (await imageInfo.future).dispose();
      expect(PaintingBinding.instance.imageCache.containsKey(key), isTrue);

      final reader = store.ensureFullImage(
        source,
        priority: ImagePriority.visible,
      );
      final state = await waitImageState(
        store,
        original,
        (state) => state.receivedBytes > 0,
      );
      expect(state.fraction, closeTo(.5, .01));
      final gallery = store.ensureFullImage(
        const ForumImageSource('$original#ignored', thumbUrl: preview),
      );
      expect(identical(gallery, reader), isTrue);
      expect(store.watch(original).value, same(state));
      expect(store.bestCached(source), same(thumb));
      expect(
        await fixture.directory
            .list()
            .where((entry) => entry.path.endsWith('.part'))
            .length,
        1,
      );
      expect(
        fixture.http.requests.where(
          (request) => request.uri.toString() == original,
        ),
        hasLength(1),
      );
      final request = fixture.http.requests.last;
      expect(
        request.headers[HttpHeaders.userAgentHeader],
        kDiscuzDesktopUserAgent,
      );
      expect(
        request.headers[HttpHeaders.refererHeader],
        'https://forum.test/forum/',
      );
      expect(request.headers[HttpHeaders.cookieHeader], 'session=fixture');

      response.release();
      final full = (await gallery)!;
      expect(store.previewByKey(originalKey), same(full));
      expect(await full.file.readAsBytes(), fullBytes);
      expect(full.info.mimeExt, 'png');
      expect(full.info.dimensions, (width: 320, height: 900));
      expect(store.bestCached(source), same(full));
      expect(await thumb.file.exists(), isFalse);
      expect(
        PaintingBinding.instance.imageCache.statusForKey(key).untracked,
        isTrue,
      );
      stream.removeListener(listener);
      expect(
        await fixture.directory
            .list()
            .where((entry) => entry.path.endsWith('.part'))
            .isEmpty,
        isTrue,
      );

      final reopened = ForumImageStore(
        fixture.directory,
        indexStore: media,
        dio: fixture.dio,
      );
      addTearDown(reopened.dispose);
      await reopened.initialize();
      expect(reopened.imageInfo(source)?.dimensions, (width: 320, height: 900));
      expect(
        (await reopened.ensureThumbnail(source))!.file.path,
        full.file.path,
      );
      expect(fixture.http.requests, hasLength(2));
    },
  );

  test(
    'queued requests respect urgent priority, visibility cancellation and retry',
    () async {
      final fixture = await ImageStoreFixture.create(
        indexStore: media,
        concurrency: 1,
      );
      addTearDown(fixture.dispose);
      final store = fixture.store;
      final bytes = await photoBytes(20, 20);
      final firstResponse = fixture.http.reply(original, bytes, pauseAfter: 16);
      const urgent = ForumImageSource('https://cdn.test/urgent.png');
      const visible = ForumImageSource('https://cdn.test/visible.png');
      const hidden = ForumImageSource('https://cdn.test/hidden.png');
      final owner = Object();
      fixture.http.reply(urgent.fullUrl, bytes);
      fixture.http.reply(visible.fullUrl, bytes);
      fixture.http.reply(hidden.fullUrl, bytes);
      final first = store.ensureFullImage(source);
      await waitImageState(store, original, (s) => s.receivedBytes > 0);
      store.setVisible(visible, owner, true);
      store.setVisible(hidden, owner, true);
      expect(
        store.watch(hidden.fullUrl).value.phase,
        ImageTransferPhase.queued,
      );
      store.setGalleryCurrent(hidden, owner, true);
      store.setVisible(hidden, owner, false);
      expect(
        store.watch(hidden.fullUrl).value.phase,
        ImageTransferPhase.queued,
      );
      store.setGalleryCurrent(hidden, owner, false);
      expect(store.watch(hidden.fullUrl).value.phase, ImageTransferPhase.idle);
      final urgentResult = store.ensureFullImage(urgent);
      firstResponse.release();
      expect(await first, isNotNull);
      expect(await urgentResult, isNotNull);
      await waitImageState(store, visible.fullUrl, (s) => s.image != null);
      expect(fixture.http.requests.map((r) => r.uri.toString()), [
        original,
        urgent.fullUrl,
        visible.fullUrl,
      ]);
      expect(
        fixture.http.requests[1].headers,
        isNot(contains(HttpHeaders.cookieHeader)),
      );

      final interrupted = fixture.http.reply(
        hidden.fullUrl,
        bytes,
        pauseAfter: 16,
      );
      final cancelled = store.ensureFullImage(hidden);
      await waitImageState(store, hidden.fullUrl, (s) => s.receivedBytes > 0);
      store.cancel(hidden.fullUrl);
      expect(await cancelled, isNull);
      expect(store.cached(hidden.fullUrl), isNull);
      interrupted.release();
      expect(await store.ensureFullImage(hidden), isNotNull);
    },
  );

  test('a failed SQLite cache clear leaves the files and index usable', () async {
    final fixture = await ImageStoreFixture.create(indexStore: media);
    addTearDown(fixture.dispose);
    fixture.http.reply(original, await photoBytes(20, 30));
    final image = (await fixture.store.ensureFullImage(
      const ForumImageSource(original),
    ))!;
    await media.db.customStatement(
      "CREATE TRIGGER fail_clear BEFORE DELETE ON image_cache_index BEGIN SELECT RAISE(ABORT, 'test'); END",
    );
    await expectLater(fixture.store.clearAll(), throwsA(isA<Exception>()));
    expect(await image.file.exists(), isTrue);
    expect(fixture.store.cached(original), same(image));
    expect(await media.images(), hasLength(1));
    await media.db.customStatement('DROP TRIGGER fail_clear');
    await fixture.store.clearAll();
    expect(await media.images(), isEmpty);
    expect(await image.file.exists(), isFalse);
  });

  test(
    'default 300 MiB policy evicts the least recent file at an injected cap',
    () async {
      final bytes = await photoBytes(20, 30);
      final fixture = await ImageStoreFixture.create(
        indexStore: media,
        maxBytes: bytes.length,
      );
      addTearDown(fixture.dispose);
      expect(ForumImageStore.defaultMaxBytes, 300 * 1024 * 1024);
      fixture.http.reply(preview, bytes);
      final oldest = (await fixture.store.ensureFullImage(
        const ForumImageSource(preview),
      ))!;
      await oldest.file.setLastModified(DateTime(2000));
      fixture.http.reply(original, bytes);
      final newest = (await fixture.store.ensureFullImage(
        const ForumImageSource(original),
      ))!;
      await fixture.store.enforceCap();
      expect(await oldest.file.exists(), isFalse);
      final index = await media.images();
      final evicted = index.singleWhere(
        (r) => r.imageKey == ForumImageStore.fileKey(preview),
      );
      expect(evicted.fileBytes, isNull);
      expect(evicted.width, 20);
      expect(evicted.layoutOrder, isNotNull);
      expect(
        File('${fixture.directory.path}/size-index.json').existsSync(),
        isFalse,
      );
      final reload = ForumImageStore(
        fixture.directory,
        indexStore: media,
        dio: fixture.dio,
      );
      addTearDown(reload.dispose);
      await reload.ready;
      expect(reload.cached(preview), isNull);
      expect(reload.imageInfo(const ForumImageSource(preview))?.dimensions, (
        width: 20,
        height: 30,
      ));
      expect(await newest.file.exists(), isTrue);
      expect(await fixture.store.inspectStats(), (
        totalBytes: bytes.length,
        fileCount: 1,
      ));
      await fixture.store.clearAll();
      expect(await media.images(), isEmpty);
      expect(await fixture.store.inspectStats(), (totalBytes: 0, fileCount: 0));
    },
  );

  test(
    'a thumbnail alias preserves another original across cache reopen',
    () async {
      final fixture = await ImageStoreFixture.create(indexStore: media);
      addTearDown(fixture.dispose);
      final bytes = await photoBytes(240, 140);
      fixture.http.reply(preview, bytes);
      final asThumbnail = await fixture.store.ensureThumbnail(source);
      final previewAsOriginal = (await fixture.store.ensureFullImage(
        const ForumImageSource(preview),
      ))!;
      expect(previewAsOriginal, same(asThumbnail));
      await fixture.store.enforceCap();
      final reopened = ForumImageStore(
        fixture.directory,
        indexStore: media,
        dio: fixture.dio,
      );
      addTearDown(reopened.dispose);
      await reopened.initialize();
      fixture.http.reply(original, bytes);
      expect(await reopened.ensureFullImage(source), isNotNull);
      expect(await previewAsOriginal.file.exists(), isTrue);
      expect(reopened.cached(preview)?.file.path, previewAsOriginal.file.path);
      expect(fixture.http.requests, hasLength(2));
    },
  );

  test(
    'a queued original can join its alias without thumbnail promotion cancelling it',
    () async {
      final fixture = await ImageStoreFixture.create(indexStore: media);
      addTearDown(fixture.dispose);
      final bytes = await photoBytes(240, 140);
      // Joining compares in-flight futures, which exist once the index loads.
      await fixture.store.ready;
      final heldPreview = fixture.http.reply(preview, bytes, pauseAfter: 30);
      fixture.http.reply(original, bytes);
      final asThumbnail = fixture.store.ensureThumbnail(source);
      await waitImageState(
        fixture.store,
        preview,
        (s) => s.receivedBytes >= 30,
      );
      final asOriginal = fixture.store.ensureFullImage(
        const ForumImageSource(preview),
      );
      expect(identical(asOriginal, asThumbnail), isTrue);
      expect(await fixture.store.ensureFullImage(source), isNotNull);
      heldPreview.release();
      expect(await asOriginal, isNotNull);
      expect(fixture.store.cached(preview), isNotNull);
      expect(fixture.http.requests, hasLength(2));
    },
  );

  test(
    'old JSON is ignored and actual offline originals are verified and indexed',
    () async {
      final fixture = await ImageStoreFixture.create(indexStore: media);
      addTearDown(fixture.dispose);
      final bytes = await photoBytes(80, 50);
      final goodKey = ForumImageStore.fileKey(original);
      final brokenKey = ForumImageStore.fileKey(preview);
      await File(
        '${fixture.directory.path}/$goodKey.image',
      ).writeAsBytes(bytes);
      final broken = File('${fixture.directory.path}/$brokenKey.image');
      await broken.writeAsBytes(bytes.sublist(0, bytes.length - 12));
      final index = File('${fixture.directory.path}/size-index.json');
      await index.writeAsString(
        jsonEncode({
          'version': 2,
          'sizes': {
            goodKey: [999, 111, 'png', false],
          },
          'files': {
            goodKey: [999, 111, 'png', false],
            brokenKey: [80, 50, 'png', false],
          },
        }),
      );
      await fixture.store.initialize();
      expect(
        fixture.store.watch(original).value.phase,
        ImageTransferPhase.ready,
      );
      expect(fixture.store.cached(original)?.info.dimensions, (
        width: 80,
        height: 50,
      ));
      expect(fixture.store.cached(preview), isNull);
      expect(await broken.exists(), isFalse);
      expect((await media.images()).single.width, 80);
      expect(await index.readAsString(), contains('999'));
      expect(fixture.http.requests, isEmpty);
    },
  );

  group('lazy index', () {
    // Downloads [original] through a store that is then closed, leaving the
    // file and a current index on disk.
    Future<CachedForumImage> seed(ImageStoreFixture fixture) async {
      fixture.http.reply(original, await photoBytes(120, 90));
      final writer = ForumImageStore(
        fixture.directory,
        indexStore: media,
        dio: fixture.dio,
      );
      try {
        return (await writer.ensureFullImage(source))!;
      } finally {
        writer.dispose();
      }
    }

    test(
      'lookups before the index loads wait for it and reuse the disk file',
      () async {
        final fixture = await ImageStoreFixture.create(indexStore: media);
        addTearDown(fixture.dispose);
        final seeded = await seed(fixture);
        final store = ForumImageStore(
          fixture.directory,
          indexStore: media,
          dio: fixture.dio,
        );
        addTearDown(store.dispose);

        expect(store.isReady, isFalse);
        expect(store.cached(original), isNull);
        final early = store.watch(original);
        expect(early.value.phase, ImageTransferPhase.idle);
        final revisions = <int>[];
        store.revision.addListener(() => revisions.add(store.revision.value));

        final full = store.ensureFullImage(source);
        final thumb = store.ensureThumbnail(source);
        expect((await full)!.file.path, seeded.file.path);
        expect((await thumb)!.file.path, seeded.file.path);
        expect(store.isReady, isTrue);
        expect(early.value.phase, ImageTransferPhase.ready);
        expect(early.value.image?.info.dimensions, (width: 120, height: 90));
        expect(revisions, isNotEmpty, reason: 'revision listeners refresh');
        expect(fixture.http.requests, hasLength(1), reason: 'no re-download');
      },
    );

    test('demand withdrawn before the index loads requests nothing', () async {
      final fixture = await ImageStoreFixture.create(indexStore: media);
      addTearDown(fixture.dispose);
      await seed(fixture);
      final store = ForumImageStore(
        fixture.directory,
        indexStore: media,
        dio: fixture.dio,
      );
      addTearDown(store.dispose);
      final owner = Object();
      const missing = ForumImageSource(
        'https://forum.test/forum/gone.jpg',
        thumbUrl: preview,
      );
      store.setThumbnailVisible(missing, owner, true);
      store.setThumbnailVisible(missing, owner, false);
      store.setVisible(missing, owner, true);
      store.setVisible(missing, owner, false);
      store.setVisible(source, owner, true);
      await store.ready;
      await waitImageState(
        store,
        original,
        (state) => state.phase == ImageTransferPhase.ready,
      );
      expect(store.watch(missing.fullUrl).value.phase, ImageTransferPhase.idle);
      expect(fixture.http.requests, hasLength(1));
      store.setVisible(source, owner, false);
    });

    test('an unindexed file is checked on demand before any download', () async {
      final fixture = await ImageStoreFixture.create(indexStore: media);
      addTearDown(fixture.dispose);
      final bytes = await photoBytes(64, 48);
      final fullFile = File(
        '${fixture.directory.path}/${ForumImageStore.fileKey(original)}.image',
      );
      await fullFile.writeAsBytes(bytes);
      final other = File(
        '${fixture.directory.path}/${ForumImageStore.fileKey(preview)}.image',
      );
      await other.writeAsBytes(bytes);
      // The background pass stays parked, so only demand can adopt.
      final parked = Completer<void>();
      final store = ForumImageStore(
        fixture.directory,
        indexStore: media,
        dio: fixture.dio,
        adoptAfter: () => parked.future,
      );
      addTearDown(store.dispose);
      unawaited(store.initialize());
      await store.ready;

      expect(store.cached(original), isNull);
      expect(store.hasLocalCopy(source), isTrue);
      final thumb = (await store.ensureThumbnail(source))!;
      expect(thumb.file.path, fullFile.path, reason: 'the original wins');
      expect(store.watch(original).value.phase, ImageTransferPhase.ready);
      expect(store.cached(preview), isNull, reason: 'not checked yet');
      final local = await store.ensureThumbnail(
        const ForumImageSource(preview),
      );
      expect(local?.file.path, other.path);
      expect(fixture.http.requests, isEmpty);

      parked.complete();
      await store.initialize();
      expect(store.cached(preview)?.info.dimensions, (width: 64, height: 48));
      final reopened = ForumImageStore(
        fixture.directory,
        indexStore: media,
        dio: fixture.dio,
      );
      addTearDown(reopened.dispose);
      await reopened.ready;
      expect(reopened.cached(preview), isNotNull, reason: 'index rewritten');
    });

    test(
      'clear and trim issued before the index loads see its files',
      () async {
        final fixture = await ImageStoreFixture.create(indexStore: media);
        addTearDown(fixture.dispose);
        final seeded = await seed(fixture);
        final trimmed = ForumImageStore(
          fixture.directory,
          indexStore: media,
          dio: fixture.dio,
          maxBytes: 1,
        );
        addTearDown(trimmed.dispose);
        final early = trimmed.watch(original);
        await trimmed.enforceCap();
        expect(await seeded.file.exists(), isFalse);
        expect(trimmed.cached(original), isNull);
        expect(early.value.phase, ImageTransferPhase.idle);

        final again = await seed(fixture);
        final cleared = ForumImageStore(
          fixture.directory,
          indexStore: media,
          dio: fixture.dio,
        );
        addTearDown(cleared.dispose);
        await cleared.clearAll();
        expect(await again.file.exists(), isFalse);
        expect(cleared.cached(original), isNull);
        expect(await cleared.inspectStats(), (totalBytes: 0, fileCount: 0));
      },
    );
  });

  test('incomplete response never becomes a cache file', () async {
    final fixture = await ImageStoreFixture.create(indexStore: media);
    addTearDown(fixture.dispose);
    final bytes = await photoBytes(40, 60);
    fixture.http.reply(original, bytes.sublist(0, 12));
    expect(await fixture.store.ensureFullImage(source), isNull);
    expect(
      fixture.store.watch(original).value.phase,
      ImageTransferPhase.failed,
    );
    expect(await fixture.store.inspectStats(), (totalBytes: 0, fileCount: 0));
    expect(await fixture.directory.list().isEmpty, isTrue);
  });

  test('magic bytes override a misleading URL extension', () {
    expect(ForumImageStore.imageExtension([255, 216, 255], 'x.gif'), 'jpg');
    expect(
      ForumImageStore.imageExtension([
        137,
        80,
        78,
        71,
        13,
        10,
        26,
        10,
      ], 'x.jpg'),
      'png',
    );
    expect(ForumImageStore.imageExtension('GIF89a'.codeUnits, 'x.jpg'), 'gif');
    expect(
      ForumImageStore.imageExtension('RIFF0000WEBP'.codeUnits, 'x.jpg'),
      'webp',
    );
    expect(ForumImageStore.imageExtension([], 'x.webp?aid=1'), 'webp');
  });

  test(
    'coalesces OS handover callbacks, preserving same-type changes and immediate offline status',
    () async {
      final changes = StreamController<List<ConnectivityResult>>();
      final defaults = StreamController<void>();
      var resets = 0;
      final policy = NetworkPolicyMonitor(
        check: () async => [ConnectivityResult.wifi],
        onNetworkChanged: () => resets++,
        defaultChanges: defaults.stream,
        changes: changes.stream,
      )..start();
      await Future<void>.delayed(Duration.zero);
      changes.add([ConnectivityResult.none]);
      defaults.add(null);
      await Future<void>.delayed(Duration.zero);
      expect(policy.isOffline, true);
      changes.add([ConnectivityResult.mobile]);
      defaults.add(null);
      await Future<void>.delayed(Duration.zero);
      expect(policy.isOffline, false);
      await Future<void>.delayed(const Duration(milliseconds: 160));
      expect(resets, 1);
      defaults.add(null);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 160));
      expect(resets, 2);
      defaults.add(null);
      await Future<void>.delayed(Duration.zero);
      policy.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 160));
      expect(resets, 2);
      await defaults.close();
      await changes.close();
    },
  );
  test(
    'Wi-Fi and wired transports are unmetered and stream wins over stale checks',
    () async {
      final changes = StreamController<List<ConnectivityResult>>();
      final pending = Completer<List<ConnectivityResult>>();
      var switches = 0;
      final network = NetworkPolicyMonitor(
        onNetworkChanged: () => switches++,
        check: () => pending.future,
        changes: changes.stream,
      )..start();
      addTearDown(() async {
        network.dispose();
        await changes.close();
      });
      expect(network.transport, ImageNetwork.unknown);
      changes.add([ConnectivityResult.ethernet]);
      await Future<void>.delayed(Duration.zero);
      expect(network.allows(AutoFullImageMode.wifiOrEthernet), isTrue);
      pending.complete([ConnectivityResult.mobile]);
      await Future<void>.delayed(Duration.zero);
      expect(network.allows(AutoFullImageMode.wifiOrEthernet), isTrue);
      expect(network.transport, ImageNetwork.ethernet);
      changes.add([ConnectivityResult.mobile]);
      await Future<void>.delayed(Duration.zero);
      expect(network.allows(AutoFullImageMode.wifiOrEthernet), isFalse);
      expect(network.transport, ImageNetwork.mobile);
      changes.add([ConnectivityResult.wifi]);
      await Future<void>.delayed(Duration.zero);
      expect(network.allows(AutoFullImageMode.wifiOrEthernet), isTrue);
      expect(network.transport, ImageNetwork.wifi);
      changes.add([ConnectivityResult.wifi, ConnectivityResult.vpn]);
      await Future<void>.delayed(Duration.zero);
      expect(network.transport, ImageNetwork.vpn);
      expect(switches, 4);
      expect(network.allows(AutoFullImageMode.wifiOrEthernet), isTrue);
      expect(network.allows(AutoFullImageMode.off), isFalse);
      expect(network.allows(AutoFullImageMode.always), isTrue);
    },
  );
}
