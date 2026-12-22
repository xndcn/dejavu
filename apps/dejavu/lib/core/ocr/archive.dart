import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'package:forum_store/forum_store.dart';

import 'document.dart';

LocalImageTextRow encodeArchive(
  OcrDocument doc,
  String siteId,
  String hash,
  String model,
  String revision,
  int time,
) {
  final original = doc.originalText;
  final corrected = doc.corrected ? doc.text : null;
  return LocalImageTextRow(
    siteId: siteId,
    imageHash: hash,
    model: model,
    revision: revision,
    originalText: original,
    correctedText: corrected,
    ocrText: corrected ?? original,
    metadataJson: jsonEncode(doc.metadata),
    updatedAtMs: time,
  );
}

Future<LocalImageTextRow> prepareArchive(
  OcrDocument doc,
  String siteId,
  String hash,
  String model,
) async {
  final now = DateTime.now().microsecondsSinceEpoch;
  return encodeArchive(doc, siteId, hash, model, '$hash:$now', now ~/ 1000);
}

OcrDocument decodeArchive(LocalImageTextRow row) => OcrDocument.fromMetadata(
  jsonDecode(row.metadataJson) as Map<String, dynamic>,
  row.originalText,
  row.correctedText,
);

Future<OcrDocument?> readArchive(LocalImageTextRow row) async {
  try {
    if (!row.revision.startsWith('${row.imageHash}:')) return null;
    return decodeArchive(row);
  } catch (_) {
    // An unreadable layout will be reconstructed from the original pixels.
    return null;
  }
}

/// Long-lived isolate for image digests. Spawning a fresh isolate for every
/// image costs more than hashing small forum images and leaves two isolate
/// churns per OCR run once archive encoding is synchronous.
class ImageDigestWorker {
  Isolate? _isolate;
  ReceivePort? _events;
  ReceivePort? _errors;
  SendPort? _commands;
  Future<void>? _starting;
  final _pending = <int, Completer<String>>{};
  int _nextId = 1;
  bool _closed = false;

  Future<String> digest(Uint8List bytes) async {
    if (_closed) throw StateError('摘要工作线程已关闭');
    await _ensureStarted();
    final id = _nextId++;
    final completer = Completer<String>();
    _pending[id] = completer;
    _commands!.send(<String, Object?>{
      'id': id,
      'bytes': TransferableTypedData.fromList([bytes]),
    });
    return completer.future;
  }

  Future<void> _ensureStarted() {
    if (_commands != null) return Future<void>.value();
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  Future<void> _start() async {
    final events = ReceivePort();
    final errors = ReceivePort();
    _events = events;
    _errors = errors;
    final ready = Completer<void>();
    events.listen((dynamic message) {
      if (message is! Map) return;
      if (message['type'] == 'ready') {
        _commands = message['port'] as SendPort;
        if (!ready.isCompleted) ready.complete();
        return;
      }
      final id = message['id'];
      if (id is! int) return;
      final completer = _pending.remove(id);
      if (completer == null || completer.isCompleted) return;
      if (message['digest'] case final String digest) {
        completer.complete(digest);
      } else {
        completer.completeError(
          StateError(message['error']?.toString() ?? '摘要失败'),
        );
      }
    });
    errors.listen((dynamic event) {
      _failPending(StateError('摘要工作线程异常：$event'));
      _reset();
      if (!ready.isCompleted) {
        ready.completeError(StateError('摘要工作线程异常：$event'));
      }
    });
    try {
      _isolate = await Isolate.spawn(
        _digestWorkerMain,
        events.sendPort,
        onError: errors.sendPort,
        debugName: 'dejavu-image-digest',
      );
      await ready.future;
    } catch (error) {
      _failPending(error);
      _reset();
      rethrow;
    }
  }

  void _failPending(Object error) {
    for (final completer in _pending.values) {
      if (!completer.isCompleted) completer.completeError(error);
    }
    _pending.clear();
  }

  void _reset() {
    final isolate = _isolate;
    _isolate = null;
    _commands = null;
    final events = _events;
    _events = null;
    final errors = _errors;
    _errors = null;
    events?.close();
    errors?.close();
    isolate?.kill(priority: Isolate.immediate);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _commands?.send({'type': 'shutdown'});
    _failPending(StateError('摘要工作线程已关闭'));
    _reset();
  }
}

Future<void> _digestWorkerMain(SendPort events) async {
  final commands = ReceivePort();
  events.send({'type': 'ready', 'port': commands.sendPort});
  await for (final message in commands) {
    if (message is! Map) continue;
    if (message['type'] == 'shutdown') {
      commands.close();
      break;
    }
    final id = message['id'];
    if (id is! int) continue;
    try {
      final bytes = (message['bytes'] as TransferableTypedData)
          .materialize()
          .asUint8List();
      events.send({'id': id, 'digest': sha256.convert(bytes).toString()});
    } catch (error) {
      events.send({'id': id, 'error': error.toString()});
    }
  }
}
