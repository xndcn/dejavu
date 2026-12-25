import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

/// A raw local server that drains requests at a fixed speed, like a slow
/// uplink. [respond] false accepts everything and never answers.
class _SlowServer {
  _SlowServer._(this._server, this.bytesPerSecond, this.respond) {
    _server.listen(_accept);
  }

  static Future<_SlowServer> start({
    int bytesPerSecond = 1 << 30,
    bool respond = true,
    int stopReadingAfter = 1 << 40,
    bool closeInstead = false,
    Duration answerAfter = Duration.zero,
  }) async =>
      _SlowServer._(
          await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
          bytesPerSecond,
          respond,
        )
        .._stopAfter = stopReadingAfter
        .._closeInstead = closeInstead
        .._answerAfter = answerAfter;

  final ServerSocket _server;
  final int bytesPerSecond;
  final bool respond;
  int _stopAfter = 1 << 40;
  bool _closeInstead = false;
  Duration _answerAfter = Duration.zero;
  int received = 0;
  int requests = 0;
  final _sockets = <Socket>[];

  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}/forum/');

  void _accept(Socket socket) {
    _sockets.add(socket);
    // Keep the kernel from hiding the pacing behind a large receive window.
    socket.setRawOption(
      RawSocketOption.fromInt(
        RawSocketOption.levelSocket,
        Platform.isLinux ? 8 : 0x1002,
        32 << 10,
      ),
    );
    final head = BytesBuilder();
    int? expected;
    var body = 0;
    late StreamSubscription<Uint8List> sub;
    sub = socket.listen((data) {
      if (expected == null) {
        head.add(data);
        final text = String.fromCharCodes(head.toBytes());
        final end = text.indexOf('\r\n\r\n');
        if (end < 0) return;
        requests++;
        expected = int.parse(
          RegExp(
            r'content-length: (\d+)',
            caseSensitive: false,
          ).firstMatch(text)!.group(1)!,
        );
        body = head.length - end - 4;
        received += body;
      } else {
        body += data.length;
        received += data.length;
      }
      if (body >= expected!) {
        if (_closeInstead) {
          socket.destroy();
        } else if (respond) {
          const reply = 'DISCUZUPLOAD|1|0|88001|1';
          Timer(
            _answerAfter,
            () => socket.write(
              'HTTP/1.1 200 OK\r\nContent-Length: ${reply.length}\r\n'
              'Connection: close\r\n\r\n$reply',
            ),
          );
        }
        return;
      }
      if (body >= _stopAfter) {
        sub.pause();
        return;
      }
      sub.pause(
        Future<void>.delayed(
          Duration(microseconds: data.length * 1000000 ~/ bytesPerSecond),
        ),
      );
    }, onError: (Object _) {});
    unawaited(socket.done.then((_) {}, onError: (Object _) {}));
  }

  Future<void> close() async {
    for (final socket in _sockets) {
      socket.destroy();
    }
    await _server.close();
  }
}

Discuz7Adapter _adapter(Uri base) =>
    Discuz7Adapter(baseUri: base, cookieJar: CookieJar(), useIsolate: false);

UploadImageRequest _image(int bytes) => UploadImageRequest(
  filename: 'a.jpg',
  bytes: Uint8List(bytes),
  mimeType: 'image/jpeg',
  uploadUid: '1',
  uploadHash: 'hash',
  boardId: '2',
);

final _spec = ComposeFormSpec(
  formhash: '00000000',
  posttime: '1796779588',
  boardId: '2',
  threadId: '100',
);

Future<Object> _failure(Future<Object?> future) async {
  try {
    await future;
  } catch (error) {
    return error;
  }
  fail('expected a failure');
}

/// Runs one body through the transport with short budgets.
Future<Object?> _post(
  _SlowServer server,
  RequestTimeouts policy, {
  int size = 2 << 20,
  bool proxied = false,
}) async {
  final dio =
      Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 5),
            sendTimeout: const Duration(milliseconds: 300),
            receiveTimeout: const Duration(milliseconds: 300),
            responseType: ResponseType.bytes,
          ),
        )
        ..httpClientAdapter = TimedHttpAdapter(
          client: () =>
              HttpClient()
                ..findProxy = (_) =>
                    proxied ? 'PROXY 127.0.0.1:${server.base.port}' : 'DIRECT',
        );
  addTearDown(() => dio.close(force: true));
  try {
    await dio.postUri<List<int>>(
      server.base,
      data: Stream<List<int>>.fromIterable([
        for (var i = 0; i < size; i += 16 << 10) Uint8List(16 << 10),
      ]),
      options: Options(
        headers: {HttpHeaders.contentLengthHeader: size},
        extra: {RequestTimeouts.extraKey: policy},
      ),
    );
    return null;
  } on DioException catch (error) {
    return error.error;
  }
}

void main() {
  test(
    'a slow but moving upload outlives the response header budget',
    () async {
      // 9 seconds of steady transfer. The former 8 second header budget and
      // Dio's 15 second total send limit both covered the whole body.
      final server = await _SlowServer.start(bytesPerSecond: 400 << 10);
      addTearDown(server.close);
      final adapter = _adapter(server.base);
      addTearDown(adapter.close);
      final gaps = <double>[];
      const size = 3600 << 10;
      final done = await adapter.uploadImage(
        _image(size),
        onProgress: (sent, total) => gaps.add((sent - server.received) / total),
      );
      expect(done.aid, '88001');
      expect(server.received, greaterThan(size));
      // Shown progress follows the server instead of jumping to 99%.
      expect(gaps.length, greaterThan(100));
      expect(gaps.reduce((a, b) => a > b ? a : b), lessThan(.25));
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );

  test('sending is limited by missing progress, not by total time', () async {
    const policy = RequestTimeouts(
      overall: Duration(seconds: 30),
      sendIdle: Duration(milliseconds: 800),
      responseWait: Duration(milliseconds: 700),
      slowestUplink: 1 << 20,
    );
    final moving = await _SlowServer.start(bytesPerSecond: 1 << 20);
    final stuck = await _SlowServer.start(stopReadingAfter: 200 << 10);
    final silent = await _SlowServer.start(respond: false);
    addTearDown(moving.close);
    addTearDown(stuck.close);
    addTearDown(silent.close);
    final results = await Future.wait([
      _post(moving, policy),
      _post(stuck, policy),
      _post(silent, policy, size: 64 << 10),
    ]);
    expect(results[0], isNull);
    expect((results[1]! as HttpTimeout).kind, HttpTimeoutKind.sendStall);
    expect((results[2]! as HttpTimeout).kind, HttpTimeoutKind.responseHeaders);
  });

  test('a proxy that swallows the body gets time to forward it', () async {
    const policy = RequestTimeouts(
      overall: Duration(seconds: 30),
      responseWait: Duration(milliseconds: 300),
      slowestUplink: 1 << 20,
    );
    final server = await _SlowServer.start(
      answerAfter: const Duration(milliseconds: 1300),
    );
    addTearDown(server.close);
    final results = await Future.wait([
      _post(server, policy, proxied: true),
      _post(server, policy),
    ]);
    expect(results[0], isNull);
    expect((results[1]! as HttpTimeout).kind, HttpTimeoutKind.responseHeaders);
  });

  test('the overall deadline still ends an endless write', () async {
    final server = await _SlowServer.start(bytesPerSecond: 256 << 10);
    addTearDown(server.close);
    final error = await _post(
      server,
      const RequestTimeouts(
        overall: Duration(milliseconds: 900),
        sendIdle: Duration(seconds: 5),
        responseWait: Duration(seconds: 5),
      ),
    );
    expect((error! as HttpTimeout).kind, HttpTimeoutKind.overall);
  });

  group('a failed reply reports whether the forum may have received it', () {
    Future<Object> reply(Uri base, {ForumCancellation? cancellation}) async {
      final adapter = _adapter(base);
      addTearDown(adapter.close);
      return _failure(
        adapter.createReply(
          ReplyRequest(threadId: '100', body: '正文内容', formSpec: _spec),
          cancellation: cancellation,
        ),
      );
    }

    test('connection closed after the body was sent', () async {
      final server = await _SlowServer.start(closeInstead: true);
      addTearDown(server.close);
      final error = await reply(server.base);
      expect(
        error,
        isA<NetworkException>().having(
          (e) => e.mayHaveSucceeded,
          'mayHaveSucceeded',
          isTrue,
        ),
      );
      expect(server.requests, 1, reason: 'a write is never repeated');
    });

    test('cancelled while waiting for the answer', () async {
      final server = await _SlowServer.start(respond: false);
      addTearDown(server.close);
      final cancel = _Cancellation();
      final pending = reply(server.base, cancellation: cancel);
      while (server.requests == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      cancel.cancel();
      expect(((await pending) as NetworkException).mayHaveSucceeded, isTrue);
    });

    test('never connected', () async {
      final server = await _SlowServer.start();
      final base = server.base;
      await server.close();
      expect(
        ((await reply(base)) as NetworkException).mayHaveSucceeded,
        isFalse,
      );
    });
  });
}

class _Cancellation implements ForumCancellation {
  final _listeners = <void Function()>[];
  @override
  bool isCancelled = false;
  void cancel() {
    isCancelled = true;
    for (final listener in _listeners.toList()) {
      listener();
    }
  }

  @override
  void Function() addListener(void Function() listener) {
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }
}
