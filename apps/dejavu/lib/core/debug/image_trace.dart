import 'dart:async';
import 'dart:collection';

import 'package:forum_core/forum_core.dart' show forumImageKey;

import 'image_attempt.dart';

export 'image_attempt.dart';

/// Shared transfers have one record, including both attempts on a retry.
/// Only a fixed CDN host, a short image key and a forum tid leave the store.
final class ImageTrace {
  ImageTrace._(
    this._notify,
    this.thumbnail,
    this.key,
    this.host,
    this.threadId,
    this.network,
  );

  final void Function() _notify;
  final bool thumbnail;
  final String key, host;
  final int? threadId;
  final ImageNetwork network;
  final timestamp = DateTime.now().toUtc();
  final _clock = Stopwatch()..start();
  final _times = <ImageStage, int>{};
  int _since = 0;
  ImageStage stage = ImageStage.queue;
  ImageResult? result;
  int? status, expectedBytes;
  int bytes = 0, joined = 0, redirects = 0;
  String? retryReason, failure;
  int? frameMs;
  int? _completed;
  final attempts = <ImageAttempt>[];
  ImageAttempt? get currentAttempt => attempts.lastOrNull;

  int get totalReceivedBytes => attempts.fold(0, (sum, a) => sum + a.bytes);
  bool? get samePeerOnRetry {
    if (attempts.length < 2) return null;
    final first = attempts.first.timing.peerId;
    final last = attempts.last.timing.peerId;
    return first == null || last == null ? null : first == last;
  }

  bool? get sameCdnPopOnRetry {
    if (attempts.length < 2) return null;
    final first = attempts.first.timing.cdnPop;
    final last = attempts.last.timing.cdnPop;
    return first == null || last == null ? null : first == last;
  }

  bool? get sameStrongEtagOnRetry => attempts.length < 2
      ? null
      : attempts.last.timing.sameStrongEtagAs(attempts.first.timing);

  String get retrySummary => [
    if (sameCdnPopOnRetry case final same?)
      same
          ? 'CDN 机房代码不变（${attempts.first.timing.cdnPop}）'
          : 'CDN 机房代码 ${attempts.first.timing.cdnPop} → ${attempts.last.timing.cdnPop}',
    if (samePeerOnRetry case final same?) same ? '相同对端地址' : '不同对端地址',
    if (sameStrongEtagOnRetry case final same?)
      same ? '强 ETag 一致' : '强 ETag 变化',
    if (attempts.length > 1) '累计接收 $totalReceivedBytes B',
  ].join(' · ');

  int get elapsedMs => _completed ?? _clock.elapsedMilliseconds;
  bool get slow => elapsedMs >= 1000 && result != ImageResult.cancelled;
  bool get abnormal => failure != null || retryReason != null;
  String get kind => thumbnail ? '缩略图' : '原图';
  String get outcome => switch (result) {
    null => stage.label,
    ImageResult.cached => '缓存命中',
    ImageResult.ready => retryReason == null ? '成功' : '重试成功',
    ImageResult.failed => '失败',
    ImageResult.cancelled => '取消',
  };

  int duration(ImageStage step) =>
      (_times[step] ?? 0) +
      (stage == step && result == null ? elapsedMs - _since : 0);

  void enter(ImageStage next) {
    final now = elapsedMs;
    _times[stage] = (_times[stage] ?? 0) + now - _since;
    _since = now;
    stage = next;
    if (next != ImageStage.headers) currentAttempt?.enter(next);
    _notify();
  }

  void finish(ImageResult value, {String? reason}) {
    _completed = elapsedMs;
    _times[stage] = duration(stage);
    result = value;
    failure = reason;
    _notify();
  }

  void readerFrame({required bool decoded}) {
    if (frameMs != null || _completed == null) return;
    frameMs = _clock.elapsedMilliseconds - _completed!;
    _clock.stop();
    if (!decoded) {
      result = ImageResult.failed;
      failure = '正文图片解码失败';
    }
    _notify();
  }

  String get summary =>
      '$kind $key · $host · $outcome · $elapsedMs ms'
      '${attempts.length == 1 && currentAttempt?.timing.cdnSummary != null ? " · ${currentAttempt!.timing.cdnSummary}" : ""}'
      '${status == null ? "" : " · HTTP $status"}'
      '${failure == null ? "" : " · $failure"}'
      '${retryReason == null ? "" : " · 首次$retryReason"}'
      ' · ${network.label} · 排队 ${duration(ImageStage.queue)} ms'
      ' · 等响应 ${duration(ImageStage.headers)} ms · 收图 ${duration(ImageStage.body)} ms'
      ' · $bytes B · 校验 ${duration(ImageStage.verify)} ms · 入库 ${duration(ImageStage.publish)} ms'
      '${frameMs == null ? "" : " · 就绪至正文首帧 $frameMs ms"}'
      '${attempts.length > 1 ? "\n  ${attempts.map((a) => a.summary).join(" → ")}" : ""}';

  Map<String, Object?> toJson() => {
    'time': timestamp.toIso8601String(),
    'threadId': ?threadId,
    'key': key,
    'kind': kind,
    'host': host,
    'network': network.name,
    'result': result?.name ?? 'pending',
    'stage': stage.name,
    'status': ?status,
    'receivedBytes': bytes,
    'expectedBytes': ?expectedBytes,
    'elapsedMs': elapsedMs,
    'stagesMs': {
      for (final step in ImageStage.values) step.name: duration(step),
    },
    'readerFrameAfterReadyMs': ?frameMs,
    'redirects': redirects,
    'joined': joined,
    if (attempts.isNotEmpty) ...{
      'attempts': [for (final a in attempts) a.toJson()],
      'totalReceivedBytes': totalReceivedBytes,
      'samePeerOnRetry': ?samePeerOnRetry,
      'sameCdnPopOnRetry': ?sameCdnPopOnRetry,
      'sameStrongEtagOnRetry': ?sameStrongEtagOnRetry,
    },
    'retryReason': ?retryReason,
    'failure': ?failure,
  };
}

/// Separate from the HTTP ring so a photo-heavy thread cannot evict its GET.
/// Byte counters are sampled by the panel, never broadcast per packet.
final class ImageTraceLog {
  final _rows = ListQueue<ImageTrace>(100);
  final _changes = StreamController<void>.broadcast();
  Stream<void> get changes => _changes.stream;
  int get length => _rows.length;
  Iterable<ImageTrace> get recent => _rows.toList().reversed;
  ImageNetwork Function()? network;
  bool _recording = true;
  set recording(bool enabled) {
    _recording = enabled;
    if (!enabled) _rows.removeWhere((row) => row.result == null);
    _notify();
  }

  void _notify() {
    if (_changes.hasListener) _changes.add(null);
  }

  void clear() {
    _rows.clear();
    _notify();
  }

  void readerFrame(ImageTrace trace, {required bool decoded}) {
    if (_recording) trace.readerFrame(decoded: decoded);
  }

  static final _cdn = RegExp(r'^(?:www|img[0-9]{1,3})\.4d4y\.com$');

  ImageTrace? begin({
    required String fullUrl,
    required String host,
    required bool thumbnail,
    Uri? referer,
  }) {
    if (!_recording) return null;
    final tid =
        referer?.host == 'www.4d4y.com' &&
            referer?.path == '/forum/viewthread.php'
        ? int.tryParse(referer!.queryParameters['tid'] ?? '')
        : null;
    final row = ImageTrace._(
      _notify,
      thumbnail,
      forumImageKey(fullUrl).substring(0, 8),
      _cdn.hasMatch(host) ? host : '其他来源',
      tid,
      network?.call() ?? ImageNetwork.unknown,
    );
    if (_rows.length == 100) _rows.removeFirst();
    _rows.add(row);
    _notify();
    return row;
  }
}
