import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:html/dom.dart';
import 'network_observer.dart';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:forum_core/forum_core.dart';

import 'forum_link_parser.dart';
import 'favorites_parser.dart';
import 'gbk.dart';
import 'inbox_parser.dart';
import 'login_form_parser.dart';
import 'http_client_factory.dart';
import 'http_timing.dart';
import 'request_timeouts.dart';
import 'timed_http_adapter.dart';
import 'markdown_compose_compiler.dart';
import 'my_activity_parser.dart';
import 'page_guard.dart';
import 'post_form_parser.dart';
import 'search_parser.dart';
import 'thread_list_parser.dart';
import 'thread_page_parser.dart';
import 'user_profile_parser.dart';
import 'user_threads_parser.dart';

/// Discuz! 7.2 adapter for 4D4Y (Discovery `fid=2` & Buy & Sell `fid=6`).
class Discuz7Adapter
    implements
        EntryForumAdapter,
        InboxForumAdapter,
        WritableForumAdapter,
        EditableForumAdapter,
        MyActivityForumAdapter,
        UserProfileAdapter,
        SearchForumAdapter,
        FavoriteForumAdapter,
        BoardCatalogSource,
        ForumLinkResolver,
        LoginFormAdapter,
        ChallengeBrowserAdapter {
  Discuz7Adapter({
    BoardCatalog? catalog,
    this.tradeEnabled,
    Uri? baseUri,
    CookieJar? cookieJar,
    String? cookieDirectory,
    HttpClientFactory? httpClientFactory,
    this.networkObserver,
    this.networkType,
    bool useIsolate = true,
  }) : catalog = catalog ?? siteBoardCatalog('4d4y'),
       baseUri = baseUri ?? Uri.parse('https://www.4d4y.com/forum/'),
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

  final DiscuzNetworkObserver? networkObserver;
  final HttpNetwork Function()? networkType;
  final Uri baseUri;
  final CookieJar _cookieJar;
  final bool _useIsolate;
  late final Dio _dio;

  final StreamController<SessionState> _sessionController =
      StreamController<SessionState>.broadcast();
  bool _expiredNotified = false;
  String? _cachedFormhash;
  LoginForm? _prefetchedLoginForm;

  @override
  final BoardCatalog catalog;
  final bool Function()? tradeEnabled;
  TradeExtension get _trade =>
      TradeExtension(catalog, enabled: tradeEnabled?.call() ?? true);
  @override
  String get siteId => catalog.siteId;

  @override
  String get displayName => catalog.displayName;

  @override
  ForumLinkTarget? resolveForumLink(String rawUrl) =>
      DiscuzForumLinkParser.parse(rawUrl, baseUri: baseUri);
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{
    ForumCapability.passwordLogin,
    ForumCapability.securityQuestion,
    ForumCapability.subforums,
    ForumCapability.hot,
    ForumCapability.digest,
    ForumCapability.userProfile,
    ForumCapability.search,
    ForumCapability.favorites,
    ForumCapability.posting,
    ForumCapability.editing,
    ForumCapability.myActivity,
  };

  @override
  Stream<SessionState> get sessionChanges => _sessionController.stream;

  @override
  Future<List<Board>> fetchBoards() async => catalog.roots;

  @override
  Future<Session> login(LoginRequest request) async =>
      (await loginWithPage(request, catalog.roots.first.id)).session;

  static const _challengeCookieNames = <String>{
    'cf_clearance',
    '__cf_bm',
    '__cflb',
  };

  @override
  Uri get challengeWebUri => baseUri;

  @override
  Future<void> importChallengeCookies(Map<String, String> cookies) async {
    final selected = <Cookie>[];
    for (final entry in cookies.entries) {
      if (!_challengeCookieNames.contains(entry.key) || entry.value.isEmpty) {
        continue;
      }
      selected.add(
        Cookie(entry.key, entry.value)
          ..domain = baseUri.host
          ..path = '/'
          ..secure = true
          ..httpOnly = true,
      );
    }
    if (selected.isNotEmpty) {
      await _cookieJar.saveFromResponse(baseUri, selected);
    }
  }

  @override
  Future<LoginForm> fetchLoginForm() async {
    final form = await _readLogin(
      await _sendRequest('logging.php?action=login'),
      DiscuzLoginFormParser.parse,
    );
    _prefetchedLoginForm = form;
    return form;
  }

  @override
  Future<RestoredEntry> loginWithPage(
    LoginRequest request,
    String boardId,
  ) async {
    var form = _prefetchedLoginForm;
    _prefetchedLoginForm = null;
    form ??= await _readLogin<LoginForm>(
      await _sendRequest('logging.php?action=login'),
      DiscuzLoginFormParser.parse,
    );
    if (form.captchaRequired) {
      throw const ChallengeRequiredException(
        '登录需要图形验证码，请稍后重试（连续失败冷却后会自动消失）',
        null,
        ChallengeKind.loginCaptcha,
      );
    }
    if (form.formhash.isEmpty) {
      throw const ParseException('无法从登录页解析 formhash');
    }

    final passwordMd5 = md5.convert(utf8.encode(request.password)).toString();
    final body = encodeGbkFormBody(<String, String>{
      if (form.sid.isNotEmpty) 'sid': form.sid,
      'formhash': form.formhash,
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
      if (DiscuzLoginFormParser.isLoginStrike(html)) {
        throw const RateLimitedException('登录失败次数过多，请 15 分钟后再试');
      }
      if (!html.contains('欢迎您回来')) {
        if (DiscuzLoginFormParser.requiresCaptchaResponse(html)) {
          throw const ChallengeRequiredException(
            '登录需要图形验证码，请稍后重试（连续失败冷却后会自动消失）',
            null,
            ChallengeKind.loginCaptcha,
          );
        }
        final errorMsg = _extractLoginError(html);
        throw AuthRequiredException(errorMsg);
      }
    });
    _expiredNotified = false;
    final restored = await restoreSessionWithPage(boardId);
    if (restored != null) return restored;
    return (
      session: Session(
        siteId: siteId,
        userId: '0',
        username: request.username,
        restoredAt: DateTime.now().toUtc(),
      ),
      page: null,
    );
  }

  @override
  Future<Session?> restoreSession() async =>
      (await _restore(catalog.roots.first.id, includePage: false))?.session;

  @override
  Future<RestoredEntry?> restoreSessionWithPage(String boardId) =>
      _restore(boardId, includePage: true);

  Future<RestoredEntry?> _restore(
    String boardId, {
    required bool includePage,
  }) async {
    if (!catalog.boards.any((b) => b.id == boardId)) {
      throw ForbiddenException('暂不支持的版块 fid=$boardId');
    }
    try {
      final response = await _sendRequest(
        'forumdisplay.php',
        queryParameters: {'fid': boardId, 'page': '1'},
      );
      final parseList = includePage && response.redirects == 0;
      final isBuySell = _trade.applies(boardId);
      final parsed = await _parse(response, (doc, guard, _) {
        final identity = PageGuard.identityFromDocument(doc);
        ThreadListPage? page;
        if (parseList && identity != null) {
          // A redirect or a permission page can still have a valid #umenu.
          final list = DiscuzThreadListParser.parse(
            doc,
            boardId: boardId,
            requestedPage: 1,
            mode: ThreadListMode.latest,
            isBuySellSection: isBuySell,
          );
          if (list.page == 1 && list.threads.isNotEmpty) page = list;
        }
        return (identity: identity, page: page);
      }, notifyExpired: includePage);
      final identity = parsed.identity;
      if (identity == null) return null;
      _expiredNotified = false;
      return (
        session: Session(
          siteId: siteId,
          userId: identity.userId,
          username: identity.username,
          restoredAt: DateTime.now().toUtc(),
        ),
        page: parsed.page,
      );
    } on AuthRequiredException {
      return null;
    }
  }

  final _hints = StreamController<InboxHint>.broadcast();
  int _hintSequence = 0;
  InboxHint? _latest;
  @override
  InboxHint? get latestInboxHint => _latest;
  @override
  Stream<InboxHint> get inboxHints => _hints.stream;

  @override
  Future<InboxPage<ConversationSummary>> fetchConversations(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    final response = await _sendRequest(
      'pm.php?filter=privatepm&page=$page',
      cancellation: cancellation,
    );
    return _parse(
      response,
      (doc, _, _) => InboxParser.conversations(doc, owner, page),
    );
  }

  @override
  Future<InboxPage<ThreadNotice>> fetchThreadNotices(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    final response = await _sendRequest(
      'notice.php?filter=threads&page=$page',
      cancellation: cancellation,
    );
    return _parse(
      response,
      (doc, _, _) => InboxParser.notices(doc, owner, page),
      consumes: _HintKind.replies,
    );
  }

  @override
  Future<SystemNoticePage> fetchSystemNotices(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    final response = await _sendRequest(
      'notice.php?filter=systempm&page=$page',
      cancellation: cancellation,
    );
    return _parse(
      response,
      (doc, _, _) => InboxParser.systemNotices(doc, owner, page),
      consumes: _HintKind.systems,
    );
  }

  @override
  Future<PrivateConversation> fetchConversation(
    String owner,
    String uid, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    if (owner == uid || !RegExp(r'^[1-9]\d*$').hasMatch(uid)) {
      throw ArgumentError('无效收件人');
    }
    final response = await _sendRequest(
      'pm.php?uid=$uid&daterange=5&page=$page',
      cancellation: cancellation,
    );
    return _parse(
      response,
      (doc, _, _) => InboxParser.conversation(doc, owner, uid, page),
    );
  }

  @override
  Future<PrivateMessage> sendPrivateMessage(
    PrivateReplyTarget target,
    String markdown, {
    ForumCancellation? cancellation,
  }) async {
    if (target is! DiscuzReplyTarget ||
        target.owner == target.uid ||
        !RegExp(r'^[1-9]\d*$').hasMatch(target.uid)) {
      throw ArgumentError('无效收件人');
    }
    if (inspectGbkCompatibility(markdown).hasAstralEmoji) {
      throw const FormatException('论坛无法完整保存部分表情，请移除后再发送');
    }
    final compiled = MarkdownComposeCompiler.compileToBbcode(markdown.trim());
    if (compiled.bbcode.trim().isEmpty ||
        compiled.unresolvedAttachmentIds.isNotEmpty ||
        RegExp(
          r'(?:file|attach|data):[/\w]|\[attach(?:img)?\]',
          caseSensitive: false,
        ).hasMatch(compiled.bbcode)) {
      throw const FormatException('请检查消息内容，配图仅支持图片网址');
    }
    final response = await _sendRequest(
      'pm.php?action=send&uid=${target.uid}&pmsubmit=yes&infloat=yes&inajax=1',
      method: 'POST',
      followRedirects: false,
      cancellation: cancellation,
      data: encodeGbkFormBody({
        'formhash': target.hash,
        'handlekey': 'pmreply',
        'lastdaterange': target.date,
        'message': compiled.bbcode,
      }, preserveBmpEntities: true),
      contentType: 'application/x-www-form-urlencoded',
    );
    return _readAjaxMutation(response, InboxParser.receipt);
  }

  static bool _privateUri(Uri uri) => uri.pathSegments.any(
    (s) => const {'pm.php', 'notice.php'}.contains(s.toLowerCase()),
  );

  @override
  Future<void> logout() async {
    _cachedFormhash = null;
    _latest = null;
    _hintSequence = _RawResponse._next;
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
    if (!catalog.boards.any((b) => b.id == boardId)) {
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

    final isBuySell = _trade.applies(boardId);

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
    catalog.register(result.subforums);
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
    ForumCancellation? cancellation,
  }) async {
    final numeric = int.tryParse(userId);
    if (numeric == null || numeric <= 0) {
      throw ArgumentError.value(userId, 'userId', 'must be a positive integer');
    }
    final path = (pagePath != null && pagePath.isNotEmpty)
        ? pagePath
        : 'search.php?srchuid=$userId&srchfid=all&srchfrom=0&searchsubmit=yes';
    final response = await _sendRequest(path, cancellation: cancellation);
    final buySellIds = {
      for (final b in catalog.boards)
        if (_trade.applies(b.id)) b.id,
    };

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
  Future<ForumSearchPage> searchThreads(
    ForumSearchQuery query, {
    ForumCancellation? cancellation,
  }) async {
    final keyword = query.keyword.trim();
    final authorName = query.authorName?.trim() ?? '';
    if ((query.pagePath == null || query.pagePath!.trim().isEmpty) &&
        keyword.isEmpty &&
        authorName.isEmpty) {
      return ForumSearchPage(
        items: const <ThreadSummary>[],
        totalCount: 0,
        searchType: query.searchType,
      );
    }

    final buySellIds = <String>{
      for (final b in catalog.boards)
        if (_trade.applies(b.id)) b.id,
    };

    _RawResponse response;
    final pagePath = query.pagePath?.trim();
    if (pagePath != null && pagePath.isNotEmpty) {
      response = await _sendRequest(pagePath, cancellation: cancellation);
    } else {
      var formhash = _cachedFormhash;
      if (formhash == null || formhash.isEmpty) {
        final searchFormResp = await _sendRequest(
          'search.php',
          cancellation: cancellation,
        );
        formhash = await _parse(searchFormResp, (document, _, _) {
          final input = document.querySelector('input[name="formhash"]');
          final value = input?.attributes['value']?.trim();
          if (value != null && value.isNotEmpty) return value;
          return DiscuzSearchParser.extractFormhash(document.outerHtml);
        });
        if (formhash != null && formhash.isNotEmpty) {
          _cachedFormhash = formhash;
        }
      }
      if (cancellation?.isCancelled == true) {
        throw const NetworkException('搜索请求已取消');
      }
      final orderby = switch (query.sort) {
        ThreadListSort.lastPost => 'lastpost',
        ThreadListSort.dateline => 'dateline',
        ThreadListSort.replies => 'replies',
        ThreadListSort.views => 'views',
      };
      final srchtype = switch (query.searchType) {
        ForumSearchType.title => 'title',
        ForumSearchType.fulltext => 'fulltext',
      };
      final srchfilter = switch (query.filter) {
        ForumSearchFilter.all => 'all',
        ForumSearchFilter.digest => 'digest',
        ForumSearchFilter.top => 'top',
      };
      final srchfrom = query.days > 0 ? '${query.days * 86400}' : '0';
      final srchfid =
          (query.boardId != null &&
              query.boardId!.trim().isNotEmpty &&
              query.boardId!.trim().toLowerCase() != 'all')
          ? query.boardId!.trim()
          : 'all';
      final body = encodeGbkFormBody(<String, String>{
        if (formhash != null && formhash.isNotEmpty) 'formhash': formhash,
        'srchtxt': keyword,
        'srchtype': srchtype,
        'searchsubmit': 'true',
        'srchuname': authorName,
        'srchfilter': srchfilter,
        'srchfid[]': srchfid,
        'srchfrom': srchfrom,
        'before': '',
        'orderby': orderby,
        'ascdesc': 'desc',
      });
      response = await _sendRequest(
        'search.php',
        method: 'POST',
        data: body,
        contentType: 'application/x-www-form-urlencoded',
        followRedirects: false,
        cancellation: cancellation,
      );
      final redirectLocation = response.location?.trim();
      if (response.statusCode >= 300 &&
          response.statusCode < 400 &&
          redirectLocation != null &&
          redirectLocation.isNotEmpty) {
        if (cancellation?.isCancelled == true) {
          throw const NetworkException('搜索请求已取消');
        }
        final targetUri = baseUri.resolve(redirectLocation);
        if (targetUri.scheme != baseUri.scheme ||
            targetUri.host != baseUri.host ||
            targetUri.port != baseUri.port) {
          throw const ParseException('搜索跳转地址超出当前站点范围');
        }
        response = await _sendRequest(
          redirectLocation,
          cancellation: cancellation,
        );
      }
    }

    final firstPass = await _parse(response, (document, _, _) {
      final refresh = DiscuzSearchParser.extractRefreshTarget(document);
      if (refresh != null && refresh.isNotEmpty) {
        return (refresh: refresh, page: null as ForumSearchPage?);
      }
      return (
        refresh: null as String?,
        page: DiscuzSearchParser.parse(
          document,
          buySellBoardIds: buySellIds,
          searchType: query.searchType,
        ),
      );
    });

    if (firstPass.refresh != null) {
      if (cancellation?.isCancelled == true) {
        throw const NetworkException('搜索请求已取消');
      }
      final followed = await _sendRequest(
        firstPass.refresh!,
        cancellation: cancellation,
      );
      final page = await _parse(
        followed,
        (document, _, _) => DiscuzSearchParser.parse(
          document,
          buySellBoardIds: buySellIds,
          searchType: query.searchType,
        ),
      );
      _expiredNotified = false;
      return page;
    }

    _expiredNotified = false;
    return firstPass.page ??
        ForumSearchPage(
          items: const <ThreadSummary>[],
          totalCount: 0,
          searchType: query.searchType,
        );
  }

  @override
  Future<({String threadId, int? page})?> resolvePostLocation(
    String postId, {
    ForumCancellation? cancellation,
  }) async {
    final cleanPid = postId.trim();
    if (cleanPid.isEmpty) return null;
    final response = await _sendRequest(
      'gotopost.php',
      queryParameters: <String, String>{'pid': cleanPid},
      followRedirects: false,
      cancellation: cancellation,
    );
    final location = response.location ?? response.uri.toString();
    final parsed = DiscuzSearchParser.parsePostLocation(location);
    if (parsed != null) return parsed;
    // Some Discuz setups return an HTML page with a meta-refresh or redirect link.
    if (response.bytes.isNotEmpty) {
      return _parse(response, (document, _, _) {
        for (final meta in document.querySelectorAll('meta[http-equiv]')) {
          final loc = DiscuzSearchParser.parsePostLocation(
            meta.attributes['content'] ?? '',
          );
          if (loc != null) return loc;
        }
        final link = document.querySelector('a[href*="viewthread.php"]');
        if (link != null) {
          return DiscuzSearchParser.parsePostLocation(
            link.attributes['href'] ?? '',
          );
        }
        return null;
      });
    }
    return null;
  }

  @override
  Future<FavoriteThreadsPage> fetchFavoriteThreads({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async {
    final trimmedPath = pagePath?.trim();
    if (trimmedPath == null || trimmedPath.isEmpty) {
      if (page < 1) {
        throw ArgumentError.value(page, 'page', 'must be >= 1');
      }
    }
    final response = (trimmedPath != null && trimmedPath.isNotEmpty)
        ? await _sendRequest(trimmedPath, cancellation: cancellation)
        : await _sendRequest(
            'my.php',
            cancellation: cancellation,
            queryParameters: <String, String>{
              'item': 'favorites',
              'type': 'thread',
              if (page > 1) 'page': '$page',
            },
          );

    final result = await _parse(response, (document, _, _) {
      return DiscuzFavoritesParser.parseList(document, requestedPage: page);
    });
    _expiredNotified = false;
    return result;
  }

  @override
  Future<void> addThreadFavorite(
    String threadId, {
    ForumCancellation? cancellation,
  }) async {
    final normalizedTid = threadId.trim();
    if (normalizedTid.isEmpty || int.tryParse(normalizedTid) == null) {
      throw ArgumentError.value(threadId, 'threadId', 'must be numeric');
    }
    final response = await _sendRequest(
      'my.php',
      cancellation: cancellation,
      queryParameters: <String, String>{
        'item': 'favorites',
        'tid': normalizedTid,
        'inajax': '1',
        'ajaxtarget': 'favorite_msg',
      },
    );
    await _readAjaxMutation(response, (html) {
      DiscuzFavoritesParser.verifyAddResponse(html);
    });
    _expiredNotified = false;
  }

  @override
  Future<void> removeThreadFavorite(
    String threadId, {
    String? favId,
    ForumCancellation? cancellation,
  }) async {
    final normalizedTid = threadId.trim();
    if (normalizedTid.isEmpty || int.tryParse(normalizedTid) == null) {
      throw ArgumentError.value(threadId, 'threadId', 'must be numeric');
    }
    final targetId = (favId != null && favId.trim().isNotEmpty)
        ? favId.trim()
        : normalizedTid;

    // First try Discuz! 7.2 lightweight AJAX endpoint confirmed in live responses.
    final ajaxResponse = await _sendRequest(
      'my.php',
      cancellation: cancellation,
      queryParameters: <String, String>{
        'item': 'favorites',
        'action': 'remove',
        'tid': normalizedTid,
        'inajax': '1',
        'ajaxtarget': 'favorite_msg',
      },
    );
    final removedByAjax = await _readAjaxMutation<bool>(ajaxResponse, (html) {
      if (PageGuard.isCloudflareChallenge(html)) {
        throw const ChallengeRequiredException();
      }
      try {
        return DiscuzFavoritesParser.verifyRemoveResponse(
          html,
          threadId: targetId,
        );
      } on ParseException {
        return false;
      }
    });
    if (removedByAjax) {
      _expiredNotified = false;
      return;
    }

    // Fallback to the standard form POST on `my.php?item=favorites&type=thread`
    // with `formhash`, `favsubmit=true`, and `delete[]=<tid>` (retry once if formhash expired).
    for (var attempt = 0; attempt < 2; attempt++) {
      if (cancellation?.isCancelled == true) {
        throw const NetworkException('取消收藏请求已取消');
      }
      final formhash = await _ensureFormhash(
        forceRefresh: attempt > 0,
        cancellation: cancellation,
      );
      if (formhash == null || formhash.isEmpty) {
        throw const ParseException('无法获取收藏表单校验串 (formhash)');
      }
      final body = encodeGbkFormBody(<String, String>{
        'formhash': formhash,
        'delete[]': targetId,
        'favsubmit': 'true',
      });
      final postResponse = await _sendRequest(
        'my.php?item=favorites&type=thread',
        method: 'POST',
        data: body,
        contentType: 'application/x-www-form-urlencoded',
        cancellation: cancellation,
      );
      final confirmed = await _readAjaxMutation<bool>(postResponse, (html) {
        return DiscuzFavoritesParser.verifyRemoveResponse(
          html,
          threadId: targetId,
        );
      });
      if (confirmed) {
        _expiredNotified = false;
        return;
      }
      _cachedFormhash = null;
    }
    throw const ParseException('取消收藏失败：表单验证串失效');
  }

  @override
  Future<ComposeFormSpec> prepareNewThread(
    String boardId, {
    ForumCancellation? cancellation,
  }) async {
    final normalizedFid = boardId.trim();
    if (normalizedFid.isEmpty || int.tryParse(normalizedFid) == null) {
      throw ArgumentError.value(boardId, 'boardId', 'must be numeric');
    }
    final response = await _sendRequest(
      'post.php',
      cancellation: cancellation,
      queryParameters: <String, String>{
        'action': 'newthread',
        'fid': normalizedFid,
      },
    );
    final spec = await _parse(response, (document, _, _) {
      return DiscuzPostFormParser.parseForm(
        document,
        fallbackBoardId: normalizedFid,
      );
    });
    if (spec.requiresVerification) {
      throw const ChallengeRequiredException(
        '该版块当前要求填写验证码或验证问答，暂不支持客户端直发，请在浏览器中发帖',
      );
    }
    _expiredNotified = false;
    return spec;
  }

  @override
  Future<ComposeFormSpec> prepareReply(
    String threadId, {
    String? boardId,
    String? targetPostId,
    ReplyTargetMode? mode,
    ForumCancellation? cancellation,
  }) async {
    final normalizedTid = threadId.trim();
    if (normalizedTid.isEmpty || int.tryParse(normalizedTid) == null) {
      throw ArgumentError.value(threadId, 'threadId', 'must be numeric');
    }
    final query = <String, String>{
      'action': 'reply',
      if (boardId != null && boardId.trim().isNotEmpty) 'fid': boardId.trim(),
      'tid': normalizedTid,
    };
    final pid = targetPostId?.trim();
    if (pid != null && pid.isNotEmpty) {
      if (mode == ReplyTargetMode.quote) {
        query['repquote'] = pid;
      } else {
        query['reppost'] = pid;
      }
    }
    final response = await _sendRequest(
      'post.php',
      cancellation: cancellation,
      queryParameters: query,
    );
    final spec = await _parse(response, (document, _, _) {
      return DiscuzPostFormParser.parseForm(
        document,
        fallbackBoardId: boardId,
        fallbackThreadId: normalizedTid,
      );
    });
    if (spec.requiresVerification) {
      throw const ChallengeRequiredException(
        '当前回帖需要填写验证码或验证问答，暂不支持客户端直发，请在浏览器中回复',
      );
    }
    _expiredNotified = false;
    return spec;
  }

  @override
  Future<UploadedAttachment> uploadImage(
    UploadImageRequest request, {
    TransferProgressCallback? onProgress,
    ForumCancellation? cancellation,
  }) async {
    if (request.bytes.isEmpty) {
      throw ArgumentError.value(request.bytes, 'bytes', 'must not be empty');
    }
    if (request.uploadUid.trim().isEmpty || request.uploadHash.trim().isEmpty) {
      throw const ForbiddenException('当前页面未提供图片上传凭证，请刷新表单后重试');
    }
    final formData = FormData.fromMap(<String, Object?>{
      'uid': request.uploadUid.trim(),
      'hash': request.uploadHash.trim(),
      // Small chunks, so progress and stall detection see each step.
      'Filedata': MultipartFile.fromStream(
        () => _uploadChunks(request.bytes),
        request.bytes.length,
        filename: request.filename,
        contentType: DioMediaType.parse(request.mimeType),
      ),
    });
    final response = await _sendRequest(
      'misc.php',
      method: 'POST',
      queryParameters: const <String, String>{
        'action': 'swfupload',
        'operation': 'upload',
        'simple': '1',
        'type': 'image',
      },
      data: formData,
      followRedirects: false,
      cancellation: cancellation,
      onSendProgress: onProgress,
      timeouts: RequestTimeouts.upload,
    );
    final uploaded = await _readAjaxMutation<UploadedAttachment>(response, (
      body,
    ) {
      if (RegExp(r'(?:请先|尚未|没有|未|重新)登[录陆]|登录后').hasMatch(body) &&
          !body.contains('DISCUZUPLOAD|')) {
        throw const AuthRequiredException();
      }
      return DiscuzPostFormParser.parseUploadResponse(body);
    });
    _expiredNotified = false;
    return uploaded;
  }

  static Stream<List<int>> _uploadChunks(List<int> bytes) async* {
    const size = 16 << 10;
    for (var start = 0; start < bytes.length; start += size) {
      final end = math.min(start + size, bytes.length);
      yield bytes is Uint8List
          ? Uint8List.sublistView(bytes, start, end)
          : bytes.sublist(start, end);
    }
  }

  @override
  Future<PostSubmitResult> createReply(
    ReplyRequest request, {
    ForumCancellation? cancellation,
  }) async {
    final normalizedTid = request.threadId.trim();
    if (normalizedTid.isEmpty || int.tryParse(normalizedTid) == null) {
      throw ArgumentError.value(
        request.threadId,
        'threadId',
        'must be numeric',
      );
    }
    final targetPid = request.target?.postId ?? request.replyToPostId;
    final spec =
        request.formSpec ??
        await prepareReply(
          normalizedTid,
          boardId: request.boardId,
          targetPostId: targetPid,
          mode: targetPid != null ? request.targetMode : null,
          cancellation: cancellation,
        );
    if (spec.requiresVerification) {
      throw const ChallengeRequiredException(
        '当前回帖需要填写验证码或验证问答，暂不支持客户端直发，请在浏览器中回复',
      );
    }

    final effectiveBoardId = spec.boardId ?? request.boardId ?? '';
    final prefix = (targetPid != null && targetPid.isNotEmpty)
        ? MarkdownComposeCompiler.buildNoticePrefix(
            mode: request.targetMode,
            serverNoticeTrimStr: spec.noticeTrimStr,
            target: request.target,
            threadId: normalizedTid,
            baseUri: baseUri,
          )
        : '';
    final fullMessage = '$prefix${request.body}'.trim();

    final fields = <String, String>{
      'formhash': spec.formhash,
      'posttime': spec.posttime,
      'wysiwyg': '0',
      'noticeauthor': spec.noticeAuthor ?? '',
      'noticetrimstr': spec.noticeTrimStr ?? '',
      'noticeauthormsg': spec.noticeAuthorMsg ?? '',
      'subject': request.subject,
      'message': fullMessage,
      if (request.options.useSignature) 'usesig': '1',
      if (request.options.watchReplies) 'attention_add': '1',
      if (request.options.disableUrlParse) 'parseurloff': '1',
      if (request.options.disableSmilies) 'smileyoff': '1',
    };
    for (final entry in request.attachmentDescriptions.entries) {
      final aid = entry.key.trim();
      if (aid.isEmpty) continue;
      fields['attachnew[$aid][description]'] = entry.value;
    }

    final actionPath = (spec.actionUrl != null && spec.actionUrl!.isNotEmpty)
        ? spec.actionUrl!
        : 'post.php?action=reply'
              '${effectiveBoardId.isNotEmpty ? '&fid=$effectiveBoardId' : ''}'
              '&tid=$normalizedTid&extra=&replysubmit=yes';

    final response = await _sendRequest(
      actionPath,
      method: 'POST',
      data: encodeGbkFormBody(fields, preserveBmpEntities: true),
      contentType: 'application/x-www-form-urlencoded',
      followRedirects: false,
      cancellation: cancellation,
    );

    final result = await _parseSubmitResult(
      response,
      fallbackThreadId: normalizedTid,
      fallbackBoardId: effectiveBoardId.isNotEmpty ? effectiveBoardId : null,
    );
    _expiredNotified = false;
    return result;
  }

  @override
  Future<PostSubmitResult> createThread(
    CreateThreadRequest request, {
    ForumCancellation? cancellation,
  }) async {
    final normalizedFid = request.boardId.trim();
    if (normalizedFid.isEmpty || int.tryParse(normalizedFid) == null) {
      throw ArgumentError.value(request.boardId, 'boardId', 'must be numeric');
    }
    final trimmedTitle = request.title.trim();
    if (trimmedTitle.isEmpty) {
      throw const ForbiddenException('请输入主题标题');
    }
    final spec =
        request.formSpec ??
        await prepareNewThread(normalizedFid, cancellation: cancellation);
    if (spec.requiresVerification) {
      throw const ChallengeRequiredException(
        '该版块当前要求填写验证码或验证问答，暂不支持客户端直发，请在浏览器中发帖',
      );
    }
    final selectedType = request.typeId?.trim() ?? '';
    if (spec.typeRequired && (selectedType.isEmpty || selectedType == '0')) {
      throw const ForbiddenException('该版块要求选择主题分类后才能发布');
    }

    final fields = <String, String>{
      'formhash': spec.formhash,
      'posttime': spec.posttime,
      'wysiwyg': '0',
      'typeid': selectedType.isEmpty ? '0' : selectedType,
      'subject': trimmedTitle,
      'message': request.body.trim(),
      if (request.options.useSignature) 'usesig': '1',
      if (request.options.watchReplies) 'attention_add': '1',
      if (request.options.reverseOrder) 'ordertype': '1',
      if (request.options.disableUrlParse) 'parseurloff': '1',
      if (request.options.disableSmilies) 'smileyoff': '1',
    };
    for (final entry in request.attachmentDescriptions.entries) {
      final aid = entry.key.trim();
      if (aid.isEmpty) continue;
      fields['attachnew[$aid][description]'] = entry.value;
    }

    final actionPath = (spec.actionUrl != null && spec.actionUrl!.isNotEmpty)
        ? spec.actionUrl!
        : 'post.php?action=newthread&fid=$normalizedFid&extra=&topicsubmit=yes';

    final response = await _sendRequest(
      actionPath,
      method: 'POST',
      data: encodeGbkFormBody(fields, preserveBmpEntities: true),
      contentType: 'application/x-www-form-urlencoded',
      followRedirects: false,
      cancellation: cancellation,
    );

    final result = await _parseSubmitResult(
      response,
      fallbackBoardId: normalizedFid,
    );
    _expiredNotified = false;
    return result;
  }

  @override
  Future<ComposeFormSpec> prepareEditPost({
    required String threadId,
    required String postId,
    String? boardId,
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    final normalizedTid = threadId.trim();
    final normalizedPid = postId.trim();
    if (normalizedTid.isEmpty || int.tryParse(normalizedTid) == null) {
      throw ArgumentError.value(threadId, 'threadId', 'must be numeric');
    }
    if (normalizedPid.isEmpty || int.tryParse(normalizedPid) == null) {
      throw ArgumentError.value(postId, 'postId', 'must be numeric');
    }
    final safePage = page < 1 ? 1 : page;
    final query = <String, String>{
      'action': 'edit',
      if (boardId != null && boardId.trim().isNotEmpty) 'fid': boardId.trim(),
      'tid': normalizedTid,
      'pid': normalizedPid,
      'page': '$safePage',
    };
    final response = await _sendRequest(
      'post.php',
      cancellation: cancellation,
      queryParameters: query,
    );
    final spec = await _parse(response, (document, _, _) {
      return DiscuzPostFormParser.parseForm(
        document,
        fallbackBoardId: boardId,
        fallbackThreadId: normalizedTid,
        fallbackPostId: normalizedPid,
        fallbackPage: safePage,
      );
    });
    if (spec.requiresVerification) {
      throw const ChallengeRequiredException(
        '当前编辑需要填写验证码或验证问答，暂不支持客户端直改，请在浏览器中编辑',
      );
    }
    _expiredNotified = false;
    return spec;
  }

  @override
  Future<PostSubmitResult> editPost(
    EditPostRequest request, {
    ForumCancellation? cancellation,
  }) async {
    final normalizedTid = request.threadId.trim();
    final normalizedPid = request.postId.trim();
    if (normalizedTid.isEmpty || int.tryParse(normalizedTid) == null) {
      throw ArgumentError.value(
        request.threadId,
        'threadId',
        'must be numeric',
      );
    }
    if (normalizedPid.isEmpty || int.tryParse(normalizedPid) == null) {
      throw ArgumentError.value(request.postId, 'postId', 'must be numeric');
    }
    final spec =
        request.formSpec ??
        await prepareEditPost(
          threadId: normalizedTid,
          postId: normalizedPid,
          boardId: request.boardId.trim().isNotEmpty ? request.boardId : null,
          page: request.page,
          cancellation: cancellation,
        );
    if (spec.requiresVerification) {
      throw const ChallengeRequiredException(
        '当前编辑需要填写验证码或验证问答，暂不支持客户端直改，请在浏览器中编辑',
      );
    }
    final effectiveBoardId = (spec.boardId ?? request.boardId).trim();
    final effectivePage = spec.page ?? (request.page < 1 ? 1 : request.page);
    if (!request.deletePost) {
      if (spec.isFirstPost && request.subject.trim().isEmpty) {
        throw const ForbiddenException('请输入主题标题');
      }
      final selectedType = request.typeId?.trim() ?? '';
      if (spec.isFirstPost &&
          spec.typeRequired &&
          (selectedType.isEmpty || selectedType == '0')) {
        throw const ForbiddenException('该版块要求选择主题分类后才能保存');
      }
    }

    final entries = <MapEntry<String, String>>[
      MapEntry<String, String>('formhash', spec.formhash),
      MapEntry<String, String>('posttime', spec.posttime),
      const MapEntry<String, String>('wysiwyg', '0'),
      MapEntry<String, String>('fid', effectiveBoardId),
      MapEntry<String, String>('tid', normalizedTid),
      MapEntry<String, String>('pid', normalizedPid),
      MapEntry<String, String>('page', '$effectivePage'),
      if (spec.isFirstPost && (request.typeId?.trim().isNotEmpty ?? false))
        MapEntry<String, String>('typeid', request.typeId!.trim()),
      MapEntry<String, String>('subject', request.subject.trim()),
      MapEntry<String, String>('message', request.body.trim()),
      if (request.deletePost) const MapEntry<String, String>('delete', '1'),
      if (request.options.useSignature)
        const MapEntry<String, String>('usesig', '1'),
      if (request.options.reverseOrder && spec.isFirstPost)
        const MapEntry<String, String>('ordertype', '1'),
      if (request.options.disableUrlParse)
        const MapEntry<String, String>('parseurloff', '1'),
      if (request.options.disableSmilies)
        const MapEntry<String, String>('smileyoff', '1'),
    ];
    for (final entry in request.attachmentDescriptions.entries) {
      final aid = entry.key.trim();
      if (aid.isEmpty) continue;
      entries.add(
        MapEntry<String, String>('attachnew[$aid][description]', entry.value),
      );
    }
    for (final aidRaw in request.deleteAttachmentIds) {
      final aid = aidRaw.trim();
      if (aid.isEmpty) continue;
      entries.add(MapEntry<String, String>('attachdel[]', aid));
    }

    final actionPath = (spec.actionUrl != null && spec.actionUrl!.isNotEmpty)
        ? spec.actionUrl!
        : 'post.php?action=edit&extra=&editsubmit=yes&mod=';

    final response = await _sendRequest(
      actionPath,
      method: 'POST',
      data: encodeGbkFormEntries(entries, preserveBmpEntities: true),
      contentType: 'application/x-www-form-urlencoded',
      followRedirects: false,
      cancellation: cancellation,
    );

    final result = await _parseSubmitResult(
      response,
      fallbackThreadId: normalizedTid,
      fallbackBoardId: effectiveBoardId.isNotEmpty ? effectiveBoardId : null,
    );
    _expiredNotified = false;
    return result;
  }

  @override
  Future<MyThreadsPage> fetchMyThreads({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final targetPath = (pagePath != null && pagePath.trim().isNotEmpty)
        ? pagePath.trim()
        : 'my.php?item=threads${safePage > 1 ? '&page=$safePage' : ''}';
    final response = await _sendRequest(targetPath, cancellation: cancellation);
    final parsed = await _parse(response, (document, _, _) {
      return DiscuzMyActivityParser.parseThreads(
        document,
        requestedPage: safePage,
      );
    });
    _expiredNotified = false;
    return parsed;
  }

  @override
  Future<MyPostsPage> fetchMyPosts({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final targetPath = (pagePath != null && pagePath.trim().isNotEmpty)
        ? pagePath.trim()
        : 'my.php?item=posts${safePage > 1 ? '&page=$safePage' : ''}';
    final response = await _sendRequest(targetPath, cancellation: cancellation);
    final parsed = await _parse(response, (document, _, _) {
      return DiscuzMyActivityParser.parsePosts(
        document,
        requestedPage: safePage,
      );
    });
    _expiredNotified = false;
    return parsed;
  }

  Future<PostSubmitResult> _parseSubmitResult(
    _RawResponse response, {
    String? fallbackThreadId,
    String? fallbackBoardId,
  }) async {
    final location = response.location;
    if ((response.statusCode == 301 || response.statusCode == 302) &&
        location != null &&
        location.isNotEmpty) {
      _report(response, guard: 'redirect');
      return DiscuzPostFormParser.parseSubmitResponse(
        document: null,
        locationHeader: location,
        finalUri: response.uri.toString(),
        fallbackThreadId: fallbackThreadId,
        fallbackBoardId: fallbackBoardId,
      );
    }
    return _parse(response, (document, _, _) {
      return DiscuzPostFormParser.parseSubmitResponse(
        document: document,
        locationHeader: location,
        finalUri: response.uri.toString(),
        fallbackThreadId: fallbackThreadId,
        fallbackBoardId: fallbackBoardId,
      );
    });
  }

  Future<String?> _ensureFormhash({
    bool forceRefresh = false,
    ForumCancellation? cancellation,
  }) async {
    if (!forceRefresh &&
        _cachedFormhash != null &&
        _cachedFormhash!.isNotEmpty) {
      return _cachedFormhash;
    }
    final resp = await _sendRequest(
      'my.php?item=favorites&type=thread',
      cancellation: cancellation,
    );
    final extracted = await _parse(resp, (document, _, _) {
      final input = document.querySelector('input[name="formhash"]');
      final value = input?.attributes['value']?.trim();
      if (value != null && value.isNotEmpty) return value;
      return DiscuzSearchParser.extractFormhash(document.outerHtml);
    });
    if (extracted != null && extracted.isNotEmpty) {
      _cachedFormhash = extracted;
    }
    return extracted;
  }

  Future<T> _readAjaxMutation<T>(
    _RawResponse response,
    T Function(String html) inspect,
  ) async {
    final watch = Stopwatch()..start();
    final bytes = response.bytes;
    final observe = captureDiagnostics(networkObserver);
    ({T value, int decoded, String snippet, String? formhash}) read() {
      final payload = isGzipBytes(bytes) ? gzip.decode(bytes) : bytes;
      final html = gbkCodec.decode(payload);
      final snippet = observe ? _htmlSample(html) : '';
      if (PageGuard.isCloudflareChallenge(html)) {
        throw const ChallengeRequiredException();
      }
      final formhash = DiscuzSearchParser.extractFormhash(html);
      return (
        value: inspect(html),
        decoded: payload.length,
        snippet: snippet,
        formhash: formhash,
      );
    }

    try {
      final result = _useIsolate ? await Isolate.run(read) : read();
      if (result.formhash != null && result.formhash!.isNotEmpty) {
        _cachedFormhash = result.formhash;
      }
      _report(
        response,
        parseMs: watch.elapsedMilliseconds,
        decoded: result.decoded,
        snippet: result.snippet,
        guard: 'mutation',
      );
      return result.value;
    } on AuthRequiredException catch (e) {
      if (!response.probe) {
        _notifyExpired();
      }
      _report(response, parseMs: watch.elapsedMilliseconds, error: e);
      rethrow;
    } catch (e) {
      _report(response, parseMs: watch.elapsedMilliseconds, error: e);
      rethrow;
    }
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
    await _hints.close();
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
    _HintKind? consumes,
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
      final hint = parsed.hint;
      if (hint != null &&
          !response.probe &&
          !_hints.isClosed &&
          int.parse(response.id) > _hintSequence) {
        _hintSequence = int.parse(response.id);
        // notice.php renders the count from before the GET marked it read.
        final current = (
          owner: hint.owner,
          messages: hint.messages,
          replies: consumes == _HintKind.replies ? 0 : hint.replies,
          systems: consumes == _HintKind.systems ? 0 : hint.systems,
        );
        _latest = current;
        _hints.add(current);
      }
      if (!response.probe &&
          parsed.formhash != null &&
          parsed.formhash!.isNotEmpty) {
        _cachedFormhash = parsed.formhash;
      }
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
    if (_privateUri(uri)) throw ArgumentError('探针不可读取私人消息');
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
    final isTrade = _trade.applies(uri.queryParameters['fid']);
    return _parse(response, (doc, guard, decodedBytes) {
      int? threadCount, postCount, validationErrors;
      String? memberId;
      final q = uri.queryParameters;
      final endpoint = uri.pathSegments.lastOrNull;
      var summary = 'HTML · ${doc.querySelector('title')?.text ?? ''}';
      if (guard == 'authRequired' &&
          status == 200 &&
          const {
            'viewthread.php',
            'forumdisplay.php',
            'space.php',
          }.contains(endpoint)) {
        summary = '未识别登录状态，已跳过页面内容解析';
      } else if (endpoint == 'viewthread.php') {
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
          isBuySellSection: isTrade,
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

  static String _errorLabel(Object error) => switch (error) {
    DioException(error: HttpTimeout(:final kind)) => 'timeout.${kind.name}',
    DioException(:final type) => type.name,
    AuthRequiredException() => 'authRequired',
    ChallengeRequiredException() => 'challengeRequired',
    RateLimitedException() => 'rateLimited',
    ForbiddenException() => 'forbidden',
    ParseException() => 'parse',
    NetworkException() => 'network',
    TimeoutException() => 'timeout',
    SocketException() => 'socket',
    HttpException() => 'http',
    FormatException() => 'format',
    _ => 'other',
  };

  void _report(
    _RawResponse r, {
    int parseMs = 0,
    int decoded = 0,
    String snippet = '',
    String guard = 'skipped',
    Object? error,
  }) {
    if (_privateUri(r.uri)) return;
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
        timing: r.timing,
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
        errorMessage: error == null ? null : _errorLabel(error),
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
    TransferProgressCallback? onSendProgress,
    RequestTimeouts? timeouts,
    bool allowRetry = true,
  }) async {
    final write = method != 'GET';
    // Once any body byte left, a failure no longer proves the forum ignored
    // the request.
    var bodySent = false;
    final watch = Stopwatch()..start();
    final raw = _RawResponse(
      method: method,
      uri: baseUri.resolve(path),
      probe: probe,
    );
    final abort = CancelToken();
    final detach = cancellation?.addListener(abort.cancel);
    final track = !_privateUri(raw.uri) && captureDiagnostics(networkObserver);
    // Feed the same aggregate quality measurements with recording disabled.
    final timing = track
        ? (HttpTiming(network: networkType?.call() ?? HttpNetwork.unknown)
            ..configure(_dio.options))
        : method == 'GET' &&
              !_privateUri(raw.uri) &&
              _dio.httpClientAdapter is TimedHttpAdapter
        ? HttpTiming()
        : null;
    if (track) raw.timing = timing;
    try {
      final response = await TimedHttpAdapter.observe(
        timing,
        () => _dio.request<List<int>>(
          path,
          data: data,
          cancelToken: abort,
          queryParameters: queryParameters,
          options: Options(
            extra: {
              if (probe) 'debugProbe': true,
              RequestTimeouts.extraKey:
                  timeouts ??
                  (write ? RequestTimeouts.write : RequestTimeouts.page),
            },
            method: method,
            contentType: contentType,
            responseType: ResponseType.bytes,
            followRedirects: followRedirects,
            validateStatus: (_) => true,
            headers: {
              'priority': probe
                  ? 'u=7'
                  : ForumRequestContext.priority == 'prefetch'
                  ? 'u=5'
                  : 'u=1',
            },
          ),
          onSendProgress: write
              ? (sent, total) {
                  bodySent = bodySent || sent > 0;
                  if (total > 0) onSendProgress?.call(sent, total);
                }
              : null,
          onReceiveProgress: onProgress == null && timing == null
              ? null
              : (received, total) {
                  timing?.progress(received);
                  if (total > 0) onProgress?.call(received, total);
                },
        ),
      );
      timing?.recordResponseIfMissing(response);
      timing?.finish(network: networkType?.call());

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
        // A gateway may time out after passing the write on to the forum.
        throw write && failure.error is NetworkException
            ? NetworkException.unconfirmed(failure.error.message)
            : failure.error;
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
      timing?.finish(network: networkType?.call(), error: error);
      raw
        ..networkMs = watch.elapsedMilliseconds
        ..uri = error.requestOptions.uri;
      final status = error.response?.statusCode ?? timing?.responseStatus;
      if (status != null) raw.statusCode = status;
      if (captureDiagnostics(networkObserver)) {
        raw.requestHeaders = error.requestOptions.headers;
        final headers = error.response?.headers.map ?? timing?.responseHeaders;
        if (headers != null && headers.isNotEmpty) {
          raw.responseHeaders = headers;
        }
      }
      final timeout = error.error is HttpTimeout
          ? (error.error! as HttpTimeout).kind
          : null;
      final msg = switch (timeout) {
        HttpTimeoutKind.sendStall => '网络没有响应，发送中断了',
        HttpTimeoutKind.responseHeaders => '等待服务器响应超时，请稍后重试',
        HttpTimeoutKind.firstChunk ||
        HttpTimeoutKind.bodyStall => '数据传输超时，请检查网络后重试',
        HttpTimeoutKind.lowSpeed => '网络传输过慢，请稍后重试',
        HttpTimeoutKind.overall => '请求总耗时超时，请稍后重试',
        _ => switch (error.type) {
          DioExceptionType.connectionTimeout ||
          DioExceptionType.sendTimeout ||
          DioExceptionType.receiveTimeout => '连接超时，请检查网络后重试',
          DioExceptionType.connectionError => '无法连接 4D4Y 服务器，请检查网络连接',
          DioExceptionType.badCertificate => 'TLS 安全证书校验失败',
          _ => '网络请求失败，请稍后重试',
        },
      };
      _report(raw, error: error);
      // A stalled page body is idempotent and usually connection-specific;
      // the pool already retired that connection, so one fresh retry is safe.
      final retryable =
          allowRetry &&
          !probe &&
          method == 'GET' &&
          data == null &&
          cancellation?.isCancelled != true &&
          !abort.isCancelled &&
          (timeout == HttpTimeoutKind.firstChunk ||
              timeout == HttpTimeoutKind.bodyStall);
      if (retryable) {
        return _sendRequest(
          path,
          method: method,
          queryParameters: queryParameters,
          data: data,
          contentType: contentType,
          followRedirects: followRedirects,
          probe: probe,
          cancellation: cancellation,
          onProgress: onProgress,
          onSendProgress: onSendProgress,
          allowRetry: false,
        );
      }
      throw bodySent
          ? NetworkException.unconfirmed(msg, error)
          : NetworkException(msg, error);
    } catch (error) {
      timing?.finish(network: networkType?.call(), error: error);
      _report(raw, error: error);
      throw bodySent
          ? NetworkException.unconfirmed('网络请求异常', error)
          : NetworkException('网络请求异常', error);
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
  HttpTiming? timing;
  int statusCode = 0, networkMs = 0, redirects = 0;
  int failureParseMs = 0, failureDecoded = 0;
  String failureSnippet = '';
  List<int> bytes = const [];
  String? contentEncoding, location;
  Map<String, Object?> requestHeaders = const {}, responseHeaders = const {};
}

/// The menu count a notice page clears on the forum.
enum _HintKind { replies, systems }

final class _ParseJob<T> {
  _ParseJob(this.bytes, this.requireAuth, this.observe, this.parse);
  final List<int> bytes;
  final bool requireAuth, observe;
  final T Function(Document, String, int) parse;
  ({
    T value,
    String guard,
    String snippet,
    int decoded,
    String? formhash,
    InboxHint? hint,
  })
  run() {
    final payload = isGzipBytes(bytes) ? gzip.decode(bytes) : bytes;
    final html = gbkCodec.decode(payload);
    final sample = observe ? _htmlSample(html) : '';
    final formhash = DiscuzSearchParser.extractFormhash(html);
    var guard = 'skipped';
    try {
      final inspected = PageGuard.inspect(html, requireAuth: requireAuth);
      guard = inspected.identity == null
          ? 'authRequired'
          : 'authenticated(uid=${inspected.identity!.userId})';
      return (
        hint: InboxParser.hint(inspected.document, inspected.identity?.userId),
        value: parse(inspected.document, guard, payload.length),
        guard: guard,
        snippet: sample,
        decoded: payload.length,
        formhash: formhash,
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
