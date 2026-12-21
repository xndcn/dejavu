import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dejavu/core/app_update/app_update.dart';
import 'package:dejavu/core/app_update/release.dart';
import 'package:dejavu/core/app_update/update_service.dart';
import 'package:dejavu/core/build_info.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/update_fixture.dart';

void main() {
  late Directory dir;
  late ReleaseHttp http;
  late TestInstaller platform;
  late SharedPreferences prefs;
  late AppUpdate u;
  var now = DateTime(2026, 12, 21);
  AppUpdate create() {
    final update = AppUpdate(
      prefs: prefs,
      platform: platform,
      now: () => now,
      service: UpdateService(
        dio: Dio()..httpClientAdapter = http,
        cacheDir: () async => dir,
        currentVersion: '1.0.0',
      ),
    );
    addTearDown(update.dispose);
    return update;
  }

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('dejavu-update-');
    addTearDown(() => dir.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    platform = TestInstaller();
    http = ReleaseHttp();
    u = create();
  });

  test('only stable three-part versions, ordered numerically', () async {
    expect(AppBuildInfo.semanticVersion, AppBuildInfo.version.split('+').first);
    expect(
      ReleaseVersion.parse(
        'v1.10.0',
      )!.compareTo(ReleaseVersion.parse('1.9.99')!),
      greaterThan(0),
    );
    for (final tag in [
      '1.0',
      'v1.2.3-dev',
      '1.0.1+1',
      'V1.0.0',
      '1.2.3.4',
      ' 1.0.0',
    ]) {
      expect(ReleaseVersion.parse(tag), isNull);
    }
    for (final data in [
      updateJson(tag: 'v1.0.0'),
      updateJson(tag: '0.9.0'),
      {...updateJson(), 'prerelease': true},
      {...updateJson(), 'draft': true},
    ]) {
      http.data = data;
      await u.check();
      expect(u.badge, isNull);
      expect(u.phase, UpdatePhase.latest);
    }
  });

  test('ABI order, generic fallback, safe names and exact checksum match', () {
    AppRelease release(List<String> names) => AppRelease.parse({
      'tag_name': 'v2.0.0',
      'assets': [
        for (final name in names) {'name': name, 'size': 9},
      ],
    })!;
    final r = release([
      '../escape.apk',
      'x86_64.apk',
      'all.apk',
      'v-armeabi-v7a.apk',
      apkName,
    ]);
    expect(r.apkFor(['arm64-v8a', 'armeabi-v7a'])!.name, apkName);
    expect(r.apkFor(['x86'])!.name, 'all.apk');
    expect(release([apkName]).apkFor(['x86_64']), isNull);
    expect(checksumFor('$apkHash  $apkName.bak', apkName), isNull);
    expect(checksumFor('$apkHash *$apkName\r\n', apkName), apkHash);
    expect(
      checksumFor('$apkHash  $apkName\n$apkHash  $apkName', apkName),
      isNull,
    );
  });

  test(
    'conditional GET, restart, 12-hour cooldown, 304 and session-free headers',
    () async {
      await u.startup();
      expect(u.badge, 'v1.1.0');
      final first = http.requests.single;
      expect(first.method, 'GET');
      expect(first.headers['User-Agent'], 'Dejavu/1.0.0');
      expect(first.headers['Accept'], 'application/vnd.github+json');
      expect(first.headers.containsKey('If-None-Match'), isFalse);
      http.code = 304;
      now = now.add(const Duration(hours: 11));
      u = create();
      await u.startup();
      expect(u.badge, 'v1.1.0');
      expect(http.requests, hasLength(1));
      now = now.add(const Duration(hours: 1));
      await Future.wait([u.check(silent: true), u.check(silent: true)]);
      expect(http.requests, hasLength(2));
      expect(http.requests.last.headers['If-None-Match'], '"abc"');
      expect(
        prefs.getInt('appUpdateLastCheckedAtMs'),
        now.millisecondsSinceEpoch,
      );
      expect(u.apk?.digest, apkHash);
      await u.check();
      expect(http.requests, hasLength(3));
    },
  );

  test(
    'ignored remains hidden during recheck until reveal or higher release',
    () async {
      await u.check();
      await u.skip();
      u = create();
      await u.startup();
      expect(u.phase, UpdatePhase.skipped);
      final badges = <String?>[];
      u.addListener(() => badges.add(u.badge));
      await u.check();
      expect(badges.every((b) => b == null), isTrue);
      await u.reveal();
      expect(u.badge, 'v1.1.0');
      await u.skip();
      http.data = updateJson(tag: 'v1.2.0');
      await u.check();
      expect(u.badge, 'v1.2.0');
      expect(prefs.containsKey('appUpdateSkippedTag'), isFalse);
    },
  );

  test('offline errors silent at startup, manual failures visible', () async {
    http.code = 403;
    await u.startup();
    expect(u.error, isNull);
    await u.check();
    expect(u.error, isNotNull);
    expect(prefs.containsKey('appUpdateLastCheckedAtMs'), isFalse);
  });

  test(
    'startup scavenges only private packages even with auto checks off',
    () async {
      final cache = Directory('${dir.path}/updates')..createSync();
      for (final name in ['a.apk', 'b.apk.part', 'keep']) {
        File('${cache.path}/$name').writeAsBytesSync(apkBytes);
      }
      await u.setAutoCheck(false);
      expect(await u.service.inspectUpdateCacheBytes(), 8);
      await create().startup();
      expect(http.requests, isEmpty);
      expect(cache.listSync().single.path, endsWith('keep'));
    },
  );

  for (final digest in [true, false]) {
    test(
      'verified private APK via ${digest ? 'asset' : 'sums'}, permission and session outcomes',
      () async {
        http.data = updateJson(digest: digest);
        await u.check();
        await u.download();
        expect(u.phase, UpdatePhase.ready);
        expect(u.cacheBytes, 4);
        expect(u.fingerprint, apkHash);
        expect(u.progress!.bytesPerSecond, greaterThan(0));
        expect(http.requests, hasLength(digest ? 2 : 3));
        expect(
          http.requests.last.uri.toString(),
          'https://github.com/xndcn/dejavu/releases/download/v1.1.0/$apkName',
        );
        await u.install();
        expect(u.phase, UpdatePhase.permissionRequired);
        await u.openSettings();
        expect(platform.opened, 1);
        platform.allowed = true;
        await Future.wait([u.onResume(), u.onResume()]);
        expect(platform.installs.single, '${dir.path}/updates/$apkName');
        expect(platform.hashes.single, apkHash);
        expect(u.phase, UpdatePhase.ready);
        platform.result = 'conflict';
        await u.install();
        expect(u.phase, UpdatePhase.ready);
        expect(u.error, contains('调试版和正式版'));
        expect(u.cacheBytes, 4);
        platform.result = 'failure';
        await u.install();
        expect(u.error, isNotNull);
        await u.clearUpdateCache();
        expect(u.phase, UpdatePhase.available);
        expect(u.cacheBytes, 0);
        expect(http.requests, hasLength(digest ? 2 : 3));
      },
    );
    test(
      'bad hash via ${digest ? 'asset' : 'sums'} deletes partial and blocks install',
      () async {
        http.data = updateJson(digest: digest);
        http.bytes = Uint8List(4);
        await u.check();
        await u.download();
        expect(u.phase, UpdatePhase.verifyFailed);
        expect(await u.service.inspectUpdateCacheBytes(), 0);
        await u.install();
        expect(platform.installs, isEmpty);
      },
    );
  }
  test(
    'a changed package at session write is discarded and cannot be retried as ready',
    () async {
      await u.check();
      await u.download();
      final file = File('${dir.path}/updates/$apkName');
      await file.writeAsBytes([4, 3, 2, 1]);
      platform.allowed = true;
      platform.result = 'verifyFailed';
      await u.install();
      expect(platform.hashes.single, apkHash);
      expect(u.phase, UpdatePhase.verifyFailed);
      expect(u.cacheBytes, 0);
      expect(await file.exists(), isFalse);
      await u.install();
      expect(platform.installs, hasLength(1));
    },
  );

  test(
    'ready state survives 304 but never trusts two missing digests on a fresh release',
    () async {
      http.data = updateJson(digest: false);
      await u.check();
      await u.download();
      http.code = 304;
      await u.check();
      expect(u.phase, UpdatePhase.ready);
      http.code = 200;
      http.sums = '${'0' * 64}  $apkName';
      await u.check();
      expect(u.phase, UpdatePhase.available);
      expect(u.cacheBytes, 0);
      await u.install();
      expect(platform.installs, isEmpty);
      await u.download();
      expect(u.phase, UpdatePhase.verifyFailed);
    },
  );

  test('rechecking a reclaimed APK resets the ready action', () async {
    await u.check();
    await u.download();
    await u.service.clearUpdateCache();
    http.code = 304;
    await u.check();
    expect(u.phase, UpdatePhase.available);
    expect(u.cacheBytes, 0);
  });

  test(
    'short EOF removes partial before publishing verification or a hash',
    () async {
      await u.check();
      final phases = <UpdatePhase>[];
      u.addListener(() => phases.add(u.phase));
      http.bytes = Uint8List.fromList([1, 2]);
      await u.download();
      expect(phases, isNot(contains(UpdatePhase.verifying)));
      expect(u.fingerprint, isNull);
      expect(u.phase, UpdatePhase.verifyFailed);
      expect(u.error, '安装包下载不完整，已自动删除临时文件。');
      expect(await u.service.inspectUpdateCacheBytes(), 0);
      await u.install();
      expect(platform.installs, isEmpty);
      http.bytes = apkBytes;
      await u.download();
      expect(u.phase, UpdatePhase.ready);
    },
  );

  test(
    'premature HTTP disconnect also reports an incomplete download',
    () async {
      Stream<Uint8List> disconnected() async* {
        yield Uint8List.fromList([1, 2]);
        throw const HttpException(
          'Connection closed before full body was received',
        );
      }

      http.stream = disconnected();
      await u.check();
      await u.download();
      expect(u.phase, UpdatePhase.verifyFailed);
      expect(u.error, contains('下载不完整'));
      expect(u.fingerprint, isNull);
      expect(Directory('${dir.path}/updates').listSync(), isEmpty);
    },
  );

  test('missing or unrelated checksum fails closed before download', () async {
    for (final sums in [true, false]) {
      http.data = updateJson(digest: false, sums: sums);
      http.sums = '$apkHash  other.apk';
      await u.check();
      await u.download();
      expect(u.phase, UpdatePhase.verifyFailed);
      expect(u.cacheBytes, 0);
      expect(http.requests.any((r) => r.uri.path.endsWith('.apk')), isFalse);
    }
  });
  test(
    'cancel interrupts an open stream and removes the .part immediately',
    () async {
      await u.check();
      final body = StreamController<Uint8List>();
      http.stream = body.stream;
      final received = Completer<void>();
      u.addListener(() {
        if (u.progress != null && !received.isCompleted) received.complete();
      });
      final download = u.download();
      body.add(Uint8List.fromList([1, 2]));
      await received.future;
      expect(u.fraction, 0.5);
      expect(File('${dir.path}/updates/$apkName.part').existsSync(), isTrue);
      u.cancel();
      await download.timeout(const Duration(seconds: 3));
      await body.close();
      expect(u.phase, UpdatePhase.available);
      expect(u.error, isNull);
      expect(u.cacheBytes, 0);
    },
  );
}
