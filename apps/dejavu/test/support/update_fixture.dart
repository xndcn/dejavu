import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dejavu/core/app_update/platform.dart';
import 'package:dejavu/core/app_update/update_service.dart';
import 'package:dejavu/core/build_info.dart';
import 'package:dio/dio.dart';

// Shell tests use the installed build version through the real provider.
final newerTag =
    'v${int.parse(AppBuildInfo.semanticVersion.split('.').first) + 1}.0.0';

const apkName = 'dejavu-v1.1.0-arm64-v8a.apk';
final apkBytes = Uint8List.fromList([1, 2, 3, 4]);
final apkHash = sha256.convert(apkBytes).toString();

Map<String, dynamic> updateJson({
  String tag = 'v1.1.0',
  bool digest = true,
  bool sums = true,
}) => {
  'tag_name': tag,
  'published_at': '2026-12-20T00:00:00Z',
  'body': '安装说明\n\n## 功能改进\n\n* 第一条 `code`\n* 第二条\n* 第三条',
  'assets': [
    {'name': apkName, 'size': 4, if (digest) 'digest': 'sha256:$apkHash'},
    if (sums) {'name': 'SHA256SUMS', 'size': 120},
  ],
};

class ReleaseHttp implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  Map<String, dynamic> data = updateJson();
  int code = 200;
  String sums = '$apkHash  $apkName\n';
  Uint8List bytes = apkBytes;
  Stream<Uint8List>? stream;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.uri.toString() == UpdateService.latestUrl) {
      return ResponseBody.fromString(
        code == 200 ? jsonEncode(data) : '',
        code,
        headers: {
          'content-type': ['application/json'],
          'etag': ['"abc"'],
        },
      );
    }
    if (options.uri.path.endsWith('/SHA256SUMS')) {
      return ResponseBody.fromString(sums, 200);
    }
    if (options.uri.path.endsWith('/$apkName')) {
      return ResponseBody(stream ?? Stream.value(bytes), 200);
    }
    throw StateError('Unexpected request');
  }

  @override
  void close({bool force = false}) {}
}

class TestInstaller implements UpdatePlatform {
  final installs = <String>[];
  final hashes = <String>[];
  bool allowed = false;
  int opened = 0;
  String result = 'aborted';
  @override
  Future<List<String>> getSupportedAbis() async => ['arm64-v8a', 'armeabi-v7a'];
  @override
  Future<bool> canRequestPackageInstalls() async => allowed;
  @override
  Future<void> openUnknownSourcesSettings() async {
    opened++;
  }

  @override
  Future<String> installApk(String path, String sha256) async {
    hashes.add(sha256);
    installs.add(path);
    return result;
  }
}
