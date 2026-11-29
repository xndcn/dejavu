import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:io';
import 'package:html/dom.dart';
import 'network_observer.dart';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:forum_core/forum_core.dart';

import 'gbk.dart';
import 'http_client_factory.dart';
import 'page_guard.dart';
import 'thread_list_parser.dart';
import 'thread_page_parser.dart';
import 'user_profile_parser.dart';
import 'user_threads_parser.dart';

/// Discuz! 7.2 adapter for 4D4Y (Discovery `fid=2` & Buy & Sell `fid=6`).
class Discuz7Adapter implements UserProfileAdapter {
  Discuz7Adapter({
    Uri? baseUri,
    CookieJar? cookieJar,
    String? cookieDirectory,
    HttpClientFactory? httpClientFactory,
    this.networkObserver,
    bool useIsolate = true,
  }) : baseUri = baseUri ?? Uri.parse('https://www.4d4y.com/forum/'),
       _cookieJar =
           cookieJar ??
           (cookieDirectory != null
               ? PersistCookieJar(
                   storage: RestrictedFileStorage(cookieDirectory),
                 )
               : CookieJar()),
       _useIsolate = useIsolate {
    final factory = httpClientFactory ?? createDefaultDiscuzDio;
    _dio = factory(_cookieJar, this.baseUri);
  }

  static const String discoveryBoardId = '2';
  static const String buySellBoardId = '6';

  final DiscuzNetworkObserver? networkObserver;
  final Uri baseUri;
  final CookieJar _cookieJar;
  final bool _useIsolate;
  late final Dio _dio;

  final StreamController<SessionState> _sessionController =
      StreamController<SessionState>.broadcast();
  bool _expiredNotified = false;

  /// Dynamically expanded set of verified parent & subforum IDs.
  final Set<String> _supportedBoards = <String>{
    discoveryBoardId,
    buySellBoardId,
    '63',
    '64',
    '70',
  };
  final Set<String> _buySellBoards = <String>{buySellBoardId, '63'};

  @override
  String get siteId => '4d4y';

  @override
  String get displayName => '4D4Y';

  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{
    ForumCapability.passwordLogin,
    ForumCapability.securityQuestion,
    ForumCapability.subforums,
    ForumCapability.hot,
    ForumCapability.digest,
    ForumCapability.userProfile,
  };

  @override
  Stream<SessionState> get sessionChanges => _sessionController.stream;

  @override
  Future<List<Board>> fetchBoards() async => const <Board>[
    Board(id: discoveryBoardId, name: 'Discovery', subtitle: '发现与讨论'),
    Board(id: buySellBoardId, name: 'Buy & Sell', subtitle: '二手与交易'),
  ];

  @override
  Future<Session> login(LoginRequest request) async {
    final formhash = await _readLogin(
      await _sendRequest('logging.php?action=login'),
      (html) {
        final match = RegExp(
          r'name="formhash"\s+value="([0-9a-fA-F]{8})"',
        ).firstMatch(html);
        if (match == null) throw const ParseException('无法从登录页解析 formhash');
        return match[1]!;
      },
    );

    final passwordMd5 = md5.convert(utf8.encode(request.password)).toString();
    final body = encodeGbkFormBody(<String, String>{
      'formhash': formhash,
      'referer': baseUri.resolve('index.php').toString(),
      'loginfield': 'username',
      'username': request.username,
      'password': passwordMd5,
      'questionid': request.questionId.toString(),
      'answer': request.answer,
      'cookietime': '2592000',
    });

    final response = await _sendRequest(
      'logging.php?action=login&loginsubmit=yes&inajax=1',
      method: 'POST',
      data: body,
      contentType: 'application/x-www-form-urlencoded',
    );
    await _readLogin(response, (html) {
      if (PageGuard.isCloudflareChallenge(html)) {
        throw const ChallengeRequiredException();
      }
      if (!html.contains('欢迎您回来')) {
        final errorMsg = _extractLoginError(html);
        throw AuthRequiredException(errorMsg);
      }
    });
    _expiredNotified = false;
    final restored = await restoreSession();
    if (restored != null) {
      return restored;
    }
    return Session(
      siteId: siteId,
      userId: '0',
      username: request.username,
      restoredAt: DateTime.now().toUtc(),
    );
  }

  @override
  Future<Session?> restoreSession() async {
    try {
      final response = await _sendRequest(
        'forumdisplay.php?fid=$discoveryBoardId&page=1',
      );
      final identity = await _parse(
        response,
        (doc, guard, _) => PageGuard.identityFromDocument(doc),
        notifyExpired: false,
      );
      if (identity == null) return null;
      _expiredNotified = false;
      return Session(
        siteId: siteId,
        userId: identity.userId,
        username: identity.username,
        restoredAt: DateTime.now().toUtc(),
      );
    } on AuthRequiredException {
      return null;
    }
  }

  @override
  Future<void> logout() async {
    await _cookieJar.deleteAll();
  }

  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async {
    page = timeQuery?.page ?? page;
    if (page < 1) {
      throw ArgumentError.value(page, 'page', 'must be >= 1');
    }
    if (!_supportedBoards.contains(boardId)) {
      throw ForbiddenException('暂不支持的版块 fid=$boardId');
    }

    final query = <String, String>{'fid': boardId, 'page': '$page'};
    if (timeQuery != null) {
      if (timeQuery.filterSeconds <= 0) {
        throw ArgumentError.value(timeQuery.filterSeconds, 'filterSeconds');
      }
      query['filter'] = timeQuery.filterSeconds.toString();
      query['orderby'] = timeQuery.sort.name.toLowerCase();
    } else {
      switch (mode) {
        case ThreadListMode.latest:
          break;
        case ThreadListMode.hot:
          query['orderby'] = 'heats';
        case ThreadListMode.digest:
          query['filter'] = 'digest';
      }
    }

    final response = await _sendRequest(
      'forumdisplay.php',
      cancellation: cancellation,
      queryParameters: query,
      onProgress: onProgress,
    );

    final isBuySell = _buySellBoards.contains(boardId);

    final result = await _parse(response, (document, guard, _) {
      return DiscuzThreadListParser.parse(
        document,
        boardId: boardId,
        requestedPage: page,
        mode: mode,
        isBuySellSection: isBuySell,
      );
    });

    // Register dynamically discovered subforums.
    for (final sub in result.subforums) {
      _supportedBoards.add(sub.id);
      if (isBuySell) _buySellBoards.add(sub.id);
    }
    _expiredNotified = false;
    return result;
  }

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    final _RawResponse response;
    switch (at) {
      case PageNumber(:final page):
        if (page < 1) {
          throw ArgumentError.value(page, 'page', 'must be >= 1');
        }
        response = await _sendRequest(
          'viewthread.php',
          cancellation: cancellation,
          queryParameters: <String, String>{'tid': threadId, 'page': '$page'},
        );
      case LastPage():
        response = await _sendRequest(
          'redirect.php',
          cancellation: cancellation,
          queryParameters: <String, String>{
            'tid': threadId,
            'goto': 'lastpost',
          },
        );
      case ContainingPost(:final postId):
        response = await _resolveContainingPost(threadId, postId, cancellation);
    }

    final resolvedBase = baseUri;

    final page = await _parse(response, (document, guard, _) {
      return DiscuzThreadPageParser.parse(
        document,
        threadId: threadId,
        baseUri: resolvedBase,
      );
    });

    _expiredNotified = false;
    return page;
  }

  Future<_RawResponse> _resolveContainingPost(
    String threadId,
    String postId,
    ForumCancellation? cancellation,
  ) async {
    final probe = await _sendRequest(
      'redirect.php',
      cancellation: cancellation,
      queryParameters: <String, String>{
        'goto': 'findpost',
        'pid': postId,
        'ptid': threadId,
      },
      followRedirects: false,
    );
    if (probe.statusCode == 301 || probe.statusCode == 302) {
      final location = probe.location;
      if (location != null && location.isNotEmpty) {
        _report(probe);
        final target = baseUri.resolve(location);
        return _sendRequest(target.toString(), cancellation: cancellation);
      }
    }
    return probe;
  }

  @override
  Future<UserProfile> fetchUserProfile(String userId) async {
    final numeric = int.tryParse(userId);
    if (numeric == null || numeric <= 0) {
      throw ArgumentError.value(userId, 'userId', 'must be a positive integer');
    }
    final response = await _sendRequest(
      'space.php',
      queryParameters: <String, String>{'uid': userId},
    );
    final resolvedBase = baseUri;

    final profile = await _parse(response, (document, guard, _) {
      return DiscuzUserProfileParser.parse(
        document,
        requestedUserId: userId,
        baseUri: resolvedBase,
      );
    });
    _expiredNotified = false;
    return profile;
  }

  @override
  Future<UserThreadsPage> fetchUserThreads(
    String userId, {
    String? pagePath,
  }) async {
    final numeric = int.tryParse(userId);
    if (numeric == null || numeric <= 0) {
      throw ArgumentError.value(userId, 'userId', 'must be a positive integer');
    }
    final path = (pagePath != null && pagePath.isNotEmpty)
        ? pagePath
        : 'search.php?srchuid=$userId&srchfid=all&srchfrom=0&searchsubmit=yes';
    final response = await _sendRequest(path);
    final buySellIds = Set<String>.of(_buySellBoards);

    final page = await _parse(response, (document, guard, _) {
      return DiscuzUserThreadsParser.parse(
        document,
        userId: userId,
        buySellBoardIds: buySellIds,
      );
    });
    _expiredNotified = false;
    return page;
  }

  @override
  Uri userProfileWebUri(String userId) {
    return baseUri.resolve('space.php?uid=$userId');
  }

  @override
  Uri threadWebUri(String threadId, {String? postId}) {
    if (postId != null && postId.isNotEmpty) {
      return baseUri.resolve(
        'redirect.php?goto=findpost&ptid=$threadId&pid=$postId',
      );
    }
    return baseUri.resolve('viewthread.php?tid=$threadId');
  }

  @override
  Uri? avatarUri(String userId) {
    final numeric = int.tryParse(userId);
    if (numeric == null || numeric <= 0) return null;
    final padded = userId.padLeft(9, '0');
    final p1 = padded.substring(0, 3);
    final p2 = padded.substring(3, 5);
    final p3 = padded.substring(5, 7);
    final p4 = padded.substring(7, 9);
    return baseUri.resolve(
      'uc_server/data/avatar/$p1/$p2/$p3/${p4}_avatar_big.jpg',
    );
  }

  @override
  Future<void> close() async {
    _dio.close(force: true);
    await _sessionController.close();
  }

  Future<T> _readLogin<T>(
    _RawResponse response,
    T Function(String) inspect,
  ) async {
    final watch = Stopwatch()..start();
    final bytes = response.bytes;
    ({T value, int decoded}) read() {
      final payload = isGzipBytes(bytes) ? gzip.decode(bytes) : bytes;
      return (
        value: inspect(gbkCodec.decode(payload)),
        decoded: payload.length,
      );
    }

    try {
      final result = _useIsolate ? await Isolate.run(read) : read();
      _report(
        response,
        parseMs: watch.elapsedMilliseconds,
        decoded: result.decoded,
      );
      return result.value;
    } catch (e) {
      _report(response, parseMs: watch.elapsedMilliseconds, error: e);
      rethrow;
    }
  }

  Future<T> _parse<T>(
    _RawResponse response,
    T Function(Document, String, int) parse, {
    bool requireAuth = true,
    bool notifyExpired = true,
  }) async {
    final watch = Stopwatch()..start();
    final job = _ParseJob(
      response.bytes,
      requireAuth,
      captureDiagnostics(networkObserver),
      parse,
    );
    try {
      final parsed = _useIsolate ? await Isolate.run(job.run) : job.run();
      _report(
        response,
        parseMs: watch.elapsedMilliseconds,
        guard: parsed.guard,
        snippet: parsed.snippet,
        decoded: parsed.decoded,
      );
      return parsed.value;
    } on _ParseFailure catch (failure) {
      if (notifyExpired &&
          failure.error is AuthRequiredException &&
          !response.probe) {
        _notifyExpired();
      }
      _report(
        response,
        parseMs: watch.elapsedMilliseconds,
        guard: failure.guard,
        snippet: failure.snippet,
        decoded: failure.decoded,
        error: failure.error,
      );
      Error.throwWithStackTrace(failure.error, failure.stack);
    } catch (error) {
      _report(response, parseMs: watch.elapsedMilliseconds, error: error);
      rethrow;
    }
  }

  Future<List<CookieMetadataSummary>> inspectCookies() async => [
    for (final cookie in await _cookieJar.loadForRequest(baseUri))
      CookieMetadataSummary(cookie, baseUri),
  ];

  Future<DiscuzProbeResult> debugProbe(String relativePath) async {
    final input = Uri.tryParse(relativePath.trim());
    if (input == null ||
        relativePath.trim().isEmpty ||
        input.userInfo.isNotEmpty ||
        relativePath.contains('\\')) {
      throw ArgumentError('探针路径无效');
    }
    final uri = baseUri.resolveUri(input);
    if (uri.scheme != baseUri.scheme ||
        uri.host != baseUri.host ||
        uri.port != baseUri.port ||
        uri.userInfo.isNotEmpty) {
      throw ArgumentError('探针仅允许同源地址');
    }
    final response = await _sendRequest(
      uri.toString(),
      followRedirects: false,
      probe: true,
    );
    final status = response.statusCode, wireBytes = response.bytes.length;
    return _parse(response, (doc, guard, decodedBytes) {
      int? threadCount, postCount, validationErrors;
      String? memberId;
      final q = uri.queryParameters;
      final endpoint = uri.pathSegments.lastOrNull;
      var summary = 'HTML · ${doc.querySelector('title')?.text ?? ''}';
      if (endpoint == 'viewthread.php') {
        final page = DiscuzThreadPageParser.parse(
          doc,
          threadId: q['tid'] ?? '',
          baseUri: uri,
        );
        postCount = page.posts.length;
        validationErrors = page.posts.fold<int>(
          0,
          (n, p) => n + p.content.validate().length,
        );
        summary = '$postCount 楼 · Content 校验错误 $validationErrors';
      } else if (endpoint == 'forumdisplay.php') {
        final page = DiscuzThreadListParser.parse(
          doc,
          boardId: q['fid'] ?? '',
          requestedPage: int.tryParse(q['page'] ?? '') ?? 1,
          mode: ThreadListMode.latest,
          isBuySellSection: q['fid'] == '6',
        );
        threadCount = page.threads.length;
        summary = '$threadCount 帖 · ${page.subforums.length} 子版';
      } else if (endpoint == 'space.php') {
        final user = DiscuzUserProfileParser.parse(
          doc,
          requestedUserId: q['uid'] ?? '',
          baseUri: uri,
        );
        memberId = user.userId;
        summary = '成员 UID $memberId';
      }
      return (
        summary: DiagnosticText.preview(summary),
        pageGuardSummary: guard,
        statusCode: status,
        compressedBytes: wireBytes,
        decodedBytes: decodedBytes,
        threadCount: threadCount,
        postCount: postCount,
        validationErrors: validationErrors,
        memberId: memberId,
      );
    }, requireAuth: false);
  }

  void _report(
    _RawResponse r, {
    int parseMs = 0,
    int decoded = 0,
    String snippet = '',
    String guard = 'skipped',
    Object? error,
  }) {
    final observer = networkObserver;
    if (observer == null || !captureDiagnostics(observer)) return;
    observer.onTrace(
      DiscuzHttpTrace(
        scrub: observer is DiagnosticRecording
            ? (observer as DiagnosticRecording).redactKnownSecrets
            : (value) => value,
        id: r.id,
        timestamp: r.at,
        method: r.method,
        uri: r.uri,
        statusCode: r.statusCode,
        priority: r.probe ? 'debugProbe' : ForumRequestContext.priority,
        networkDurationMs: r.networkMs,
        parseDurationMs: parseMs,
        compressedBytes: r.bytes.length,
        decodedBytes: decoded,
        contentEncoding: r.contentEncoding,
        redirectCount: r.redirects,
        pageGuardSummary: error is ChallengeRequiredException
            ? 'cloudflare'
            : error is AuthRequiredException
            ? 'authRequired'
            : guard,
        redactedRequestHeaders: r.requestHeaders,
        redactedResponseHeaders: r.responseHeaders,
        htmlSnippet: r.uri.path.endsWith('/logging.php')
            ? DiagnosticText.marker
            : snippet,
        errorMessage: error?.runtimeType.toString(),
        isDebugProbe: r.probe,
        isSwr: ForumRequestContext.isRevalidation,
      ),
    );
  }

  /// Publishes a login expiry confirmed by a same-origin media response.
  void notifySessionExpired() => _notifyExpired();

  void _notifyExpired() {
    if (!_expiredNotified && !_sessionController.isClosed) {
      _expiredNotified = true;
      _sessionController.add(SessionState.expired);
    }
  }

  Future<_RawResponse> _sendRequest(
    String path, {
    String method = 'GET',
    Map<String, String>? queryParameters,
    Object? data,
    String? contentType,
    bool followRedirects = true,
    bool probe = false,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async {
    final watch = Stopwatch()..start();
    final raw = _RawResponse(
      method: method,
      uri: baseUri.resolve(path),
      probe: probe,
    );
    final abort = CancelToken();
    final detach = cancellation?.addListener(abort.cancel);
    try {
      final response = await _dio.request<List<int>>(
        path,
        data: data,
        cancelToken: abort,
        queryParameters: queryParameters,
        options: Options(
          extra: {if (probe) 'debugProbe': true},
          method: method,
          contentType: contentType,
          responseType: ResponseType.bytes,
          followRedirects: followRedirects,
          validateStatus: (_) => true,
        ),
        onReceiveProgress: onProgress == null
            ? null
            : (received, total) {
                if (total > 0) onProgress(received, total);
              },
      );

      final status = response.statusCode ?? 0;
      final bytes = response.data ?? const <int>[];
      final encoding = response.headers.value('content-encoding');
      final location = response.headers.value('location');

      watch.stop();
      raw
        ..statusCode = status
        ..bytes = bytes
        ..contentEncoding = encoding
        ..location = location
        ..uri = response.requestOptions.uri
        ..redirects = response.redirects.length
        ..networkMs = watch.elapsedMilliseconds;
      if (captureDiagnostics(networkObserver)) {
        raw
          ..requestHeaders = response.requestOptions.headers
          ..responseHeaders = response.headers.map;
      }
      if (const {401, 403, 404, 429}.contains(status) || status >= 500) {
        final parseWatch = Stopwatch()..start();
        final observe = captureDiagnostics(networkObserver);
        final job = _HttpFailureJob(status, bytes, observe);
        final failure = _useIsolate ? await Isolate.run(job.run) : job.run();
        raw
          ..failureParseMs = parseWatch.elapsedMilliseconds
          ..failureSnippet = failure.snippet
          ..failureDecoded = failure.decoded;
        if (!probe && failure.error is AuthRequiredException) _notifyExpired();
        throw failure.error;
      }
      return raw;
    } on ForumException catch (error) {
      _report(
        raw,
        error: error,
        parseMs: raw.failureParseMs,
        snippet: raw.failureSnippet,
        decoded: raw.failureDecoded,
      );
      rethrow;
    } on DioException catch (error) {
      raw
        ..networkMs = watch.elapsedMilliseconds
        ..uri = error.requestOptions.uri;
      if (captureDiagnostics(networkObserver)) {
        raw.requestHeaders = error.requestOptions.headers;
      }
      _report(raw, error: error);
      final msg = switch (error.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => '连接超时，请检查网络后重试',
        DioExceptionType.connectionError => '无法连接 4D4Y 服务器，请检查网络连接',
        DioExceptionType.badCertificate => 'TLS 安全证书校验失败',
        _ => '网络请求失败，请稍后重试',
      };
      throw NetworkException(msg, error);
    } catch (error) {
      _report(raw, error: error);
      throw NetworkException('网络请求异常', error);
    } finally {
      detach?.call();
    }
  }

  static String _extractLoginError(String html) {
    final cdata = RegExp(
      r'<!\[CDATA\[(.*?)\]\]>',
      dotAll: true,
    ).firstMatch(html)?.group(1);
    final raw = (cdata ?? html)
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (raw.isEmpty) return '登录失败，请检查用户名、密码或安全提问';
    return raw.length > 120 ? '${raw.substring(0, 120)}…' : raw;
  }
}

final class _RawResponse {
  _RawResponse({required this.uri, required this.method, required this.probe});
  static int _next = 0;
  final String id = (++_next).toString();
  final DateTime at = DateTime.now().toUtc();
  final String method;
  final bool probe;
  Uri uri;
  int statusCode = 0, networkMs = 0, redirects = 0;
  int failureParseMs = 0, failureDecoded = 0;
  String failureSnippet = '';
  List<int> bytes = const [];
  String? contentEncoding, location;
  Map<String, Object?> requestHeaders = const {}, responseHeaders = const {};
}

final class _ParseJob<T> {
  _ParseJob(this.bytes, this.requireAuth, this.observe, this.parse);
  final List<int> bytes;
  final bool requireAuth, observe;
  final T Function(Document, String, int) parse;
  ({T value, String guard, String snippet, int decoded}) run() {
    final payload = isGzipBytes(bytes) ? gzip.decode(bytes) : bytes;
    final html = gbkCodec.decode(payload);
    final sample = observe ? _htmlSample(html) : '';
    var guard = 'skipped';
    try {
      final inspected = PageGuard.inspect(html, requireAuth: requireAuth);
      guard = inspected.identity == null
          ? 'authRequired'
          : 'authenticated(uid=${inspected.identity!.userId})';
      return (
        value: parse(inspected.document, guard, payload.length),
        guard: guard,
        snippet: sample,
        decoded: payload.length,
      );
    } catch (e, stack) {
      throw _ParseFailure(e, stack, guard, sample, payload.length);
    }
  }
}

final class _ParseFailure implements Exception {
  _ParseFailure(this.error, this.stack, this.guard, this.snippet, this.decoded);
  final Object error;
  final StackTrace stack;
  final String guard, snippet;
  final int decoded;
}

final _sensitiveMarkup = RegExp(
  r'<(script|style|textarea)\b[^>]*>[\s\S]*?(?:</\1\s*>|$)|<(?:input|form)\b[^>]*(?:>|$)',
  caseSensitive: false,
);
String _htmlSample(String html) {
  // Bound scrub work independently of the size of a downloaded page.
  final prefix = html.substring(0, html.length.clamp(0, 65536));
  return DiagnosticText.preview(
    prefix.replaceAll(_sensitiveMarkup, DiagnosticText.marker),
  );
}

final class _HttpFailureJob {
  _HttpFailureJob(this.status, this.bytes, this.observe);
  final int status;
  final List<int> bytes;
  final bool observe;
  ({ForumException error, String snippet, int decoded}) run() {
    final payload = isGzipBytes(bytes) ? gzip.decode(bytes) : bytes;
    final html = gbkCodec.decode(payload);
    final ForumException error = switch (status) {
      401 => const AuthRequiredException(),
      429 => const RateLimitedException(),
      _ when PageGuard.isCloudflareChallenge(html) =>
        const ChallengeRequiredException(),
      403 || 404 => ForbiddenException('HTTP $status'),
      _ when html.contains('logging.php?action=login') =>
        const AuthRequiredException(),
      _ => NetworkException('服务端错误 HTTP $status'),
    };
    return (
      error: error,
      snippet: observe ? _htmlSample(html) : '',
      decoded: payload.length,
    );
  }
}
