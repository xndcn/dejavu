import 'dart:io';

import 'package:dio/dio.dart';

import 'http_evidence.dart';
import 'request_timeouts.dart';

enum HttpNetwork { offline, wifi, ethernet, mobile, vpn, other, unknown }

/// One logical HTTP transfer. The clock is monotonic and only scalars are
/// retained. A redirect handled by the caller can have multiple opens.
final class HttpTiming {
  HttpTiming({this.network = HttpNetwork.unknown, Stopwatch? clock})
    : _clock = clock ?? (Stopwatch()..start());

  final HttpNetwork network;
  void Function(int stallsMs, bool failed, bool stallTimeout)? onTransfer;
  bool stallTimeout = false;
  HttpTimeoutKind? _timeoutKind;
  HttpTimeoutKind? get timeoutKind => _timeoutKind;
  void markTimeout(HttpTimeoutKind kind) {
    _timeoutKind = kind;
    stallTimeout =
        kind == HttpTimeoutKind.firstChunk ||
        kind == HttpTimeoutKind.bodyStall ||
        kind == HttpTimeoutKind.lowSpeed;
  }

  static HttpTimeoutKind? _kindOf(Object? error) {
    if (error is! DioException) return null;
    final cause = error.error;
    if (cause is HttpTimeout) return cause.kind;
    if (error.type == DioExceptionType.connectionTimeout) {
      return HttpTimeoutKind.connect;
    }
    return null;
  }

  final Stopwatch _clock;
  final _stalls = TransferStalls();
  ResponseEvidence? _responseEvidence;
  int? _responseStatus;
  Map<String, String> _responseHeaders = const {};
  int? get responseStatus => _responseStatus;
  Map<String, String> get responseHeaders => _responseHeaders;
  // Keep the status and headers reachable when the body fails mid-stream and
  // Dio throws without a Response object.
  void recordStatus(int status, Map<String, List<String>> headers) {
    _responseStatus = status;
    _responseHeaders = {
      for (final entry in headers.entries) entry.key: entry.value.join(', '),
    };
  }

  // An injected adapter may skip the IO adapter's response-header hook.
  void recordResponseIfMissing(Response<Object?> response) {
    if (_responseEvidence != null) return;
    recordHeaders(
      response.headers.map,
      response.requestOptions,
      response.extra[HttpClientAdapter.extraKeyHttpVersion],
    );
  }

  bool? sameStrongEtagAs(HttpTiming? previous) =>
      _responseEvidence?.sameStrongTag(previous?._responseEvidence);
  String get rangeSummary => _responseEvidence?.summary ?? '';
  String? get protocol =>
      _responseEvidence?.httpVersion ?? _opens.lastOrNull?.negotiated;
  Iterable<ConnectionTiming> get connections => _opens;
  Iterable<String> get protocols sync* {
    for (final hop in _opens) {
      if (hop.negotiated case final version?) yield version;
    }
    if (protocol case final version?) yield version;
  }

  String? get cdnPop => _responseEvidence?.cdn?.pop;
  String? get cdnSummary => _responseEvidence?.cdn?.summary;
  String? get peerId => _opens.lastOrNull?.peerId;
  String get stallSummary => _stalls.summary;
  final _opens = <ConnectionTiming>[];
  int? _headers, _first, _last, _bodyEnd;
  int _chunks = 0, _gap = 0, _received = 0;
  int? _connectTimeout, _receiveTimeout, _sendTimeout;
  String? _error;
  HttpNetwork? _endNetwork;

  int get elapsedMs => _clock.elapsedMilliseconds;
  bool get running => _clock.isRunning;
  String? get errorType => _error;
  int get receivedBytes => _received;
  int? get bodyMs =>
      _headers == null ? null : (_bodyEnd ?? elapsedMs) - _headers!;
  void endBody() => _bodyEnd ??= elapsedMs;
  bool get opening => _opens.isNotEmpty && _opens.last._opened == null;
  ConnectionTiming? get current => opening ? _opens.last : null;
  int get openMs => _opens.fold(0, (sum, hop) => sum + hop.openMs);
  int get responseWaitMs => _opens.lastOrNull?.waitMs ?? 0;
  int get waitMs => _opens.fold(0, (sum, hop) => sum + hop.waitMs);

  String? nextFallback;
  ConnectionTiming beginOpen() {
    _headers = null;
    onTransfer = null;
    _responseEvidence = null;
    if (_opens.isNotEmpty && !opening) _opens.last._response ??= elapsedMs;
    final hop = ConnectionTiming._(_clock);
    hop.fallbackReason = nextFallback;
    nextFallback = null;
    _opens.add(hop);
    return hop;
  }

  void configure(BaseOptions options) {
    _connectTimeout = options.connectTimeout?.inMilliseconds;
    _receiveTimeout = options.receiveTimeout?.inMilliseconds;
    _sendTimeout = options.sendTimeout?.inMilliseconds;
  }

  void recordHeaders(
    Map<String, List<String>> headers,
    RequestOptions options,
    Object? version,
  ) {
    if (!_clock.isRunning) return;
    // HTTP field names are case-insensitive. Reject ambiguous duplicates
    // instead of picking a node from conflicting CF-Ray fields.
    final fields = <String, List<String>>{};
    for (final entry in headers.entries) {
      final name = entry.key.toLowerCase();
      if (!const {
        'cf-ray',
        'cf-cache-status',
        'age',
        'server',
        'server-timing',
        'accept-ranges',
        'etag',
        'last-modified',
      }.contains(name)) {
        continue;
      }
      if (fields.containsKey(name)) {
        fields[name] = [...fields[name]!, ...entry.value];
      } else {
        fields[name] = entry.value;
      }
    }
    _responseEvidence = ResponseEvidence.fromHeaders(
      fields,
      rangeRequested: options.headers.keys.any(
        (key) => key.toLowerCase() == HttpHeaders.rangeHeader,
      ),
      httpVersion: version,
    );
    if (_opens.isNotEmpty) {
      _opens.last.negotiated ??= _responseEvidence?.httpVersion;
    }
  }

  void response() {
    if (!_clock.isRunning) return;
    _headers = elapsedMs;
    if (_opens.isNotEmpty) _opens.last._response ??= _headers;
  }

  void progress(int received) {
    if (!_clock.isRunning || received <= _received) return;
    final now = elapsedMs;
    _stalls.record(_last ?? _headers, now, _received);
    _first ??= now;
    final previous = _last;
    if (previous != null && now - previous > _gap) _gap = now - previous;
    _last = now;
    _chunks++;
    _received = received;
  }

  void finish({HttpNetwork? network, Object? error}) {
    if (!_clock.isRunning) return;
    _clock.stop();
    if (_headers != null &&
        _bodyEnd == null &&
        error is DioException &&
        error.type == DioExceptionType.receiveTimeout) {
      _stalls.record(_last ?? _headers, elapsedMs, _received, timeout: true);
    }
    final feedback = onTransfer;
    onTransfer = null;
    final kind = _kindOf(error);
    if (kind != null) markTimeout(kind);
    if (feedback != null &&
        (error == null ||
            error is HttpException ||
            error is SocketException ||
            (error is DioException &&
                (error.type == DioExceptionType.receiveTimeout ||
                    error.type == DioExceptionType.connectionError)))) {
      feedback(_stalls.totalMs, error != null && !stallTimeout, stallTimeout);
    }
    _endNetwork = network;
    if (error != null) {
      _error = error is DioException ? error.type.name : 'other';
    }
  }

  String get phase {
    if (opening) return current!.phase;
    if (_error == 'connectionTimeout') return 'connect';
    if (_error == 'sendTimeout') return 'send';
    if (_headers == null && _first == null) return 'headers';
    if (_first == null && _error != null) return 'firstChunk';
    return 'body';
  }

  String get summary => [
    if (protocol case final version?) 'HTTP/$version',
    for (final hop in _opens) hop.summary,
    if (_opens.isNotEmpty && !opening) '等响应 $waitMs ms',
  ].join(' · ');

  Map<String, Object?> connectionJson() => {
    if (_responseEvidence != null) 'response': _responseEvidence!.toJson(),
    if (_opens.isNotEmpty) ...{
      'connectionOpenMs': openMs,
      if (!opening) 'responseWaitMs': waitMs,
      if (_opens.length == 1)
        ..._opens.single.toJson()
      else
        'connections': [
          for (final hop in _opens)
            {
              'connectionOpenMs': hop.openMs,
              if (hop._opened != null) 'responseWaitMs': hop.waitMs,
              ...hop.toJson(),
            },
        ],
    },
  };

  Map<String, Object?> toJson() => {
    'network': network.name,
    if (_endNetwork != null && _endNetwork != network)
      'endNetwork': _endNetwork!.name,
    'connectTimeoutMs': ?_connectTimeout,
    'receiveTimeoutMs': ?_receiveTimeout,
    'sendTimeoutMs': ?_sendTimeout,
    'timeoutKind': ?_timeoutKind?.name,
    'elapsedMs': elapsedMs,
    'result': _clock.isRunning ? 'pending' : _error ?? 'success',
    'phase': phase,
    ...connectionJson(),
    'headersMs': ?_headers,
    ...bodyJson(),
  };

  Map<String, Object?> bodyJson() => {
    ..._stalls.toJson(),
    'bodyMs': ?bodyMs,
    if (_headers != null && _first != null)
      'firstChunkAfterHeadersMs': _first! - _headers!,
    'receivedBytes': _received,
    'chunks': _chunks,
    if (_chunks > 1) 'maxChunkGapMs': _gap,
    if (_last != null) 'lastChunkToBodyEndMs': (_bodyEnd ?? elapsedMs) - _last!,
  };
}

/// One SDK openUrl, including waiting for an existing pooled connection.
/// Stage totals are elapsed wall time, not the sum of parallel address tries.
final class ConnectionTiming {
  ConnectionTiming._(this._clock) : _start = _clock.elapsedMilliseconds;
  final Stopwatch _clock;
  final int _start;
  int? _opened, _response, _stageStart;
  int? _dns, _tcp, _tls;
  String? _family;
  String? _peerId;
  // A shared dial can finish after its first observer has cancelled.
  // Keep the winner available to siblings without updating a frozen trace.
  TcpDial? _winner;
  String? get peerId => _winner?.peerId ?? _peerId;
  final _dials = <TcpDial>[];
  Iterable<String> get pendingPeers =>
      _dials.where((d) => d._end == null).map((d) => d.peerId);
  int? poolIdleTimeoutMs;
  // The effective handshake budget after adaptive routing and deadline caps,
  // distinct from the caller's configured connect timeout.
  int? connectBudgetMs;
  // Speculative standbys prefer a different peer or POP when one is available.
  String? avoidPeer;
  String? avoidPop;
  String? negotiated, fallbackReason;
  Map<String, Object?>? routeSelection;
  Map<String, Object?>? http2;
  String? get connectionId => http2?['connectionId'] as String?;
  String? get streamLabel => connectionId == null
      ? null
      : http2?['streamId'] == null
      ? connectionId
      : "$connectionId/S${http2!['streamId']}";
  String? get routeSummary {
    final r = routeSelection;
    if (r == null && fallbackReason == null) return null;
    return [
      if (r?['reason'] case final String reason)
        switch (reason) {
          'connectionReuse' => '沿用连接',
          'standbyReuse' => '启用备用连接',
          'deferredFallback' => '无更优地址，回退尝试',
          'avoidDeferred' => '避开降权地址',
          'bestHistoricalQuality' => '历史质量优先',
          'singleAddress' => '单个地址',
          'handshakeWinner' => '握手胜出',
          _ => '解析顺序',
        },
      if (r?['candidateCount'] case final int count) '$count 个候选',
      if (r?['sampleCount'] case final int n when n > 0)
        "${r?['qualityScore']} 分（$n 次）",
      if (r?['lastKnownPop'] case final String pop) '上次 $pop',
      if (fallbackReason != null)
        switch (fallbackReason) {
          'recentHttp1' => '沿用近期 HTTP/1.1 协商结果',
          'http1Negotiated' => '协商为 HTTP/1.1',
          _ => '未协商 h2',
        },
    ].join(' · ');
  }

  String? get healthSummary {
    final h = http2;
    if (h == null) return null;
    return [
      ?streamLabel,
      if (h['connectionAgeMs'] case final int ms) '连接年龄 $ms ms',
      if (h['activeStreamsAtStart'] case final int count) '开始时 $count 路',
      if (h['peakActiveStreams'] case final int count) '峰值 $count 路',
      if (h['health'] case final String state)
        switch (state) {
          'failed' => switch (phase) {
            'tcp' => 'TCP 连接失败',
            'tls' => 'TLS 握手失败',
            'dns' => 'DNS 解析失败',
            _ => '连接失败',
          },
          'cancelled' => '已取消',
          'degraded' => '连接异常',
          'isolated' => '单流异常',
          'suspect' => '疑似停顿',
          'healthy' => '正常',
          _ => '观测中',
        },
      if (h['resetCode'] case final int code) 'RST_STREAM $code',
      if (h['lengthMismatch'] == true)
        '响应长度不符'
      else if (h['streamCompleted'] == false && h['cancelled'] != true)
        '未正常结束',
      if (h['retireReason'] case final String reason)
        switch (reason) {
          'connectionClosed' => '连接已关闭',
          'sustainedStalls' => '持续停顿，停止复用',
          _ => '传输异常，停止复用',
        },
    ].join(' · ');
  }

  bool? _reused;
  bool _proxy = false;
  bool _joined = false;
  int _v4 = 0, _v6 = 0;
  String _phase = 'connect';
  String? _joinedPhase;
  String get phase => _joinedPhase ?? _phase;
  int get _now => _clock.elapsedMilliseconds;
  int get openMs => (_opened ?? _now) - _start;
  int get waitMs => _opened == null ? 0 : (_response ?? _now) - _opened!;

  void _transition(String next) {
    if (!_clock.isRunning) return;
    final now = _now;
    final elapsed = now - (_stageStart ?? now);
    switch (_phase) {
      case 'dns':
        _dns = elapsed;
      case 'tcp':
        _tcp = elapsed;
      case 'tls':
        _tls = elapsed;
    }
    _phase = next;
    _stageStart = now;
  }

  void fresh({required bool proxy, required bool lookup}) {
    _reused = false;
    _proxy = proxy;
    _transition(
      proxy
          ? 'proxy'
          : lookup
          ? 'dns'
          : 'tcp',
    );
  }

  void startTcp(InternetAddressType type) {
    if (!_clock.isRunning) return;
    if (_phase != 'tcp' && _phase != 'tls') _transition('tcp');
    if (type == InternetAddressType.IPv4) _v4++;
    if (type == InternetAddressType.IPv6) _v6++;
  }

  TcpDial dialing(InternetAddress address) {
    startTcp(address.type);
    final dial = TcpDial._(
      _clock,
      _start,
      _addressFamily(address.type),
      peerAlias(address),
    );
    if (_dials.length < 8) _dials.add(dial);
    return dial;
  }

  void tcpConnected(TcpDial dial, {required bool secure}) {
    if (!_clock.isRunning) return;
    dial._connected = _now;
    dial._secure = secure;
    if (secure && _phase != 'tls') _transition('tls');
  }

  void selected(TcpDial dial) {
    _winner = dial;
    if (!_clock.isRunning) return;
    _peerId = dial.peerId;
    dial.finish(TcpOutcome.selected);
    _family = dial._family;
    if (dial._connected case final connected?) {
      _transition('connect');
      _tcp = connected - dial._start;
      _tls = dial._secure ? dial._end! - connected : null;
    }
    for (final other in _dials) {
      other.finish(TcpOutcome.superseded);
    }
  }

  void connected(InternetAddressType type, {required bool secure}) {
    if (!_clock.isRunning) return;
    _family = _addressFamily(type);
    _transition(secure ? 'tls' : 'connect');
  }

  void sharedFailure(ConnectionTiming source) {
    _joined = true;
    _reused = false;
    _joinedPhase = source.phase;
    routeSelection = source.routeSelection;
    connectBudgetMs = source.connectBudgetMs;
  }

  void shared(ConnectionTiming source, {required bool joining}) {
    _joined = joining;
    negotiated = source.negotiated;
    fallbackReason = source.fallbackReason;
    routeSelection = joining
        ? source.routeSelection
        : {'reason': 'connectionReuse', 'selectedPeerId': ?source.peerId};
    if (joining) connectBudgetMs = source.connectBudgetMs;
    _family = source._winner?._family ?? source._family;
    _peerId = source.peerId;
    _reused = !joining;
    opened(null, canDetectReuse: false);
  }

  void opened(HttpConnectionInfo? info, {required bool canDetectReuse}) {
    if (!_clock.isRunning) return;
    _transition('headers');
    _opened = _now;
    if (canDetectReuse) _reused ??= true;
    if (info != null && !_proxy) {
      _family ??= _addressFamily(info.remoteAddress.type);
      _peerId ??= peerAlias(info.remoteAddress);
    }
  }

  static String? _addressFamily(InternetAddressType type) =>
      type == InternetAddressType.IPv4
      ? 'IPv4'
      : type == InternetAddressType.IPv6
      ? 'IPv6'
      : null;

  int? _duration(String stage, int? completed) =>
      _phase == stage ? _now - _stageStart! : completed;

  String get summary => [
    ?_family,
    if (_peerId != null) '对端 ${_peerId!.substring(0, 8)}',
    if (_proxy) '代理',
    if (fallbackReason != null) 'HTTP/1.1 回退',
    if (_joined)
      '共享握手 $openMs ms'
    else if (_reused == true)
      '复用'
    else
      '连接 $openMs ms',
    if (_duration('dns', _dns) case final ms?) 'DNS $ms ms',
    if (_duration('tcp', _tcp) case final ms?) 'TCP $ms ms',
    if (_duration('tls', _tls) case final ms?) 'TLS $ms ms',
  ].join(' · ');

  Map<String, Object?> toJson() => {
    'routeSelection': ?routeSelection,
    'http2': ?http2,
    'fallbackReason': ?fallbackReason,
    'connectionReused': ?_reused,
    if (_joined) 'joinedHandshake': true,
    'poolIdleTimeoutMs': ?poolIdleTimeoutMs,
    'connectBudgetMs': ?connectBudgetMs,
    'ipFamily': ?_family,
    'peerId': ?_peerId,
    if (_dials.isNotEmpty) 'tcpDials': [for (final d in _dials) d.toJson()],
    if (_dials.isNotEmpty && _v4 + _v6 > _dials.length)
      'omittedDials': _v4 + _v6 - _dials.length,
    if (_proxy) 'proxy': true,
    'dnsMs': ?_duration('dns', _dns),
    'tcpMs': ?_duration('tcp', _tcp),
    'tlsMs': ?_duration('tls', _tls),
    if (_v4 + _v6 > 0) 'tcpAttempts': {'ipv4': _v4, 'ipv6': _v6},
    if (_opened == null) 'connectionPhase': phase,
  };
}

enum TcpOutcome { selected, failed, superseded, interrupted }

/// Per-candidate intervals overlap. A superseded socket is not a failure.
final class TcpDial {
  TcpDial._(this._clock, this._origin, this._family, this.peerId)
    : _start = _clock.elapsedMilliseconds;
  final Stopwatch _clock;
  final int _origin, _start;
  final String? _family;
  final String peerId;
  int? _end, _connected;
  bool _secure = false;
  TcpOutcome? _outcome;
  void finish(TcpOutcome outcome) {
    if (_end != null || !_clock.isRunning) return;
    _end = _clock.elapsedMilliseconds;
    _outcome = outcome;
  }

  Map<String, Object?> toJson() => {
    'ipFamily': ?_family,
    'peerId': peerId,
    'startOffsetMs': _start - _origin,
    'elapsedMs': (_end ?? _clock.elapsedMilliseconds) - _start,
    if (_connected case final connected?) ...{
      'tcpMs': connected - _start,
      if (_secure) 'tlsMs': (_end ?? _clock.elapsedMilliseconds) - connected,
    },
    'result': _outcome?.name ?? (_clock.isRunning ? 'pending' : 'interrupted'),
  };
}
