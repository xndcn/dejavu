import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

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
    final formPage = await _getRawHtml('logging.php?action=login');
    final formHashMatch = RegExp(
      r'name="formhash"\s+value="([0-9a-fA-F]{8})"',
    ).firstMatch(formPage);
    final formhash = formHashMatch?.group(1);
    if (formhash == null) {
      throw const ParseException('无法从登录页解析 formhash');
    }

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
    final html = decodeGbkResponse(
      response.bytes,
      contentEncoding: response.contentEncoding,
    );
    if (PageGuard.isCloudflareChallenge(html)) {
      throw const ChallengeRequiredException();
    }
    if (!html.contains('欢迎您回来')) {
      final errorMsg = _extractLoginError(html);
      throw AuthRequiredException(errorMsg);
    }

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
      final html = await _getRawHtml(
        'forumdisplay.php?fid=$discoveryBoardId&page=1',
      );
      final inspected = PageGuard.inspect(html, requireAuth: true);
      final identity = inspected.identity;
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
    final rawBytes = response.bytes;
    final encoding = response.contentEncoding;

    final result = await _runOffMain(() {
      final html = decodeGbkResponse(rawBytes, contentEncoding: encoding);
      final inspected = PageGuard.inspect(html, requireAuth: true);
      return DiscuzThreadListParser.parse(
        inspected.document,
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

    final rawBytes = response.bytes;
    final encoding = response.contentEncoding;
    final resolvedBase = baseUri;

    final page = await _runOffMain(() {
      final html = decodeGbkResponse(rawBytes, contentEncoding: encoding);
      final inspected = PageGuard.inspect(html, requireAuth: true);
      return DiscuzThreadPageParser.parse(
        inspected.document,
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
    final rawBytes = response.bytes;
    final encoding = response.contentEncoding;
    final resolvedBase = baseUri;

    final profile = await _runOffMain(() {
      final html = decodeGbkResponse(rawBytes, contentEncoding: encoding);
      final inspected = PageGuard.inspect(html, requireAuth: true);
      return DiscuzUserProfileParser.parse(
        inspected.document,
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
    final rawBytes = response.bytes;
    final encoding = response.contentEncoding;
    final buySellIds = Set<String>.of(_buySellBoards);

    final page = await _runOffMain(() {
      final html = decodeGbkResponse(rawBytes, contentEncoding: encoding);
      final inspected = PageGuard.inspect(html, requireAuth: true);
      return DiscuzUserThreadsParser.parse(
        inspected.document,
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

  Future<String> _getRawHtml(String path) async {
    final response = await _sendRequest(path);
    return decodeGbkResponse(
      response.bytes,
      contentEncoding: response.contentEncoding,
    );
  }

  Future<T> _runOffMain<T>(T Function() work) async {
    try {
      return _useIsolate ? await Isolate.run(work) : work();
    } on AuthRequiredException {
      _notifyExpired();
      rethrow;
    }
  }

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
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async {
    final abort = CancelToken();
    final detach = cancellation?.addListener(abort.cancel);
    try {
      final response = await _dio.request<List<int>>(
        path,
        data: data,
        cancelToken: abort,
        queryParameters: queryParameters,
        options: Options(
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

      if (status == 401) {
        _notifyExpired();
        throw const AuthRequiredException();
      }
      if (status == 429) {
        throw const RateLimitedException();
      }
      if (status == 403 || status == 404) {
        final peek = decodeGbkResponse(bytes, contentEncoding: encoding);
        if (PageGuard.isCloudflareChallenge(peek)) {
          throw const ChallengeRequiredException();
        }
        throw ForbiddenException('HTTP $status');
      }
      if (status >= 500) {
        final peek = decodeGbkResponse(bytes, contentEncoding: encoding);
        if (PageGuard.isCloudflareChallenge(peek)) {
          throw const ChallengeRequiredException();
        }
        if (peek.contains('logging.php?action=login')) {
          _notifyExpired();
          throw const AuthRequiredException();
        }
        throw NetworkException('服务端错误 HTTP $status');
      }

      return _RawResponse(
        statusCode: status,
        bytes: bytes,
        contentEncoding: encoding,
        location: location,
      );
    } on ForumException {
      rethrow;
    } on DioException catch (error) {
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
      throw NetworkException('网络请求异常', error);
    } finally {
      detach?.call();
    }
  }

  String _extractLoginError(String html) {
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
  const _RawResponse({
    required this.statusCode,
    required this.bytes,
    this.contentEncoding,
    this.location,
  });

  final int statusCode;
  final List<int> bytes;
  final String? contentEncoding;
  final String? location;
}
