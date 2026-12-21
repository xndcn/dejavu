import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mocktail/mocktail.dart';

import 'package:dejavu/core/debug/debug_hub.dart';
import 'package:dejavu/core/debug/image_trace.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/image_fixtures.dart';

class _Client extends Mock implements HttpClient {}

class _Request extends Mock implements HttpClientRequest {}

class _Headers extends Mock implements HttpHeaders {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const full = 'https://img02.4d4y.com/private-photo.jpg?token=secret';
  const preview = 'https://img02.4d4y.com/private-preview.jpg?token=secret';
  final source = ForumImageSource(
    full,
    thumbUrl: preview,
    referer: Uri.parse(
      'https://www.4d4y.com/forum/viewthread.php?tid=123&formhash=secret',
    ),
  );

  test(
    'shared transfer, transient failure and reader frame are one safe record',
    () async {
      final hub = DebugHub();
      hub.images.network = () => ImageNetwork.wifi;
      final fixture = await ImageStoreFixture.create();
      addTearDown(fixture.dispose);
      final store = ForumImageStore(
        fixture.directory,
        dio: fixture.dio,
        traces: hub.images,
      );
      addTearDown(store.dispose);
      await store.ready;
      final bytes = await photoBytes(100, 100);
      final reply = fixture.http.reply(preview, bytes, pauseAfter: 32);
      var calls = 0;
      fixture.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (++calls == 1) {
              handler.reject(
                DioException.connectionError(
                  requestOptions: options,
                  reason: 'Bearer private-exception',
                ),
              );
            } else {
              handler.next(options);
            }
          },
        ),
      );
      final first = store.ensureThumbnail(source);
      final joined = store.ensureThumbnail(source);
      await waitImageState(store, preview, (s) => s.receivedBytes > 0);
      final row = hub.images.recent.single;
      expect(row.result, isNull);
      expect(row.stage, ImageStage.body);
      expect(row.bytes, 32);
      expect(row.joined, 1);
      expect(row.threadId, 123);
      expect(row.network, ImageNetwork.wifi);
      reply.release();
      final image = (await first)!;
      expect(await joined, same(image));
      expect(row.outcome, '重试成功');
      expect(row.status, 200);
      final attempts = row.toJson()['attempts']! as List<Map<String, Object?>>;
      expect(attempts, hasLength(2));
      expect(attempts.first['result'], 'connectionError');
      expect(attempts.first['receivedBytes'], 0);
      expect(attempts.last['network'], 'wifi');
      expect(attempts.last['activeThumbnails'], 1);
      expect(attempts.last['result'], 'success');
      expect(attempts.last['status'], 200);
      expect(attempts.last['chunks'], 2);
      expect(attempts.last['receivedBytes'], bytes.length);
      expect(attempts.last['maxChunkGapMs'], isA<int>());
      expect(attempts.last['fileIoMs'], isA<int>());
      expect(attempts.last, isNot(contains('connectionOpenMs')));
      expect(row.bytes, bytes.length);
      expect(row.expectedBytes, bytes.length);
      expect(
        ImageStage.values.fold<int>(0, (sum, s) => sum + row.duration(s)),
        row.elapsedMs,
      );
      store.readerFrame(image, decoded: true);
      expect(row.frameMs, isNotNull);
      expect(await store.ensureThumbnail(source), same(image));
      expect(hub.images.recent.first.result, ImageResult.cached);
      expect(hub.images.recent.first.toJson(), isNot(contains('attempts')));
      expect(await store.ensureFullImage(source), isNull);
      expect(hub.images.recent.first.status, 404);
      expect(hub.images.recent.first.result, ImageResult.failed);
      final json = hub.buildDiagnosticBundle();
      final data = jsonDecode(json) as Map<String, dynamic>;
      expect(data['images'], hasLength(3));
      final summary = hub.buildCompactFeedbackText(
        symptom: '图片/视频异常',
        viewContext: const DiagnosticViewContext(threadId: '123'),
      );
      expect(summary, contains('重试成功'));
      expect(summary, contains('HTTP 404'));
      expect(
        hub.buildCompactFeedbackText(
          symptom: '图片/视频异常',
          viewContext: const DiagnosticViewContext(threadId: '456'),
        ),
        isNot(contains('HTTP 404')),
      );
      for (final s in [
        'secret',
        'private-',
        'formhash',
        'token=',
        'Bearer ',
        'https://',
      ]) {
        expect('$summary$json', isNot(contains(s)));
      }
    },
  );

  test(
    'real Dio adapter distinguishes connection and response header timeouts without network',
    () async {
      final client = _Client();
      final request = _Request();
      final uri = Uri.parse(preview);
      final options = RequestOptions(path: preview);
      final log = ImageTraceLog();
      var transport = ImageNetwork.mobile;
      log.network = () => transport;
      var count = 0;
      when(() => client.openUrl('GET', uri)).thenAnswer((_) async {
        if (++count == 1) {
          transport = ImageNetwork.wifi;
          throw DioException.connectionTimeout(
            requestOptions: options,
            timeout: const Duration(seconds: 10),
          );
        }
        return request;
      });
      when(() => request.headers).thenReturn(_Headers());
      when(() => request.close()).thenAnswer(
        (_) async => throw DioException.receiveTimeout(
          requestOptions: options,
          timeout: const Duration(seconds: 6),
        ),
      );
      final directory = await Directory.systemTemp.createTemp('image-trace-');
      final store = ForumImageStore(directory, traces: log);
      addTearDown(() async {
        store.dispose();
        await directory.delete(recursive: true);
      });
      await store.ready;
      await HttpOverrides.runZoned(() async {
        expect(await store.ensureThumbnail(source), isNull);
      }, createHttpClient: (_) => client);
      expect(count, 2);
      final row = log.recent.single;
      final attempts = row.toJson()['attempts']! as List<Map<String, Object?>>;
      expect(attempts, hasLength(2));
      expect(attempts.first['network'], 'mobile');
      expect(attempts.first['endNetwork'], 'wifi');
      expect(attempts.first['phase'], 'connect');
      expect(attempts.first['result'], 'connectionTimeout');
      expect(attempts.first['connectTimeoutMs'], 10000);
      expect(attempts.first['connectionOpenMs'], isA<int>());
      expect(attempts.first, isNot(contains('responseWaitMs')));
      expect(attempts.last['network'], 'wifi');
      expect(attempts.last['result'], 'receiveTimeout');
      expect(attempts.last['phase'], 'headers');
      expect(attempts.last['responseWaitMs'], isA<int>());
      expect(attempts.last['receiveTimeoutMs'], 6000);
      expect(row.summary, contains('建立连接超时'));
      expect(jsonEncode(row.toJson()), isNot(contains('secret')));
    },
  );

  for (final partial in [false, true]) {
    test(
      'receive timeout preserves first attempt bytes before retry, partial=$partial',
      () async {
        final fixture = await ImageStoreFixture.create();
        addTearDown(fixture.dispose);
        final log = ImageTraceLog();
        final store = ForumImageStore(
          fixture.directory,
          dio: fixture.dio,
          traces: log,
        );
        addTearDown(store.dispose);
        await store.ready;
        final bytes = await photoBytes(80, 60);
        fixture.http.reply(preview, bytes);
        var calls = 0;
        fixture.dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              if (++calls > 1) return handler.next(options);
              Stream<Uint8List> stream() async* {
                if (partial) yield Uint8List.sublistView(bytes, 0, 12);
                throw DioException.receiveTimeout(
                  requestOptions: options,
                  timeout: const Duration(seconds: 6),
                );
              }

              handler.resolve(
                Response<ResponseBody>(
                  requestOptions: options,
                  statusCode: 200,
                  headers: Headers.fromMap({
                    'content-length': ['${bytes.length}'],
                  }),
                  data: ResponseBody(stream(), 200),
                ),
              );
            },
          ),
        );
        expect(await store.ensureThumbnail(source), isNotNull);
        final row = log.recent.single;
        expect(row.result, ImageResult.ready);
        final attempts =
            row.toJson()['attempts']! as List<Map<String, Object?>>;
        expect(attempts.first['phase'], partial ? 'body' : 'firstChunk');
        expect(attempts.first['result'], 'receiveTimeout');
        expect(attempts.first['status'], 200);
        expect(attempts.first['receivedBytes'], partial ? 12 : 0);
        expect(attempts.first['expectedBytes'], bytes.length);
        expect(attempts.last['result'], 'success');
        expect(attempts.last['receivedBytes'], bytes.length);
        expect(attempts.last['chunks'], 1);
        expect(row.bytes, bytes.length);
        expect(
          fixture.directory.listSync().where((f) => f.path.endsWith('.part')),
          isEmpty,
        );
      },
    );
  }

  for (final mode in [
    'resume',
    'weak',
    'ignored',
    'mismatch',
    'badRange',
    'redirect',
    'shortTail',
  ]) {
    test('verified range retry: $mode', () async {
      final fixture = await ImageStoreFixture.create();
      addTearDown(fixture.dispose);
      final log = ImageTraceLog();
      final store = ForumImageStore(
        fixture.directory,
        dio: fixture.dio,
        traces: log,
      );
      addTearDown(store.dispose);
      await store.ready;
      final bytes = await photoBytes(600, 800);
      final total = bytes.length;
      final offset = total - 19;
      const tag = '"sensitive-tag"';
      const redirected = 'https://img03.4d4y.com/other.jpg';
      var calls = 0;
      fixture.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            calls++;
            final initial = calls == 1;
            final ranged = calls == 2 && mode != 'weak';
            expect(
              options.headers['range'],
              ranged ? 'bytes=$offset-' : isNull,
            );
            expect(options.headers['if-range'], ranged ? tag : isNull);
            final redirect = mode == 'redirect' && calls == 2;
            final append = ranged && !redirect && mode != 'ignored';
            final code = redirect
                ? 302
                : append
                ? 206
                : 200;
            final payload = initial
                ? bytes.sublist(0, offset)
                : append
                ? bytes.sublist(offset, mode == 'shortTail' ? total - 1 : null)
                : bytes;
            handler.resolve(
              Response<ResponseBody>(
                requestOptions: options,
                statusCode: code,
                headers: Headers.fromMap({
                  if (redirect) 'location': [redirected],
                  'accept-ranges': ['bytes'],
                  'etag': [
                    mode == 'weak'
                        ? 'W/$tag'
                        : (mode == 'mismatch' && !initial)
                        ? '"other"'
                        : tag,
                  ],
                  'content-length': ['${append ? 19 : total}'],
                  if (append)
                    'content-range': [
                      'bytes ${mode == 'badRange' ? offset - 1 : offset}-${total - 1}/$total',
                    ],
                }),
                data: ResponseBody.fromBytes(payload, code),
              ),
            );
          },
        ),
      );
      final a = store.ensureThumbnail(source);
      final b = store.ensureThumbnail(source);
      final image = await a;
      expect(await b, same(image));
      expect(calls, mode == 'redirect' ? 3 : 2);
      if (['mismatch', 'badRange', 'shortTail'].contains(mode)) {
        expect(image, isNull);
        expect(store.cached(preview), isNull);
      } else {
        expect(await image!.file.readAsBytes(), bytes);
        expect(image.bytes, total);
      }
      final row = log.recent.single;
      expect(row.attempts, hasLength(2));
      if (mode == 'resume') {
        expect(row.totalReceivedBytes, total);
        expect(row.attempts.last.resumedFromBytes, offset);
        expect(row.attempts.last.remainingBytes, 0);
        expect(row.attempts.last.bytes, 19);
        expect(store.watch(preview).value.receivedBytes, total);
      }
      expect(jsonEncode(row.toJson()), isNot(contains('sensitive-tag')));
      expect(
        fixture.directory.listSync().where((f) => f.path.endsWith('.part')),
        isEmpty,
      );
    });
  }
  test(
    'range ignored with 200 restarts cleanly and preserves both attempts',
    () async {
      final fixture = await ImageStoreFixture.create();
      addTearDown(fixture.dispose);
      final log = ImageTraceLog();
      final store = ForumImageStore(
        fixture.directory,
        dio: fixture.dio,
        traces: log,
      );
      addTearDown(store.dispose);
      await store.ready;
      var calls = 0;
      final bytes = Uint8List(86897)
        ..setRange(0, 8, [137, 80, 78, 71, 13, 10, 26, 10]);
      fixture.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final length = ++calls == 1 ? 80622 : 57943;
            expect(
              options.headers['range'],
              calls == 1 ? isNull : 'bytes=80622-',
            );
            expect(
              options.headers['if-range'],
              calls == 1 ? isNull : '"sensitive-entity"',
            );
            Stream<Uint8List> body() async* {
              if (length > 65536) yield Uint8List.sublistView(bytes, 0, 65536);
              yield Uint8List.sublistView(
                bytes,
                length > 65536 ? 65536 : 0,
                length,
              );
              throw DioException.receiveTimeout(
                requestOptions: options,
                timeout: const Duration(seconds: 6),
              );
            }

            handler.resolve(
              Response<ResponseBody>(
                requestOptions: options,
                statusCode: 200,
                headers: Headers.fromMap({
                  'content-length': ['86897'],
                  'accept-ranges': ['bytes'],
                  'etag': ['"sensitive-entity"'],
                  'cf-ray': [
                    calls == 1
                        ? '0123456789abcdef-HKG'
                        : 'fedcba9876543210-SIN',
                  ],
                  'cf-cache-status': ['HIT'],
                }),
                data: ResponseBody(body(), 200),
              ),
            );
          },
        ),
      );
      expect(await store.ensureThumbnail(source), isNull);
      expect(calls, 2);
      final data = log.recent.single.toJson();
      expect(data['totalReceivedBytes'], 138565);
      expect(data['receivedBytes'], 57943);
      expect(data['sameStrongEtagOnRetry'], isTrue);
      expect(data['sameCdnPopOnRetry'], isFalse);
      expect(log.recent.single.retrySummary, contains('HKG → SIN'));
      expect(jsonEncode(data), isNot(contains('0123456789abcdef')));
      expect(log.recent.single.summary, contains('Cloudflare · HKG'));
      expect(data, isNot(contains('samePeerOnRetry')));
      final attempts = data['attempts']! as List<Map<String, Object?>>;
      expect(attempts.first['writtenBytes'], 80622);
      expect(attempts.first['remainingBytes'], 6275);
      expect(attempts.last['writtenBytes'], 57943);
      expect(attempts.last['remainingBytes'], 28954);
      expect(attempts.first['response'], containsPair('rangeRequested', false));
      expect(attempts.first['response'], containsPair('acceptRanges', 'bytes'));
      expect(jsonEncode(data), isNot(contains('sensitive-entity')));
      expect(fixture.directory.listSync(), isEmpty);
    },
  );

  test(
    'retry peer comparison is scoped to anonymous addresses and visible in exported JSON',
    () {
      final log = ImageTraceLog();
      for (final same in [true, false]) {
        final row = log.begin(
          fullUrl: full,
          host: 'img02.4d4y.com',
          thumbnail: true,
        )!;
        for (final address in [
          '2001:db8::1',
          same ? '2001:db8::1' : '2001:db8::2',
        ]) {
          final a = ImageAttempt(
            network: ImageNetwork.mobile,
            startOffsetMs: row.elapsedMs,
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 6),
            activeThumbnails: 1,
            activeOriginals: 0,
          );
          row.attempts.add(a);
          final hop = a.timing.beginOpen();
          hop.selected(hop.dialing(InternetAddress(address)));
          a.finish(ImageNetwork.mobile, null);
        }
        expect(row.toJson()['samePeerOnRetry'], same);
        expect(row.toJson(), isNot(contains('sameCdnPopOnRetry')));
        expect(jsonEncode(row.toJson()), isNot(contains('2001:db8')));
      }
    },
  );

  test(
    'different ray IDs with the same POP compare equal, missing POP stays unknown',
    () {
      for (final missing in [true, false]) {
        final row = ImageTraceLog().begin(
          fullUrl: full,
          host: 'img02.4d4y.com',
          thumbnail: true,
        )!;
        for (final id in ['1234567890abcdef', 'abcdef1234567890']) {
          final a = ImageAttempt(
            network: ImageNetwork.mobile,
            startOffsetMs: 0,
            connectTimeout: null,
            receiveTimeout: null,
            activeThumbnails: 1,
            activeOriginals: 0,
          );
          if (!missing || row.attempts.isNotEmpty) {
            a.timing.recordHeaders(
              {
                'cf-ray': ['$id-HKG'],
              },
              RequestOptions(path: preview),
              null,
            );
          }
          row.attempts.add(a);
          a.finish(ImageNetwork.mobile, null);
        }
        expect(row.sameCdnPopOnRetry, missing ? null : true);
      }
    },
  );

  test(
    'bounded photo records respect pause, HTTP clear and source privacy',
    () {
      final hub = DebugHub();
      ImageTrace? begin() => hub.images.begin(
        fullUrl: full,
        host: 'private-host.invalid',
        thumbnail: true,
        referer: Uri.parse('https://www.4d4y.com/forum/pm.php?tid=123'),
      );
      for (var i = 0; i < 105; i++) {
        begin()!
          ..bytes = i
          ..finish(ImageResult.ready);
      }
      expect(hub.images.recent, hasLength(100));
      expect(hub.images.recent.last.bytes, 5);
      expect(hub.images.recent.last.threadId, isNull);
      expect(hub.buildDiagnosticBundle(), isNot(contains('private-host')));
      final pending = begin()!;
      hub.recording = false;
      pending.finish(ImageResult.failed, reason: '超时');
      expect(begin(), isNull);
      expect(hub.images.recent, hasLength(99));
      expect(hub.images.recent.any((r) => r.abnormal), isFalse);
      hub.recording = true;
      final active = begin()!;
      hub.clearAll(tag: 'HTTP');
      active.finish(ImageResult.cancelled);
      expect(hub.images.recent, isEmpty);
      expect(jsonDecode(hub.buildDiagnosticBundle())['images'], isEmpty);
    },
  );
}
