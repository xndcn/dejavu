import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Platform payload describing the current background AI execution state for
/// Android's `AiRunForegroundService` (`foregroundServiceType="dataSync"`).
@immutable
final class AiBackgroundProgressPayload {
  const AiBackgroundProgressPayload({
    required this.taskId,
    required this.title,
    required this.detail,
    required this.activeCount,
    this.completedSteps = 0,
    this.totalSteps = 0,
    this.elapsedSeconds = 0,
    this.indeterminate = true,
  });

  final String taskId;
  final String title;
  final String detail;
  final int activeCount;
  final int completedSteps;
  final int totalSteps;
  final int elapsedSeconds;
  final bool indeterminate;

  Map<String, Object?> toMap() => <String, Object?>{
    'taskId': taskId,
    'title': title,
    'detail': detail,
    'activeCount': activeCount,
    'completedSteps': completedSteps,
    'totalSteps': totalSteps,
    'elapsedSeconds': elapsedSeconds,
    'indeterminate': indeterminate,
  };
}

/// Platform payload for a dismissible completion notification shown only when
/// an AI task finishes while the app is backgrounded.
@immutable
final class AiBackgroundCompletionPayload {
  const AiBackgroundCompletionPayload({
    required this.taskId,
    required this.title,
    required this.summary,
  });

  final String taskId;
  final String title;
  final String summary;

  Map<String, Object?> toMap() => <String, Object?>{
    'taskId': taskId,
    'title': title,
    'summary': summary,
  };
}

/// Abstract platform bridge so Android foreground-service keep-alive and
/// notifications can be unit-tested deterministically without platform channels.
abstract interface class AiBackgroundBridge {
  bool get isSupported;

  void setCallbacks({
    void Function(String taskId)? onStopRequested,
    void Function(String taskId)? onNotificationTapped,
    void Function()? onServiceTimedOut,
  });

  Future<bool> requestNotificationPermission();

  Future<void> enterBackgroundKeepAlive(AiBackgroundProgressPayload payload);

  Future<void> updateProgress(AiBackgroundProgressPayload payload);

  Future<void> leaveBackgroundKeepAlive();

  Future<void> notifyCompleted(AiBackgroundCompletionPayload payload);

  void dispose();
}

/// Production implementation backed by Android `dejavu/ai_background`
/// MethodChannel; safe no-op on Linux/macOS/Windows/Web.
final class PlatformAiBackgroundBridge implements AiBackgroundBridge {
  PlatformAiBackgroundBridge({
    bool? android,
    MethodChannel channel = const MethodChannel('dejavu/ai_background'),
  }) : _android = android ?? (!kIsWeb && Platform.isAndroid),
       _channel = channel {
    if (_android) {
      _channel.setMethodCallHandler(_handleNativeCall);
    }
  }

  final bool _android;
  final MethodChannel _channel;
  void Function(String taskId)? _onStopRequested;
  void Function(String taskId)? _onNotificationTapped;
  void Function()? _onServiceTimedOut;

  @override
  bool get isSupported => _android;

  @override
  void setCallbacks({
    void Function(String taskId)? onStopRequested,
    void Function(String taskId)? onNotificationTapped,
    void Function()? onServiceTimedOut,
  }) {
    _onStopRequested = onStopRequested;
    _onNotificationTapped = onNotificationTapped;
    _onServiceTimedOut = onServiceTimedOut;
    if (_android) {
      unawaited(_drainPendingNativeEvents());
    }
  }

  Future<void> _drainPendingNativeEvents() async {
    try {
      final pendingTaskId = await _channel.invokeMethod<String>(
        'consumePendingNotificationTaskId',
      );
      if (pendingTaskId != null && pendingTaskId.isNotEmpty) {
        _onNotificationTapped?.call(pendingTaskId);
      }
    } catch (_) {
      // Ignore if running under headless tests without native handler.
    }
  }

  Future<Object?> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'onStopRequested':
        final taskId = call.arguments?.toString() ?? '';
        _onStopRequested?.call(taskId);
      case 'onNotificationTapped':
        final taskId = call.arguments?.toString() ?? '';
        if (taskId.isNotEmpty) {
          _onNotificationTapped?.call(taskId);
        }
      case 'onServiceTimedOut':
        _onServiceTimedOut?.call();
    }
    return null;
  }

  @override
  Future<bool> requestNotificationPermission() async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'requestNotificationPermission',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> enterBackgroundKeepAlive(
    AiBackgroundProgressPayload payload,
  ) async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>(
        'enterBackgroundKeepAlive',
        payload.toMap(),
      );
    } catch (_) {}
  }

  @override
  Future<void> updateProgress(AiBackgroundProgressPayload payload) async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>('updateProgress', payload.toMap());
    } catch (_) {}
  }

  @override
  Future<void> leaveBackgroundKeepAlive() async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>('leaveBackgroundKeepAlive');
    } catch (_) {}
  }

  @override
  Future<void> notifyCompleted(AiBackgroundCompletionPayload payload) async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>('notifyCompleted', payload.toMap());
    } catch (_) {}
  }

  @override
  void dispose() {
    if (_android) {
      _channel.setMethodCallHandler(null);
    }
  }
}

/// Safe no-op implementation for tests or non-Android environments.
final class NoopAiBackgroundBridge implements AiBackgroundBridge {
  @override
  bool get isSupported => false;

  @override
  void setCallbacks({
    void Function(String taskId)? onStopRequested,
    void Function(String taskId)? onNotificationTapped,
    void Function()? onServiceTimedOut,
  }) {}

  @override
  Future<bool> requestNotificationPermission() async => false;

  @override
  Future<void> enterBackgroundKeepAlive(
    AiBackgroundProgressPayload payload,
  ) async {}

  @override
  Future<void> updateProgress(AiBackgroundProgressPayload payload) async {}

  @override
  Future<void> leaveBackgroundKeepAlive() async {}

  @override
  Future<void> notifyCompleted(AiBackgroundCompletionPayload payload) async {}

  @override
  void dispose() {}
}

final aiBackgroundBridgeProvider = Provider<AiBackgroundBridge>((ref) {
  final bridge = PlatformAiBackgroundBridge();
  ref.onDispose(bridge.dispose);
  return bridge;
});
