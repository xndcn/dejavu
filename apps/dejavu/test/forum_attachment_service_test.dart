import 'dart:async';
import 'dart:io';

import 'package:dejavu/core/forum_attachment_service.dart';
import 'package:dio/dio.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';

final _base = Uri.parse('https://forum.test/forum/');
final _referer = _base.resolve('viewthread.php?tid=17');
const _block = FileBlock(
  attachmentId: '42',
  filename: '../sample\\.zip',
  downloadUrl: 'https://forum.test/forum/attachment.php?aid=signed',
);
const _key = (postId: '99', attachmentId: '42');

final class _MockAdapter implements HttpClientAdapter {
  late ResponseBody Function(RequestOptions) onRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancelFuture,
  ) async => onRequest(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late _MockAdapter http;
  late Dio dio;
  late String target;
  late int expiries;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('dejavu-attachments-');
    target = '${temp.path}/chosen.zip';
    http = _MockAdapter();
    dio = Dio()..httpClientAdapter = http;
    expiries = 0;
  });
  tearDown(() async {
    dio.close(force: true);
    await temp.delete(recursive: true);
  });

  ForumAttachmentService create({
    Future<String?> Function(String)? pick,
    bool android = false,
  }) {
    final service = ForumAttachmentService(
      dio: dio,
      forumBase: _base,
      android: android,
      temporaryDirectory: () async => temp,
      pickSavePath: pick ?? (_) async => target,
      cookieHeader: (uri) async {
        expect(uri.origin, _base.origin);
        return 'session=fixture';
      },
      onSessionExpired: () => expiries++,
    );
    addTearDown(service.dispose);
    return service;
  }

  test(
    'an abandoned Linux partial does not block the selected destination',
    () async {
      final service = create();
      final abandoned = File('$target.dejavu.part');
      await abandoned.writeAsBytes([0, 1, 2]);
      http.onRequest = (_) => ResponseBody.fromBytes([3, 4, 5], 200);

      final saved = await service.download(_key, _block, referer: _referer);
      expect(saved?.path, target);
      expect(await File(target).readAsBytes(), [3, 4, 5]);
      expect(await abandoned.readAsBytes(), [0, 1, 2]);
      expect(
        (await temp.list().toList()).map((entry) => entry.path),
        unorderedEquals([target, abandoned.path]),
      );
    },
  );

  test(
    'failed and restricted replacement attempts retain the saved destination',
    () async {
      final service = create();
      http.onRequest = (_) => ResponseBody.fromBytes([1, 2, 3], 200);
      final saved = (await service.download(_key, _block, referer: _referer))!;

      http.onRequest = (_) => ResponseBody.fromBytes(
        [9],
        200,
        headers: {
          'content-length': ['3'],
        },
      );
      expect(await service.download(_key, _block, referer: _referer), isNull);
      expect(service.watch(_key).value.phase, AttachmentTransferPhase.failed);
      expect(service.watch(_key).value.saved, same(saved));
      expect(await File(saved.path).readAsBytes(), [1, 2, 3]);
      expect((await temp.list().toList()).map((entry) => entry.path), [target]);

      http.onRequest = (_) => ResponseBody.fromBytes(
        gbkCodec.encode('<div class="alert_error">积分不足</div>'),
        200,
        headers: {
          'content-type': ['text/html'],
        },
      );
      expect(await service.download(_key, _block, referer: _referer), isNull);
      expect(
        service.watch(_key).value.phase,
        AttachmentTransferPhase.restricted,
      );
      expect(service.watch(_key).value.saved, same(saved));
      await File(target).delete();
      expect(await service.open(_key), contains('已被移动或删除'));
      expect(service.watch(_key).value.phase, AttachmentTransferPhase.idle);
    },
  );

  test('rejects non-forum endpoints without requesting credentials', () async {
    final service = create();
    http.onRequest = (_) => throw StateError('unexpected network I/O');
    for (final url in [
      'https:attachment.php',
      'https://another.test/forum/attachment.php?aid=42',
      'https://forum.test/forum/viewthread.php?aid=42',
    ]) {
      final block = FileBlock(
        attachmentId: '42',
        filename: 'file.zip',
        downloadUrl: url,
      );
      expect(service.downloadUri(block), isNull);
      expect(await service.download(_key, block, referer: _referer), isNull);
      expect(service.watch(_key).value.errorMessage, contains('附件链接无效'));
    }
  });

  test('save picker precedes network and cancellation is silent', () async {
    final service = create(
      pick: (name) async {
        expect(name, sanitizeAttachmentName(_block.filename));
        expect(name, isNot(contains(RegExp(r'[/\\]|\.\.'))));
        return null;
      },
    );
    http.onRequest = (_) => throw StateError('unexpected network I/O');
    expect(await service.download(_key, _block, referer: _referer), isNull);
    expect(service.watch(_key).value.phase, AttachmentTransferPhase.idle);
    expect(await temp.list().toList(), isEmpty);
    expect(
      sanitizeAttachmentName('\u0000....\\/\n'),
      isNot(contains(RegExp(r'[/\\.\x00-\x1f]'))),
    );
    expect(
      sanitizeAttachmentName('${List.filled(200, '中').join()}.zip'),
      endsWith('.zip'),
    );
  });

  test(
    'stream publishes progress; cancellation disconnects and removes partial bytes',
    () async {
      final stopped = Completer<void>();
      final stream = StreamController<Uint8List>(onCancel: stopped.complete);
      final service = create();
      final watch = service.watch(_key);
      final progress = Completer<void>();
      watch.addListener(() {
        if (!progress.isCompleted && watch.value.receivedBytes == 3) {
          progress.complete();
        }
      });
      http.onRequest = (request) {
        expect(request.uri.queryParameters['aid'], 'signed');
        expect(request.headers[HttpHeaders.cookieHeader], 'session=fixture');
        expect(
          request.headers[HttpHeaders.userAgentHeader],
          kDiscuzDesktopUserAgent,
        );
        expect(request.headers[HttpHeaders.refererHeader], _referer.toString());
        expect(request.followRedirects, isFalse);
        stream.add(Uint8List.fromList([1, 2, 3]));
        return ResponseBody(
          stream.stream,
          200,
          headers: {
            'content-length': ['6'],
          },
        );
      };

      final operation = service.download(_key, _block, referer: _referer);
      await progress.future.timeout(const Duration(seconds: 2));
      expect(watch.value.fraction, .5);
      final part = (await temp.list().toList()).single as File;
      expect(part.path, endsWith('.part'));
      expect(await part.readAsBytes(), [1, 2, 3]);
      expect(await File(target).exists(), isFalse);
      service.cancel(_key);
      await stopped.future.timeout(const Duration(seconds: 2));
      expect(await operation, isNull);
      await stream.close();
      expect(watch.value.phase, AttachmentTransferPhase.idle);
      expect(await temp.list().toList(), isEmpty);
    },
  );

  test(
    'Linux saves exact bytes and clears the ready state for a missing file',
    () async {
      final service = create();
      http.onRequest = (_) => ResponseBody.fromBytes([1, 2, 3], 200);
      final saved = (await service.download(_key, _block, referer: _referer))!;
      expect(saved.path, target);
      expect(saved.fileName, 'chosen.zip');
      expect(await File(target).readAsBytes(), [1, 2, 3]);
      expect((await temp.list().toList()).map((entry) => entry.path), [target]);
      expect(service.watch(_key).value.phase, AttachmentTransferPhase.saved);
      await File(target).delete();
      expect(await service.open(_key), contains('已被移动或删除'));
      expect(service.watch(_key).value.phase, AttachmentTransferPhase.idle);
    },
  );

  test(
    'GBK errors classify expiry, restrictions and stale signatures without overwriting',
    () async {
      final service = create();
      await File(target).writeAsString('existing');
      for (final (html, mime, phase, message) in [
        (
          '<html><div id="umenu"><a href="logging.php?action=login">登录</a></div></html>',
          'text/html; charset=gbk',
          AttachmentTransferPhase.failed,
          '登录已过期',
        ),
        (
          '<div class="alert_error">积分不足，需要 3 分</div>',
          'application/octet-stream',
          AttachmentTransferPhase.restricted,
          '积分不足，需要 3 分',
        ),
        (
          '<html><div class="alert_info">附件链接已失效，签名过期</div></html>',
          'text/html',
          AttachmentTransferPhase.failed,
          '刷新当前页',
        ),
      ]) {
        http.onRequest = (_) => ResponseBody.fromBytes(
          gbkCodec.encode(html),
          200,
          headers: {
            'content-type': [mime],
          },
        );
        expect(await service.download(_key, _block, referer: _referer), isNull);
        final state = service.watch(_key).value;
        expect(state.phase, phase);
        expect(
          state.errorMessage ?? state.restrictedMessage,
          contains(message),
        );
        expect(await File(target).readAsString(), 'existing');
        expect((await temp.list().toList()).map((entry) => entry.path), [
          target,
        ]);
      }
      expect(expiries, 1);
    },
  );

  test(
    'Android uses actual MediaStore name and content URI for opening and sharing',
    () async {
      final service = create(android: true);
      const channel = MethodChannel('dejavu/attachments');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      var missing = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        final args = call.arguments as Map<Object?, Object?>;
        if (call.method == 'saveToDownloads') {
          final path = args['tempPath']! as String;
          expect(File(path).readAsBytesSync(), [1, 2, 3]);
          expect(args['fileName'], sanitizeAttachmentName(_block.filename));
          return {
            'path': '/storage/emulated/0/Download/Dejavu/sample (1).zip',
            'uri': 'content://media/downloads/42',
            'fileName': 'sample (1).zip',
            'directory': '/storage/emulated/0/Download/Dejavu',
            'mimeType': 'application/zip',
          };
        }
        expect(args['uriOrPath'], 'content://media/downloads/42');
        expect(args['mimeType'], 'application/zip');
        if (missing) throw PlatformException(code: 'missing_file');
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      http.onRequest = (_) => ResponseBody.fromBytes([1, 2, 3], 200);
      final saved = await service.download(_key, _block, referer: _referer);
      expect(saved?.fileName, 'sample (1).zip');
      expect(await temp.list().toList(), isEmpty);
      expect(await service.open(_key), isNull);
      expect(await service.open(_key, share: true), isNull);
      missing = true;
      expect(await service.open(_key), contains('可以重新下载'));
      expect(calls, ['saveToDownloads', 'openFile', 'shareFile', 'openFile']);
      expect(service.watch(_key).value.phase, AttachmentTransferPhase.idle);
    },
  );
}
