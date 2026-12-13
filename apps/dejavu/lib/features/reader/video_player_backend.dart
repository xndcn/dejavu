import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:fvp/fvp.dart' as fvp;
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

/// Immutable snapshot of an in-app video playback session.
@immutable
final class VideoPlaybackSnapshot {
  const VideoPlaybackSnapshot({
    this.initialized = false,
    this.playing = false,
    this.buffering = false,
    this.completed = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.bufferedEnd = Duration.zero,
    this.downloadBytesPerSecond,
    this.loadingStageLabel,
    this.loadingProgress,
    this.aspectRatio = 16 / 9,
    this.volume = 1.0,
    this.playbackSpeed = 1.0,
    this.errorMessage,
  });

  final bool initialized;
  final bool playing;
  final bool buffering;
  final bool completed;
  final Duration position;
  final Duration duration;

  /// Furthest contiguous buffered timestamp ahead of [position].
  final Duration bufferedEnd;

  /// Estimated stream receive throughput in bytes/sec while buffering, or null
  /// when steady / unknown.
  final double? downloadBytesPerSecond;

  /// Human-readable loading stage while resolving stream / opening decoder /
  /// pre-buffering first frames (e.g. `解析视频流`, `连接播放器`, `缓冲首帧`).
  final String? loadingStageLabel;

  /// Optional deterministic loading progress in `[0.0, 1.0]` when the current
  /// phase has a real measurable fraction (e.g. startup pre-buffer ratio or
  /// stream resolution steps); null renders an indeterminate indicator.
  final double? loadingProgress;

  final double aspectRatio;
  final double volume;
  final double playbackSpeed;
  final String? errorMessage;

  bool get isMuted => volume <= 0.001;
  bool get hasError => errorMessage != null && errorMessage!.isNotEmpty;

  /// Buffered fraction in `[0.0, 1.0]` relative to [duration].
  double get bufferedFraction {
    final totalMs = duration.inMilliseconds;
    if (totalMs <= 0) return 0;
    return (bufferedEnd.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  /// Buffered lead ahead of current playback [position].
  Duration get bufferedAhead {
    final diff = bufferedEnd - position;
    return diff.isNegative ? Duration.zero : diff;
  }

  VideoPlaybackSnapshot copyWith({
    bool? initialized,
    bool? playing,
    bool? buffering,
    bool? completed,
    Duration? position,
    Duration? duration,
    Duration? bufferedEnd,
    double? downloadBytesPerSecond,
    bool clearDownloadSpeed = false,
    String? loadingStageLabel,
    bool clearLoadingStage = false,
    double? loadingProgress,
    bool clearLoadingProgress = false,
    double? aspectRatio,
    double? volume,
    double? playbackSpeed,
    String? errorMessage,
    bool clearError = false,
  }) => VideoPlaybackSnapshot(
    initialized: initialized ?? this.initialized,
    playing: playing ?? this.playing,
    buffering: buffering ?? this.buffering,
    completed: completed ?? this.completed,
    position: position ?? this.position,
    duration: duration ?? this.duration,
    bufferedEnd: bufferedEnd ?? this.bufferedEnd,
    downloadBytesPerSecond: clearDownloadSpeed
        ? null
        : (downloadBytesPerSecond ?? this.downloadBytesPerSecond),
    loadingStageLabel: clearLoadingStage
        ? null
        : (loadingStageLabel ?? this.loadingStageLabel),
    loadingProgress: clearLoadingProgress
        ? null
        : (loadingProgress ?? this.loadingProgress),
    aspectRatio: aspectRatio ?? this.aspectRatio,
    volume: volume ?? this.volume,
    playbackSpeed: playbackSpeed ?? this.playbackSpeed,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
  );
}

/// Formats bytes/sec throughput cleanly as `KB/s` or `MB/s`.
String formatTransferSpeed(double? bytesPerSecond) {
  if (bytesPerSecond == null ||
      !bytesPerSecond.isFinite ||
      bytesPerSecond < 1024) {
    return '';
  }
  final kb = bytesPerSecond / 1024.0;
  if (kb < 1024) {
    return '${kb.round()} KB/s';
  }
  final mb = kb / 1024.0;
  return '${mb.toStringAsFixed(mb >= 10 ? 0 : 1)} MB/s';
}

/// Abstract playback session so production uses `video_player` + `fvp` (libmdk)
/// across Android & Linux while widget tests inject deterministic fake players.
abstract class EditorialVideoSession {
  ValueListenable<VideoPlaybackSnapshot> get state;

  Widget buildVideoSurface(BuildContext context);

  Future<void> initialize();
  Future<void> play();
  Future<void> pause();
  Future<void> seekTo(Duration position);
  Future<void> setVolume(double volume);
  Future<void> setPlaybackSpeed(double speed);
  Future<void> dispose();
}

/// Factory creating an [EditorialVideoSession] for one stream URL + headers.
typedef EditorialVideoSessionFactory =
    EditorialVideoSession Function(
      Uri streamUri,
      Map<String, String> httpHeaders,
    );

/// Registers `fvp` (libmdk) as the `video_player` backend on Linux & Android
/// once at app startup. Safe to call in tests or unsupported environments.
///
/// Deliberately leaves `lowLatency` at default `0` (buffered VOD mode) instead
/// of `+nobuffer` / `min: 0` so HTTP MP4 streams build a smooth initial buffer
/// and avoid stuttering during the first few seconds of playback.
void registerEditorialVideoPlayerBackend() {
  if (kIsWeb) return;
  try {
    if (Platform.isLinux || Platform.isAndroid) {
      fvp.registerWith(
        options: const <String, Object>{
          'platforms': <String>['linux', 'android'],
          'fastSeek': true,
          'player': <String, String>{
            'buffer': '1500+4000',
            'demux.buffer.ranges': '4',
            'avio.reconnect': '1',
            'avio.reconnect_streamed': '1',
            'avio.reconnect_delay_max': '4',
          },
        },
      );
    }
  } catch (_) {
    // Keep startup resilient if platform channels are unavailable (e.g. unit test).
  }
}

/// Deferred wrapper session that mounts immediately into the player UI upon
/// tapping Play so stream resolution, backup CDN fallback, decoder init, and
/// initial buffering all happen inside ONE unified loading surface (eliminating
/// the jarring double-spinner between poster card and player).
final class DeferredEditorialVideoSession extends EditorialVideoSession {
  DeferredEditorialVideoSession({
    required double initialAspectRatio,
    String initialStageLabel = '解析视频流',
    double? initialProgress,
  }) : _state = ValueNotifier<VideoPlaybackSnapshot>(
         VideoPlaybackSnapshot(
           buffering: true,
           loadingStageLabel: initialStageLabel,
           loadingProgress: initialProgress,
           aspectRatio: initialAspectRatio,
         ),
       );
  final ValueNotifier<VideoPlaybackSnapshot> _state;
  EditorialVideoSession? _inner;
  bool _disposed = false;

  @override
  ValueListenable<VideoPlaybackSnapshot> get state => _state;

  bool get isDisposed => _disposed;

  /// Updates deterministic loading phase while resolving or connecting stream.
  void reportStage(String label, {double? progress}) {
    if (_disposed || _inner != null) return;
    _state.value = _state.value.copyWith(
      buffering: true,
      loadingStageLabel: label,
      loadingProgress: progress,
      clearLoadingProgress: progress == null,
      clearError: true,
    );
  }

  /// Reports a terminal resolution/playback error inside the player surface.
  void reportError(String message) {
    if (_disposed) return;
    _state.value = _state.value.copyWith(
      buffering: false,
      playing: false,
      clearLoadingStage: true,
      clearLoadingProgress: true,
      errorMessage: message,
    );
  }

  /// Attaches the real playback session and forwards all subsequent state updates.
  void attach(EditorialVideoSession inner) {
    if (_disposed) {
      unawaited(inner.dispose());
      return;
    }
    final prev = _inner;
    if (prev != null) {
      prev.state.removeListener(_onInnerChanged);
      unawaited(prev.dispose());
    }
    _inner = inner;
    inner.state.addListener(_onInnerChanged);
    _onInnerChanged();
  }

  void _onInnerChanged() {
    if (_disposed) return;
    final inner = _inner;
    if (inner == null) return;
    final s = inner.state.value;
    // While inner is initializing before first frame, keep indeterminate stage hint.
    if (!s.initialized && !s.hasError && s.loadingStageLabel == null) {
      _state.value = s.copyWith(
        buffering: true,
        loadingStageLabel: '连接视频流',
        clearLoadingProgress: s.loadingProgress == null,
      );
      return;
    }
    _state.value = s;
  }

  @override
  Widget buildVideoSurface(BuildContext context) {
    final inner = _inner;
    if (inner == null) return const SizedBox.expand();
    return inner.buildVideoSurface(context);
  }

  @override
  Future<void> initialize() async => _inner?.initialize();

  @override
  Future<void> play() async => _inner?.play();

  @override
  Future<void> pause() async => _inner?.pause();

  @override
  Future<void> seekTo(Duration position) async => _inner?.seekTo(position);

  @override
  Future<void> setVolume(double volume) async => _inner?.setVolume(volume);

  @override
  Future<void> setPlaybackSpeed(double speed) async =>
      _inner?.setPlaybackSpeed(speed);

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final inner = _inner;
    _inner = null;
    if (inner != null) {
      inner.state.removeListener(_onInnerChanged);
      await inner.dispose();
    }
    _state.dispose();
  }
}

/// Production [EditorialVideoSession] backed by Flutter's [VideoPlayerController]
/// (routed through `fvp` / libmdk on Linux and Android).
final class VideoPlayerEditorialSession extends EditorialVideoSession {
  VideoPlayerEditorialSession(Uri streamUri, Map<String, String> httpHeaders)
    : _controller = VideoPlayerController.networkUrl(
        streamUri,
        httpHeaders: httpHeaders,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: false),
      ) {
    _controller.addListener(_syncFromController);
  }

  final VideoPlayerController _controller;
  final ValueNotifier<VideoPlaybackSnapshot> _state =
      ValueNotifier<VideoPlaybackSnapshot>(
        const VideoPlaybackSnapshot(
          buffering: true,
          loadingStageLabel: '连接视频流',
        ),
      );
  bool _disposed = false;
  int _mediaBitRateBps = 0;
  DateTime? _lastSampleAt;
  Duration? _lastBufferedEnd;
  double? _smoothedBps;

  @override
  ValueListenable<VideoPlaybackSnapshot> get state => _state;
  Duration _computeBufferedEnd(VideoPlayerValue v) {
    if (v.buffered.isEmpty) return v.position;
    // Find the contiguous buffered range covering v.position (allowing a
    // small 500ms tolerance for decoder timestamp jitter) so stale ranges
    // ahead of a gap after seeking back are never mistaken for buffered lead.
    final sorted = List<DurationRange>.of(v.buffered)
      ..sort((a, b) => a.start.compareTo(b.start));
    const tolerance = Duration(milliseconds: 500);
    var contiguousEnd = v.position;
    var matched = false;
    for (final range in sorted) {
      if (!matched) {
        if (range.start <= v.position + tolerance && range.end >= v.position) {
          matched = true;
          if (range.end > contiguousEnd) contiguousEnd = range.end;
        }
      } else if (range.start <= contiguousEnd + tolerance) {
        if (range.end > contiguousEnd) contiguousEnd = range.end;
      } else {
        break;
      }
    }
    if (v.duration > Duration.zero && contiguousEnd > v.duration) {
      return v.duration;
    }
    return contiguousEnd;
  }

  void _refreshBitRateIfNeeded() {
    if (_mediaBitRateBps > 0 || !_controller.value.isInitialized) return;
    try {
      final info = _controller.getMediaInfo();
      if (info != null && info.bitRate > 0) {
        _mediaBitRateBps = info.bitRate;
      }
    } catch (_) {
      // Leave bitrate unknown (0) rather than fabricating speed from a guess.
    }
  }

  double? _updateEstimatedSpeed(Duration bufferedEnd, bool isBuffering) {
    final now = DateTime.now();
    final prevAt = _lastSampleAt;
    final prevEnd = _lastBufferedEnd;
    if (prevAt != null && prevEnd != null) {
      final dtMs = now.difference(prevAt).inMilliseconds;
      if (dtMs >= 350) {
        final deltaBufMs = bufferedEnd.inMilliseconds - prevEnd.inMilliseconds;
        // Require a real container/stream bitrate from libmdk and ignore
        // discontinuous jumps (> 15s of buffer in one sample window, e.g. seek).
        if (deltaBufMs > 0 && deltaBufMs <= 15000 && _mediaBitRateBps > 0) {
          final bytesDelta = (deltaBufMs / 1000.0) * (_mediaBitRateBps / 8.0);
          final instBps = bytesDelta / (dtMs / 1000.0);
          _smoothedBps = _smoothedBps == null
              ? instBps
              : (_smoothedBps! * 0.65 + instBps * 0.35);
        } else if (!isBuffering && dtMs > 1500) {
          _smoothedBps = null;
        }
        _lastSampleAt = now;
        _lastBufferedEnd = bufferedEnd;
      }
    } else {
      _lastSampleAt = now;
      _lastBufferedEnd = bufferedEnd;
    }
    return _smoothedBps;
  }

  void _syncFromController() {
    if (_disposed) return;
    final v = _controller.value;
    _refreshBitRateIfNeeded();
    final bufferedEnd = _computeBufferedEnd(v);
    final speedBps = _updateEstimatedSpeed(bufferedEnd, v.isBuffering);
    final ratio =
        v.isInitialized && v.aspectRatio > 0.1 && v.aspectRatio.isFinite
        ? v.aspectRatio
        : _state.value.aspectRatio;
    // Only report a deterministic loading progress when real pre-buffer
    // progress ahead of the playhead is measurable; indeterminate phases
    // (stream handshake / decoder open) leave loadingProgress null so UI
    // renders an honest spinner without fabricated percentages.
    double? loadingProgress;
    String? loadingStage;
    if (!v.isInitialized) {
      loadingStage = '连接视频流';
    } else if (v.isBuffering) {
      loadingStage = '缓冲中';
      final aheadMs = (bufferedEnd - v.position).inMilliseconds;
      if (aheadMs > 0) {
        loadingProgress = (aheadMs / 1500.0).clamp(0.05, 0.99);
      }
    }
    final next = VideoPlaybackSnapshot(
      initialized: v.isInitialized,
      playing: v.isPlaying,
      buffering: v.isBuffering,
      completed: v.isCompleted,
      position: v.position,
      duration: v.duration,
      bufferedEnd: bufferedEnd,
      downloadBytesPerSecond: speedBps,
      loadingStageLabel: loadingStage,
      loadingProgress: loadingProgress,
      aspectRatio: ratio,
      volume: v.volume,
      playbackSpeed: v.playbackSpeed,
      errorMessage: v.hasError ? (v.errorDescription ?? '视频解码失败') : null,
    );
    final prev = _state.value;
    final prevSpeedLabel = formatTransferSpeed(prev.downloadBytesPerSecond);
    final nextSpeedLabel = formatTransferSpeed(next.downloadBytesPerSecond);
    final prevProgPct = prev.loadingProgress == null
        ? -1
        : (prev.loadingProgress! * 100).round();
    final nextProgPct = next.loadingProgress == null
        ? -1
        : (next.loadingProgress! * 100).round();
    if (prev.initialized == next.initialized &&
        prev.playing == next.playing &&
        prev.buffering == next.buffering &&
        prev.completed == next.completed &&
        prev.position.inSeconds == next.position.inSeconds &&
        prev.duration.inSeconds == next.duration.inSeconds &&
        prev.bufferedEnd.inSeconds == next.bufferedEnd.inSeconds &&
        prevSpeedLabel == nextSpeedLabel &&
        prev.loadingStageLabel == next.loadingStageLabel &&
        prevProgPct == nextProgPct &&
        (prev.aspectRatio - next.aspectRatio).abs() < 0.005 &&
        (prev.volume - next.volume).abs() < 0.01 &&
        prev.playbackSpeed == next.playbackSpeed &&
        prev.errorMessage == next.errorMessage) {
      return;
    }
    _state.value = next;
  }

  @override
  Widget buildVideoSurface(BuildContext context) {
    final v = _controller.value;
    if (!v.isInitialized) {
      return const SizedBox.expand();
    }
    return RepaintBoundary(
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: v.size.width > 0 ? v.size.width : 1280,
          height: v.size.height > 0 ? v.size.height : 720,
          child: VideoPlayer(_controller),
        ),
      ),
    );
  }

  @override
  Future<void> initialize() async {
    if (_disposed) return;
    try {
      await _controller.initialize();
      _refreshBitRateIfNeeded();
      _syncFromController();
    } catch (e) {
      if (!_disposed) {
        _state.value = _state.value.copyWith(errorMessage: '$e');
      }
      rethrow;
    }
  }

  @override
  Future<void> play() async {
    if (_disposed) return;
    await _controller.play();
  }

  @override
  Future<void> pause() async {
    if (_disposed) return;
    await _controller.pause();
  }

  @override
  Future<void> seekTo(Duration position) async {
    if (_disposed) return;
    _lastSampleAt = null;
    _lastBufferedEnd = null;
    _smoothedBps = null;
    await _controller.seekTo(position);
  }

  @override
  Future<void> setVolume(double volume) async {
    if (_disposed) return;
    await _controller.setVolume(volume.clamp(0.0, 1.0));
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    if (_disposed) return;
    await _controller.setPlaybackSpeed(speed);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _controller.removeListener(_syncFromController);
    await _controller.dispose();
    _state.dispose();
  }
}

/// Thread-wide single-player coordinator so only one inline video plays at a
/// time across floors and scrolling/leaving a thread stops playback cleanly.
final class ReaderVideoPlaybackCoordinator extends ChangeNotifier {
  String? _activeKey;
  EditorialVideoSession? _activeSession;
  String? _fullscreenKey;

  String? get activeKey => _activeKey;
  EditorialVideoSession? get activeSession => _activeSession;
  String? get fullscreenKey => _fullscreenKey;
  bool get hasFullscreen => _fullscreenKey != null;

  bool isActive(String key) => _activeKey == key;

  Future<void> activate(String key, EditorialVideoSession session) async {
    final previous = _activeSession;
    if (identical(previous, session) && _activeKey == key) return;
    _activeKey = key;
    _activeSession = session;
    notifyListeners();
    if (previous != null) {
      unawaited(previous.dispose());
    }
  }

  Future<void> stop([String? onlyKey]) async {
    if (onlyKey != null && _activeKey != onlyKey) return;
    final previous = _activeSession;
    if (previous == null && _activeKey == null && _fullscreenKey == null) {
      return;
    }
    _activeKey = null;
    _activeSession = null;
    _fullscreenKey = null;
    notifyListeners();
    if (previous != null) {
      await previous.dispose();
    }
  }

  void setFullscreenKey(String? key) {
    if (_fullscreenKey == key) return;
    _fullscreenKey = key;
    notifyListeners();
  }

  @override
  void dispose() {
    final session = _activeSession;
    _activeSession = null;
    _activeKey = null;
    _fullscreenKey = null;
    if (session != null) {
      unawaited(session.dispose());
    }
    super.dispose();
  }
}
