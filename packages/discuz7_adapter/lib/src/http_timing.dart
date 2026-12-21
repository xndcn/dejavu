import 'dart:io';

import 'package:dio/dio.dart';

import 'http_evidence.dart';

enum HttpNetwork { offline, wifi, ethernet, mobile, vpn, other, unknown }

/// One logical HTTP transfer. The clock is monotonic and only scalars are
/// retained. A redirect handled by the caller can have multiple opens.
final class HttpTiming {
  HttpTiming({this.network = HttpNetwork.unknown, Stopwatch? clock})
    : _clock = clock ?? (Stopwatch()..start());

  final HttpNetwork network;
  final Stopwatch _clock;
  final _stalls = TransferStalls();
  ResponseEvidence? _responseEvidence;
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
  int get waitMs => _opens.fold(0, (sum, hop) => sum + hop.waitMs);

  ConnectionTiming beginOpen() {
    _headers = null;
    _responseEvidence = null;
    final hop = ConnectionTiming._(_clock);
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
  String? get peerId => _peerId;
  final _dials = <TcpDial>[];
  int? poolIdleTimeoutMs;
  bool? _reused;
  bool _proxy = false;
  int _v4 = 0, _v6 = 0;
  String _phase = 'connect';
  String get phase => _phase;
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
    if (_phase != 'tcp') _transition('tcp');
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

  void selected(TcpDial dial) {
    if (!_clock.isRunning) return;
    _peerId = dial.peerId;
    dial.finish(TcpOutcome.selected);
    for (final other in _dials) {
      other.finish(TcpOutcome.superseded);
    }
  }

  void connected(InternetAddressType type, {required bool secure}) {
    if (!_clock.isRunning) return;
    _family = _addressFamily(type);
    _transition(secure ? 'tls' : 'connect');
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
    if (_reused == true) '复用' else '连接 $openMs ms',
    if (_duration('dns', _dns) case final ms?) 'DNS $ms ms',
    if (_duration('tcp', _tcp) case final ms?) 'TCP $ms ms',
    if (_duration('tls', _tls) case final ms?) 'TLS $ms ms',
  ].join(' · ');

  Map<String, Object?> toJson() => {
    'connectionReused': ?_reused,
    'poolIdleTimeoutMs': ?poolIdleTimeoutMs,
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
    if (_opened == null) 'connectionPhase': _phase,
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
  int? _end;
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
    'result': _outcome?.name ?? (_clock.isRunning ? 'pending' : 'interrupted'),
  };
}
