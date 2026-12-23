import 'dart:async';
import 'dart:io';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart' show FLucideIcons;
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

/// Result returned by the embedded challenge browser.
final class ChallengeBrowserResult {
  const ChallengeBrowserResult({required this.cookies, this.error});

  final Map<String, String> cookies;
  final String? error;
}

/// Whether this platform can present the embedded challenge browser.
bool get supportsInAppChallengeBrowser =>
    Platform.isAndroid || Platform.isLinux;

/// Opens an embedded browser that is restricted to the forum's host and lets
/// the user manually complete an anti-bot challenge. Returns `null` when the
/// platform has no embedded browser support.
Future<ChallengeBrowserResult?> openChallengeBrowser(
  BuildContext context, {
  required Uri uri,
}) {
  if (Platform.isAndroid) {
    return Navigator.of(context).push<ChallengeBrowserResult>(
      MaterialPageRoute<ChallengeBrowserResult>(
        fullscreenDialog: true,
        builder: (_) => _AndroidChallengeBrowserPage(uri: uri),
      ),
    );
  }
  if (Platform.isLinux) {
    return Navigator.of(context).push<ChallengeBrowserResult>(
      MaterialPageRoute<ChallengeBrowserResult>(
        fullscreenDialog: true,
        builder: (_) => _LinuxChallengeBrowserPage(uri: uri),
      ),
    );
  }
  return Future<ChallengeBrowserResult?>.value();
}

bool _allowedChallengeHost(String host, Uri target) =>
    host == target.host ||
    host == '4d4y.com' ||
    host == 'challenges.cloudflare.com' ||
    host.endsWith('.4d4y.com');

class _ChallengeBrowserChrome extends StatelessWidget {
  const _ChallengeBrowserChrome({
    required this.uri,
    required this.loading,
    required this.passed,
    required this.status,
    required this.onClose,
    required this.onReload,
    required this.onFinish,
    required this.child,
    this.error,
    this.showFooter = true,
  });

  final Uri uri;
  final bool loading;
  final bool passed;
  final String status;
  final VoidCallback onClose;
  final VoidCallback onReload;
  final VoidCallback onFinish;
  final Widget child;
  final String? error;
  final bool showFooter;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Scaffold(
      backgroundColor: tokens.bgCanvas,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
              ),
              child: Row(
                children: <Widget>[
                  IconButton(
                    key: const Key('challenge_browser_close'),
                    tooltip: '关闭',
                    onPressed: onClose,
                    icon: Icon(
                      FLucideIcons.x,
                      size: 18,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '完成人机校验',
                          style: type.uiLabel.copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                          ),
                        ),
                        Text(
                          showFooter
                              ? uri.host
                              : (error ?? '${uri.host} · $status'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.metaMono.copyWith(
                            fontSize: 10.5,
                            color: error != null
                                ? tokens.semanticDanger
                                : passed
                                ? tokens.semanticPositive
                                : tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('challenge_browser_reload'),
                    tooltip: '重新加载',
                    onPressed: onReload,
                    icon: Icon(
                      FLucideIcons.refreshCw,
                      size: 17,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  if (!showFooter) ...<Widget>[
                    const SizedBox(width: 4),
                    EditorialButton(
                      key: const Key('challenge_browser_finish'),
                      label: passed ? '完成' : '返回',
                      compact: true,
                      onPressed: onFinish,
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(
              height: 2,
              child: loading
                  ? ColoredBox(color: tokens.accentPrimary)
                  : const SizedBox.shrink(),
            ),
            Expanded(child: child),
            if (showFooter)
              Container(
                padding: EdgeInsets.fromLTRB(
                  16,
                  10,
                  16,
                  12 + MediaQuery.paddingOf(context).bottom,
                ),
                decoration: BoxDecoration(
                  color: tokens.bgSurface,
                  border: Border(top: BorderSide(color: tokens.borderSubtle)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(
                          passed
                              ? FLucideIcons.shieldCheck
                              : FLucideIcons.shieldAlert,
                          size: 15,
                          color: passed
                              ? tokens.semanticPositive
                              : tokens.semanticWarning,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            error ?? status,
                            style: type.uiLabel.copyWith(
                              fontSize: 12.5,
                              color: error != null
                                  ? tokens.semanticDanger
                                  : passed
                                  ? tokens.semanticPositive
                                  : tokens.inkSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 40,
                      child: EditorialButton(
                        key: const Key('challenge_browser_finish'),
                        label: passed ? '验证完成，返回登录' : '返回登录页',
                        icon: FLucideIcons.arrowRight,
                        onPressed: onFinish,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AndroidChallengeBrowserPage extends StatefulWidget {
  const _AndroidChallengeBrowserPage({required this.uri});

  final Uri uri;

  @override
  State<_AndroidChallengeBrowserPage> createState() =>
      _AndroidChallengeBrowserPageState();
}

class _AndroidChallengeBrowserPageState
    extends State<_AndroidChallengeBrowserPage> {
  WebViewController? _controller;
  Timer? _poll;
  Map<String, String> _cookies = const <String, String>{};
  bool _loading = true;
  bool _passed = false;
  Future<Map<String, String>>? _readInFlight;
  String? _error;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
    _poll = Timer.periodic(
      const Duration(milliseconds: 1200),
      (_) => unawaited(_refreshCookies()),
    );
  }

  Future<void> _initialize() async {
    try {
      final controller = WebViewController();
      _controller = controller;
      await controller.setUserAgent(kDiscuzDesktopUserAgent);
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      final cookieManager = WebViewCookieManager().platform;
      if (cookieManager is AndroidWebViewCookieManager &&
          controller.platform is AndroidWebViewController) {
        await cookieManager.setAcceptThirdPartyCookies(
          controller.platform as AndroidWebViewController,
          true,
        );
      }
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (!request.isMainFrame) return NavigationDecision.navigate;
            final target = Uri.tryParse(request.url);
            if (target == null) return NavigationDecision.prevent;
            return _allowedChallengeHost(target.host, widget.uri)
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
            unawaited(_refreshCookies());
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame != true || !mounted) return;
            setState(() {
              _loading = false;
              _error = '页面加载失败：${error.description}';
            });
          },
        ),
      );
      if (!mounted) return;
      await controller.loadRequest(widget.uri);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '无法加载系统 WebView，请改用系统浏览器打开';
      });
    }
  }

  Future<Map<String, String>> _readCookies() {
    final pending = _readInFlight;
    if (pending != null) return pending;
    final future = _readCookiesOnce().whenComplete(() {
      _readInFlight = null;
    });
    _readInFlight = future;
    return future;
  }

  Future<Map<String, String>> _readCookiesOnce() async {
    try {
      final cookies = await WebViewCookieManager().getCookies(
        domain: widget.uri,
      );
      final map = <String, String>{
        for (final cookie in cookies)
          if (cookie.value.isNotEmpty) cookie.name: cookie.value,
      };
      if (mounted) {
        _cookies = map;
        final passed = map.containsKey('cf_clearance');
        if (passed != _passed) {
          setState(() => _passed = passed);
        }
      }
      return map;
    } catch (_) {
      return _cookies;
    }
  }

  Future<void> _refreshCookies() async {
    if (_finished) return;
    await _readCookies();
  }

  Future<void> _finish() async {
    if (_finished) return;
    _finished = true;
    _poll?.cancel();
    final pending = _readInFlight;
    if (pending != null) await pending;
    final cookies = await _readCookies();
    if (!mounted) return;
    Navigator.of(
      context,
    ).pop(ChallengeBrowserResult(cookies: cookies, error: _error));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_finish());
      },
      child: _ChallengeBrowserChrome(
        uri: widget.uri,
        loading: _loading,
        passed: _passed,
        status: _passed ? '已验证，可以返回登录页' : '请在页面中完成 Cloudflare 人机校验',
        error: _error,
        onClose: () => unawaited(_finish()),
        onReload: () => unawaited(controller?.reload() ?? Future<void>.value()),
        onFinish: () => unawaited(_finish()),
        child: controller == null
            ? const Center(child: EditorialPulseSkeleton(width: 120, height: 3))
            : WebViewWidget.fromPlatformCreationParams(
                params: AndroidWebViewWidgetCreationParams(
                  controller: controller.platform,
                  displayWithHybridComposition: true,
                ),
              ),
      ),
    );
  }
}

class _LinuxChallengeBrowserPage extends StatefulWidget {
  const _LinuxChallengeBrowserPage({required this.uri});

  final Uri uri;

  @override
  State<_LinuxChallengeBrowserPage> createState() =>
      _LinuxChallengeBrowserPageState();
}

class _LinuxChallengeBrowserPageState
    extends State<_LinuxChallengeBrowserPage> {
  static const _channel = MethodChannel('dejavu/challenge_browser');
  static int _sequence = 0;
  final int _id = ++_sequence;
  Timer? _poll;
  Map<String, String> _cookies = const <String, String>{};
  bool _loading = true;
  bool _passed = false;
  Future<Map<String, String>>? _readInFlight;
  String? _error;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler(_onNativeCall);
    unawaited(_open());
    _poll = Timer.periodic(
      const Duration(milliseconds: 1200),
      (_) => unawaited(_refreshCookies()),
    );
  }

  Future<dynamic> _onNativeCall(MethodCall call) async {
    if (call.method != 'event') return null;
    final message = call.arguments;
    if (message is! String || !message.startsWith('$_id:')) return null;
    final event = message.substring('$_id:'.length);
    if (!mounted) return null;
    if (event.startsWith('error:')) {
      setState(() {
        _loading = false;
        _error = '页面加载失败：${event.substring('error:'.length)}';
      });
    } else if (event == 'loaded') {
      setState(() => _loading = false);
      unawaited(_refreshCookies());
    } else if (event == 'loading') {
      setState(() => _loading = true);
    }
    return null;
  }

  Future<void> _open() async {
    try {
      await _channel.invokeMethod<void>('open', <String, Object>{
        'id': _id,
        'url': widget.uri.toString(),
        'userAgent': kDiscuzDesktopUserAgent,
        'top': 56,
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.message?.isNotEmpty == true
            ? error.message!
            : '无法加载 WebKitGTK，请改用系统浏览器打开';
      });
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '无法加载 WebKitGTK，请改用系统浏览器打开';
      });
    }
  }

  Future<Map<String, String>> _readCookies() {
    final pending = _readInFlight;
    if (pending != null) return pending;
    final future = _readCookiesOnce().whenComplete(() {
      _readInFlight = null;
    });
    _readInFlight = future;
    return future;
  }

  Future<Map<String, String>> _readCookiesOnce() async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'cookies',
        <String, Object>{'id': _id, 'url': widget.uri.toString()},
      );
      final map = <String, String>{
        if (result != null)
          for (final entry in result.entries)
            if (entry.value is String && (entry.value as String).isNotEmpty)
              entry.key: entry.value as String,
      };
      if (mounted) {
        _cookies = map;
        final passed = map.containsKey('cf_clearance');
        if (passed != _passed) {
          setState(() => _passed = passed);
        }
      }
      return map;
    } catch (_) {
      return _cookies;
    }
  }

  Future<void> _refreshCookies() async {
    if (_finished || _error != null) return;
    await _readCookies();
  }

  Future<void> _reload() async {
    try {
      await _channel.invokeMethod<void>('reload', <String, Object>{'id': _id});
    } on PlatformException {
      // Ignore reload failures; the native page keeps its current state.
    }
  }

  Future<void> _finish() async {
    if (_finished) return;
    _finished = true;
    _poll?.cancel();
    final pending = _readInFlight;
    if (pending != null) await pending;
    final cookies = await _readCookies();
    try {
      await _channel.invokeMethod<void>('close', <String, Object>{'id': _id});
    } on PlatformException {
      // Best-effort native cleanup.
    } on MissingPluginException {
      // No native channel (widget tests or unsupported runtime).
    }
    if (!mounted) return;
    Navigator.of(
      context,
    ).pop(ChallengeBrowserResult(cookies: cookies, error: _error));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_finish());
      },
      child: _ChallengeBrowserChrome(
        uri: widget.uri,
        loading: _loading,
        passed: _passed,
        status: _passed ? '已验证，可以返回登录页' : '请在页面中完成 Cloudflare 人机校验',
        error: _error,
        onClose: () => unawaited(_finish()),
        onReload: () => unawaited(_reload()),
        onFinish: () => unawaited(_finish()),
        showFooter: false,
        child: ColoredBox(
          color: DejavuThemeTokens.of(context).bgCanvas,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}
