import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';

enum ImageStage {
  queue('排队'),
  prepare('准备缓存目录'),
  headers('等待响应'),
  body('接收与写盘'),
  verify('格式与首帧校验'),
  publish('缓存入库');

  const ImageStage(this.label);
  final String label;
}

enum ImageResult { ready, cached, failed, cancelled }

typedef ImageNetwork = HttpNetwork;

extension TransportLabel on HttpNetwork {
  String get label => switch (this) {
    HttpNetwork.offline => '离线',
    HttpNetwork.wifi => 'Wi-Fi',
    HttpNetwork.ethernet => '有线网络',
    HttpNetwork.mobile => '移动网络',
    HttpNetwork.vpn => 'VPN',
    HttpNetwork.other => '其他网络',
    HttpNetwork.unknown => '尚未识别网络',
  };
}

/// A bounded snapshot of one download attempt. Never retain Dio exceptions,
/// request options, addresses or headers.
final class ImageAttempt {
  ImageAttempt({
    required this.network,
    required this.startOffsetMs,
    required this.connectTimeout,
    required this.receiveTimeout,
    required this.activeThumbnails,
    required this.activeOriginals,
  });

  final ImageNetwork network;
  final int startOffsetMs;
  final Duration? connectTimeout, receiveTimeout;
  final int activeThumbnails, activeOriginals;
  final fileIo = Stopwatch();
  ImageNetwork? _endNetwork;
  String? _errorType;
  ImageStage _stage = ImageStage.headers;
  int? _bodyStart;
  final timing = HttpTiming();
  int? status, expectedBytes;
  int writtenBytes = 0, resumedFromBytes = 0;
  int get bytes => timing.receivedBytes;
  int? get remainingBytes =>
      expectedBytes == null || expectedBytes! < bytes + resumedFromBytes
      ? null
      : expectedBytes! - bytes - resumedFromBytes;
  int get elapsedMs => timing.elapsedMs;

  void response(int? code) {
    status = code;
    timing.response();
  }

  void enter(ImageStage stage) {
    if (stage == ImageStage.body) {
      _bodyStart = elapsedMs;
      timing.response();
    }
    if (_stage == ImageStage.body) timing.endBody();
    _stage = stage;
  }

  void chunk(int length) => timing.progress(bytes + length);

  void finish(
    ImageNetwork endNetwork,
    Object? error, {
    bool cancelled = false,
  }) {
    timing.finish(error: error);
    fileIo.stop();
    _endNetwork = endNetwork;
    if (error is DioException && error.response != null) {
      status = error.response!.statusCode;
    }
    _errorType = cancelled
        ? 'cancel'
        : switch (error) {
            null => null,
            DioException() => error.type.name,
            TimeoutException() => 'timeout',
            FileSystemException() => 'fileSystem',
            SocketException() => 'socket',
            HttpException() => 'http',
            FormatException() => 'format',
            _ => 'other',
          };
  }

  String get phase => switch (_stage) {
    ImageStage.headers
        when timing.opening || _errorType == 'connectionTimeout' =>
      timing.phase,
    ImageStage.headers => 'headers',
    ImageStage.body when _errorType == 'fileSystem' => 'fileIo',
    ImageStage.body when bytes == 0 => 'firstChunk',
    _ => _stage.name,
  };

  String get summary {
    final label = switch (phase) {
      'connect' => '建立连接',
      'dns' => 'DNS 解析',
      'tcp' => 'TCP 连接',
      'tls' => 'TLS 握手',
      'firstChunk' => '等待首块',
      'fileIo' => '文件读写',
      _ => _stage.label,
    };
    return [
      if (_errorType case final error?)
        error == 'timeout' || error.endsWith('Timeout') ? '$label超时' : label,
      if (status != null) 'HTTP $status',
      if (resumedFromBytes > 0) '从 $resumedFromBytes B 续传',
      ?timing.cdnSummary,
      if (timing.summary.isNotEmpty) timing.summary,
      if (timing.bodyMs case final duration?) '接收与写盘 $duration ms',
      if (timing.stallSummary.isNotEmpty) timing.stallSummary,
      if (remainingBytes case final left? when left > 0) '还差 $left B',
      '$bytes B',
      '共 $elapsedMs ms',
    ].join(' · ');
  }

  Map<String, Object?> toJson() => {
    'startOffsetMs': startOffsetMs,
    'network': network.name,
    if (_endNetwork != null && _endNetwork != network)
      'endNetwork': _endNetwork!.name,
    'activeThumbnails': activeThumbnails,
    'activeOriginals': activeOriginals,
    'connectTimeoutMs': ?connectTimeout?.inMilliseconds,
    'receiveTimeoutMs': ?receiveTimeout?.inMilliseconds,
    'result': timing.running ? 'pending' : _errorType ?? 'success',
    'phase': phase,
    'timeoutKind': ?timing.timeoutKind?.name,
    'status': ?status,
    'elapsedMs': elapsedMs,
    'headersMs': _bodyStart ?? elapsedMs,
    ...timing.connectionJson(),
    if (_bodyStart != null) ...{
      ...timing.bodyJson(),
      'fileIoMs': fileIo.elapsedMilliseconds,
      'writtenBytes': writtenBytes,
      if (resumedFromBytes > 0) 'resumedFromBytes': resumedFromBytes,
      'remainingBytes': ?remainingBytes,
    } else
      'receivedBytes': 0,
    'expectedBytes': ?expectedBytes,
  };
}
