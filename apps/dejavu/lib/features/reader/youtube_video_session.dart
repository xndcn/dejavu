import 'dart:async';
import 'dart:io';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'video_player_backend.dart';

/// The official player owns its controls. Never load a forum URL or oEmbed
/// markup in a WebView. Use the installed application ID as the HTTPS origin.
final class YouTubeVideoSession extends EditorialVideoSession {
  YouTubeVideoSession(VideoShare share) {
    final parsed = VideoShareRecognizer.recognize(share.uri.toString());
    if (parsed == null || parsed.kind != VideoShareKind.youtubeVideo) {
      throw ArgumentError('Invalid YouTube link');
    }
    _html = _document(
      parsed.videoId!,
      int.tryParse(parsed.uri.queryParameters['t'] ?? '') ?? 0,
    );
  }

  static const origin = 'https://io.dejavu.reader';
  static const toolbarHeight = 52.0;
  static const _linux = MethodChannel('dejavu/youtube');
  static int _sequence = 0;
  final int _id = ++_sequence;
  late final String _html;
  WebViewController? _controller;
  Timer? _deadline;
  bool _disposed = false;
  final _surfaceKey = GlobalKey();
  VoidCallback? onEscape;
  VoidCallback? onPlaying;
  AppLifecycleListener? _lifecycle;
  @override
  final ValueNotifier<VideoPlaybackSnapshot> state = ValueNotifier(
    const VideoPlaybackSnapshot(buffering: true),
  );

  String _document(String id, int start) =>
      '''
<!doctype html>
<html><head>
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body,iframe{margin:0;width:100%;height:100%;border:0;display:block;background:black}</style>
</head><body>
<iframe id="player" title="YouTube" referrerpolicy="strict-origin-when-cross-origin"
 sandbox="allow-scripts allow-same-origin allow-presentation"
 allow="autoplay; encrypted-media; picture-in-picture"
 src="https://www.youtube.com/embed/$id?enablejsapi=1&amp;origin=$origin&amp;playsinline=1&amp;fs=0&amp;start=$start&amp;autoplay=1"></iframe>
<script>
var player;
function report(status) {
  document.title = '$_id:' + status;
  if (window.DejavuPlayer) DejavuPlayer.postMessage(status);
}
function onYouTubeIframeAPIReady() {
  player = new YT.Player('player', {events: {
    onReady: () => report('ready'),
    onStateChange: e => report('state:' + e.data),
    onError: e => report('error:' + e.data),
    onAutoplayBlocked: () => report('ready')
  }});
}
setInterval(() => {
  if (player?.getPlayerState?.() === 1) {
    report('time:' + Math.floor(player.getCurrentTime()) + ':' + Math.floor(player.getDuration()));
  }
}, 1000);
document.addEventListener('visibilitychange', () => {
  if (document.hidden) player?.pauseVideo?.();
});
</script>
<script src="https://www.youtube.com/iframe_api" onerror="report('offline')"></script>
</body></html>''';

  @override
  Future<void> initialize() async {
    if (_disposed || _lifecycle != null) return;
    _lifecycle = AppLifecycleListener(onHide: () => unawaited(pause()));
    _deadline = Timer(const Duration(seconds: 25), () => _event('offline'));
    try {
      if (Platform.isLinux) {
        _linux.setMethodCallHandler((call) async {
          final message = call.arguments;
          if (message is String && message.startsWith('$_id:')) {
            _event(message.substring('$_id:'.length));
          }
        });
        await _linux.invokeMethod<void>('show', {
          'id': _id,
          'html': _html,
          'origin': origin,
          'top': toolbarHeight.toInt(),
        });
      } else if (Platform.isAndroid) {
        final controller = WebViewController();
        _controller = controller;
        await (controller.platform as AndroidWebViewController)
            .setMediaPlaybackRequiresUserGesture(false);
        await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
        await controller.setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: (request) =>
                !request.isMainFrame || request.url == '$origin/'
                ? NavigationDecision.navigate
                : NavigationDecision.prevent,
          ),
        );
        await controller.addJavaScriptChannel(
          'DejavuPlayer',
          onMessageReceived: (message) => _event(message.message),
        );
        if (_disposed) return;
        await controller.loadHtmlString(_html, baseUrl: '$origin/');
        if (!_disposed) state.value = state.value.copyWith();
      } else {
        _event('unsupported');
      }
    } catch (_) {
      _event('unsupported');
    }
  }

  void _event(String event) {
    if (_disposed) return;
    if (event == 'escape' && Platform.isLinux) {
      onEscape?.call();
      return;
    }
    if (state.value.hasError) return;
    final error = switch (event) {
      'error:101' || 'error:150' => '作者未允许嵌入播放，请在原站观看',
      'error:100' => '视频已移除或设为私享',
      'error:153' => 'YouTube 未能验证应用来源',
      'offline' => '连接 YouTube 超时或网络不可用',
      'unsupported' =>
        Platform.isLinux
            ? '无法加载 WebKitGTK，请安装 WebKitGTK 4.1'
            : '无法加载系统 WebView',
      _ when event.startsWith('error:') => 'YouTube 无法播放此视频',
      _ => null,
    };
    if (error != null) {
      _deadline?.cancel();
      _closeView();
      state.value = VideoPlaybackSnapshot(errorMessage: error);
      return;
    }
    if (event.startsWith('time:')) {
      final parts = event.split(':');
      if (parts.length != 3) return;
      state.value = state.value.copyWith(
        position: Duration(seconds: int.tryParse(parts[1]) ?? 0),
        duration: Duration(seconds: int.tryParse(parts[2]) ?? 0),
      );
      return;
    }
    if (event != 'ready' && !event.startsWith('state:')) return;
    _deadline?.cancel();
    state.value = state.value.copyWith(
      initialized: true,
      playing: event == 'state:1' || (event == 'ready' && state.value.playing),
      buffering: event == 'state:3',
      completed: event == 'state:0',
    );
    if (event == 'state:1') {
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle == AppLifecycleState.hidden ||
          lifecycle == AppLifecycleState.paused) {
        unawaited(pause());
      } else {
        onPlaying?.call();
      }
    }
  }

  Future<void> _command(String command) async {
    if (_disposed || state.value.hasError) return;
    final script = 'window.player?.$command';
    try {
      if (Platform.isLinux) {
        await _linux.invokeMethod<void>('command', {
          'id': _id,
          'script': script,
        });
      } else {
        await _controller?.runJavaScript(script);
      }
    } on PlatformException {
      _event('offline');
    }
  }

  /// The Flutter frame can finish before Android has attached the platform
  /// view. Wait for the WebView's first visible paint, not a fixed delay.
  Future<void> resumeAfterAttach() async {
    if (_disposed || state.value.hasError) return;
    try {
      await _controller?.runJavaScript('''
        requestAnimationFrame(() => {
          if (!document.hidden) window.player?.playVideo?.();
        });
      ''');
    } on PlatformException {
      _event('offline');
    }
  }

  @override
  Future<void> pause() => _command('pauseVideo?.()');
  @override
  Future<void> play() => _command('playVideo?.()');
  @override
  Future<void> seekTo(Duration position) =>
      _command('seekTo(${position.inSeconds},true)');
  @override
  Future<void> setPlaybackSpeed(double speed) =>
      _command('setPlaybackRate($speed)');
  @override
  Future<void> setVolume(double volume) async {
    await _command(volume == 0 ? 'mute()' : 'unMute()');
    if (!_disposed) state.value = state.value.copyWith(volume: volume);
  }

  @override
  Widget buildVideoSurface(BuildContext context) => ValueListenableBuilder(
    valueListenable: state,
    builder: (context, snapshot, _) {
      if (snapshot.errorMessage case final error?) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              error,
              textAlign: TextAlign.center,
              style: DejavuTypography.of(
                context,
              ).uiLabel.copyWith(color: DejavuThemeTokens.xuanQi.inkPrimary),
            ),
          ),
        );
      }
      final controller = _controller;
      if (controller != null) {
        // A SurfaceTexture can stretch the last portrait frame throughout
        // rotation. Let Android lay out the WebView at its actual size.
        return WebViewWidget.fromPlatformCreationParams(
          key: _surfaceKey,
          params: AndroidWebViewWidgetCreationParams(
            controller: controller.platform,
            displayWithHybridComposition: true,
          ),
        );
      }
      // Linux draws a native WebKitGTK overlay below the darkroom toolbar.
      return const SizedBox.expand();
    },
  );

  void _closeView() {
    if (Platform.isLinux && !state.value.hasError) {
      _linux.setMethodCallHandler(null);
      unawaited(
        _linux
            .invokeMethod<void>('close', {'id': _id})
            .catchError((Object _) {}),
      );
    }
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      unawaited(
        controller.loadHtmlString('<html></html>').catchError((Object _) {}),
      );
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    onPlaying = null;
    onEscape = null;
    _deadline?.cancel();
    _lifecycle?.dispose();
    _closeView();
    state.dispose();
  }
}
