import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:forum_core/forum_core.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum AttachmentTransferPhase { idle, downloading, saved, failed, restricted }

typedef AttachmentKey = ({String postId, String attachmentId});

final class SavedAttachment {
  const SavedAttachment({
    required this.path,
    required this.fileName,
    required this.directory,
    required this.mimeType,
    this.uri,
  });

  final String path;
  final String fileName;
  final String directory;
  final String mimeType;
  final String? uri;
}

final class AttachmentTransferState {
  const AttachmentTransferState(
    this.phase, {
    this.receivedBytes = 0,
    this.totalBytes,
    this.saved,
    this.errorMessage,
    this.restrictedMessage,
    this.committing = false,
  });

  final AttachmentTransferPhase phase;
  final int receivedBytes;
  final int? totalBytes;
  final SavedAttachment? saved;
  final String? errorMessage;
  final String? restrictedMessage;
  final bool committing;

  double? get fraction => totalBytes == null || totalBytes! <= 0
      ? null
      : (receivedBytes / totalBytes!).clamp(0.0, 1.0);
}

final class ForumAttachmentService {
  ForumAttachmentService({
    required this.forumBase,
    this.cookieHeader,
    this.onSessionExpired,
    Dio? dio,
    bool? android,
    Future<String?> Function(String suggestedName)? pickSavePath,
    Future<Directory> Function()? temporaryDirectory,
    MethodChannel channel = const MethodChannel('dejavu/attachments'),
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 30),
             ),
           ),
       _ownsDio = dio == null,
       _android = android ?? Platform.isAndroid,
       _pickSavePath = pickSavePath ?? _nativeSavePath,
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
       _channel = channel;

  final Uri forumBase;
  final Future<String?> Function(Uri)? cookieHeader;
  final VoidCallback? onSessionExpired;
  final Dio _dio;
  final bool _ownsDio;
  final bool _android;
  final Future<String?> Function(String) _pickSavePath;
  final Future<Directory> Function() _temporaryDirectory;
  final MethodChannel _channel;

  static const idle = AttachmentTransferState(AttachmentTransferPhase.idle);
  final _states = <AttachmentKey, ValueNotifier<AttachmentTransferState>>{};
  final _active = <AttachmentKey, CancelToken>{};
  bool _disposed = false;

  ValueListenable<AttachmentTransferState> watch(AttachmentKey key) =>
      _states.putIfAbsent(key, () => ValueNotifier(idle));

  void _publish(AttachmentKey key, AttachmentTransferState state) {
    if (!_disposed) _states[key]?.value = state;
  }

  void cancel(AttachmentKey key) {
    if (_states[key]?.value.committing != true) _active[key]?.cancel();
  }

  Uri? downloadUri(FileBlock block) {
    final uri = block.downloadUrl == null
        ? forumBase
              .resolve('attachment.php')
              .replace(queryParameters: {'aid': block.attachmentId})
        : Uri.tryParse(block.downloadUrl!);
    if (uri == null ||
        !const {'https', 'http'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.origin != forumBase.origin ||
        uri.userInfo.isNotEmpty ||
        uri.path != forumBase.resolve('attachment.php').path) {
      return null;
    }
    return uri;
  }

  Future<SavedAttachment?> download(
    AttachmentKey key,
    FileBlock block, {
    required Uri referer,
  }) async {
    if (_disposed || _active.containsKey(key)) return null;
    final transfer = watch(key);
    final previous = transfer.value;
    final token = _active[key] = CancelToken();
    void publishFailure(String message, {bool restricted = false}) {
      _publish(
        key,
        AttachmentTransferState(
          restricted
              ? AttachmentTransferPhase.restricted
              : AttachmentTransferPhase.failed,
          saved: previous.saved,
          errorMessage: restricted ? null : message,
          restrictedMessage: restricted ? message : null,
        ),
      );
    }

    File? part;
    Directory? staging;
    try {
      final name = sanitizeAttachmentName(block.filename);
      final target = _android ? null : await _pickSavePath(name);
      _checkCancelled(token);
      if (!_android && target == null) return null;

      _publish(
        key,
        const AttachmentTransferState(AttachmentTransferPhase.downloading),
      );
      final uri = downloadUri(block);
      if (uri == null) throw const _TransferFailure('附件链接无效，请刷新当前页');
      final response = await _request(uri, referer, token);
      final iterator = StreamIterator(response.data!.stream);
      unawaited(token.whenCancel.then((_) => iterator.cancel()));
      final contentType =
          response.headers.value(HttpHeaders.contentTypeHeader) ?? '';
      final mime = contentType.split(';').first.trim().toLowerCase();
      final contentEncoding = response.headers.value(
        HttpHeaders.contentEncodingHeader,
      );
      final total = contentEncoding == null || contentEncoding == 'identity'
          ? int.tryParse(
              response.headers.value(HttpHeaders.contentLengthHeader) ?? '',
            )
          : null;
      var received = 0;
      final preview = <int>[];
      try {
        // Subscribe before touching disk so staging failures also close the stream.
        var more = await iterator.moveNext();
        _checkCancelled(token);
        final isFile =
            response.statusCode == HttpStatus.ok &&
            mime != 'text/html' &&
            mime != 'application/xhtml+xml' &&
            (!more || !_isHtml(iterator.current.take(_previewLimit).toList()));
        if (isFile) {
          if (target == null) {
            final root = await _temporaryDirectory();
            staging = await root.createTemp('dejavu-attachment-');
          }
          final candidate = File(
            target == null
                ? p.join(staging!.path, 'download.part')
                : p.join(p.dirname(target), _linuxPartName()),
          );
          await candidate.create(exclusive: true);
          part = candidate;
        }
        final sink = await part?.open(mode: FileMode.write);
        final notifications = Stopwatch()..start();
        try {
          while (more) {
            _checkCancelled(token);
            final chunk = iterator.current;
            preview.addAll(chunk.take(_previewLimit - preview.length));
            if (sink == null && preview.length >= _previewLimit) break;
            await sink?.writeFrom(chunk);
            received += chunk.length;
            if (notifications.elapsedMilliseconds >= 80 ||
                received == chunk.length) {
              notifications.reset();
              _publish(
                key,
                AttachmentTransferState(
                  AttachmentTransferPhase.downloading,
                  receivedBytes: received,
                  totalBytes: total,
                ),
              );
            }
            more = await iterator.moveNext();
          }
          _checkCancelled(token);
          if (!isFile || _isHtml(preview)) {
            _rejectResponse(preview, response.statusCode!, mime, contentType);
          }
          if (received == 0 || (total != null && total != received)) {
            throw const _TransferFailure('下载不完整，请重试');
          }
          await sink?.flush();
        } finally {
          await sink?.close();
        }
      } finally {
        await iterator.cancel();
      }

      _checkCancelled(token);
      _publish(
        key,
        AttachmentTransferState(
          AttachmentTransferPhase.downloading,
          receivedBytes: received,
          totalBytes: total,
          committing: true,
        ),
      );
      final mimeType = mime.isEmpty ? 'application/octet-stream' : mime;
      final SavedAttachment saved;
      if (target == null) {
        final result = await _channel.invokeMapMethod<String, String>(
          'saveToDownloads',
          {'tempPath': part!.path, 'fileName': name, 'mimeType': mimeType},
        );
        saved = SavedAttachment(
          path: result!['path']!,
          uri: result['uri']!,
          fileName: result['fileName']!,
          directory: result['directory']!,
          mimeType: result['mimeType'] ?? mimeType,
        );
      } else {
        await part!.rename(target);
        saved = SavedAttachment(
          path: target,
          fileName: p.basename(target),
          directory: p.dirname(target),
          mimeType: mimeType,
        );
      }

      _publish(
        key,
        AttachmentTransferState(
          AttachmentTransferPhase.saved,
          saved: saved,
          receivedBytes: received,
          totalBytes: total,
        ),
      );
      return saved;
    } on AuthRequiredException {
      publishFailure('登录已过期，请重新登录');
      if (!_disposed) onSessionExpired?.call();
    } on _TransferFailure catch (error) {
      publishFailure(error.message, restricted: error.restricted);
    } catch (error) {
      if (token.isCancelled) {
        _publish(key, previous);
      } else {
        publishFailure(switch (error) {
          PlatformException(code: 'permission_denied') => '下载目录访问权限不足',
          IOException() || PlatformException() => '无法保存文件，请重试',
          _ => '下载失败，请重试',
        });
      }
    } finally {
      try {
        if (staging != null) {
          await staging.delete(recursive: true);
        } else if (part != null) {
          await part.delete();
        }
      } on IOException {
        // Successful rename and concurrent cleanup both leave no staging file.
      }
      _active.remove(key);
    }
    return null;
  }

  Future<Response<ResponseBody>> _request(
    Uri uri,
    Uri referer,
    CancelToken token,
  ) async {
    final cookie = await cookieHeader?.call(uri);
    final requestReferer =
        referer.scheme == uri.scheme &&
            referer.host.isNotEmpty &&
            referer.origin == uri.origin
        ? referer
        : forumBase;
    _checkCancelled(token);
    return _dio.getUri<ResponseBody>(
      uri,
      cancelToken: token,
      options: Options(
        responseType: ResponseType.stream,
        followRedirects: false,
        validateStatus: (_) => true,
        headers: {
          HttpHeaders.userAgentHeader: kDiscuzDesktopUserAgent,
          HttpHeaders.acceptEncodingHeader: 'identity',
          HttpHeaders.refererHeader: requestReferer.toString(),
          if (cookie != null && cookie.isNotEmpty)
            HttpHeaders.cookieHeader: cookie,
        },
      ),
    );
  }

  static const _previewLimit = 48 * 1024;
  static final _htmlTag = RegExp(
    r'^\s*(?:<\?xml\b[^>]*>\s*)?(?:<!--[\s\S]*?-->\s*)*<(?:!doctype\b|html\b|head\b|body\b|title\b|meta\b|script\b|form\b|div\b|p\b|table\b|br\b|h[1-6]\b)',
    caseSensitive: false,
  );

  static bool _isHtml(List<int> bytes) {
    final bom =
        bytes.length >= 3 &&
        bytes[0] == 0xef &&
        bytes[1] == 0xbb &&
        bytes[2] == 0xbf;
    final prefix = latin1.decode(bytes.skip(bom ? 3 : 0).toList());
    return _htmlTag.hasMatch(prefix);
  }

  static Never _rejectResponse(
    List<int> bytes,
    int status,
    String mime,
    String contentType,
  ) {
    if (mime.contains('html') || _isHtml(bytes)) {
      final html = contentType.toLowerCase().contains('utf-8')
          ? utf8.decode(bytes, allowMalformed: true)
          : decodeGbkResponse(bytes);
      final String? message;
      try {
        message = PageGuard.attachmentMessage(html);
      } on ChallengeRequiredException {
        throw const _TransferFailure('论坛要求在网页中完成人机校验', restricted: true);
      }
      if (message != null) {
        if (RegExp(r'无效|过期|不存在|已删除|签名|链接错误').hasMatch(message) &&
            !RegExp(r'积分|权限').hasMatch(message)) {
          throw const _TransferFailure('附件链接已失效，请刷新当前页后重试');
        }
        throw _TransferFailure(message, restricted: true);
      }
      throw const _TransferFailure('论坛返回网页，请在原帖确认下载权限', restricted: true);
    }
    throw _TransferFailure('下载请求失败（HTTP $status），请刷新当前页后重试');
  }

  static void _checkCancelled(CancelToken token) {
    if (token.isCancelled) throw token.cancelError!;
  }

  static String _linuxPartName() {
    final random = math.Random.secure();
    final suffix = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return '.dejavu-attachment-$suffix.part';
  }

  Future<String?> open(
    AttachmentKey key, {
    bool directory = false,
    bool share = false,
  }) async {
    final saved = _states[key]?.value.saved;
    if (saved == null) return '请先下载附件';
    try {
      if (_android) {
        await _channel.invokeMethod<void>(share ? 'shareFile' : 'openFile', {
          'uriOrPath': saved.uri ?? saved.path,
          'mimeType': saved.mimeType,
          'title': saved.fileName,
        });
      } else {
        if (!await File(saved.path).exists()) return _missing(key, saved);
        final result = await Process.run('xdg-open', [
          directory ? saved.directory : saved.path,
        ]);
        if (result.exitCode != 0) return '无法打开，请检查本机的默认应用';
      }
      return null;
    } on PlatformException catch (error) {
      return switch (error.code) {
        'missing_file' => _missing(key, saved),
        'no_handler' => '设备上没有可打开此类型文件的应用',
        _ => '无法打开附件',
      };
    } on ProcessException {
      return '无法打开，请检查本机的默认应用';
    }
  }

  String _missing(AttachmentKey key, SavedAttachment saved) {
    if (_states[key]?.value.saved == saved) _publish(key, idle);
    return '附件已被移动或删除，可以重新下载';
  }

  void dispose() {
    _disposed = true;
    for (final token in _active.values) {
      token.cancel();
    }
    if (_ownsDio) _dio.close(force: true);
    for (final state in _states.values) {
      state.dispose();
    }
    _states.clear();
  }
}

final class _TransferFailure implements Exception {
  const _TransferFailure(this.message, {this.restricted = false});
  final String message;
  final bool restricted;
}

Future<String?> _nativeSavePath(String name) async =>
    (await getSaveLocation(suggestedName: name))?.path;

String sanitizeAttachmentName(String raw) {
  var name = raw
      .replaceAll(
        RegExp(r'[/\\\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]'),
        '_',
      )
      .replaceAll(RegExp(r'\.{2,}'), '_')
      .trim()
      .replaceAll(RegExp(r'^\.+|\.+$'), '');
  if (name.isEmpty) return 'attachment';
  // Bound UTF-8 length and leave room for the staging and numeric suffixes.
  final ext = p.extension(name);
  final suffix = utf8.encode(ext).length <= 24 ? ext : '';
  if (utf8.encode(name).length > 210) {
    final stem = suffix.isEmpty
        ? name
        : name.substring(0, name.length - suffix.length);
    final shortened = StringBuffer();
    var remaining = 210 - utf8.encode(suffix).length;
    for (final rune in stem.runes) {
      final character = String.fromCharCode(rune);
      remaining -= utf8.encode(character).length;
      if (remaining < 0) break;
      shortened.write(character);
    }
    name = '$shortened$suffix';
  }
  return name;
}
