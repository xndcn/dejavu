import 'dart:async';
import 'dart:io';

import 'package:dejavu/core/app_update/app_update.dart';
import 'package:dejavu/core/app_update/release.dart';
import 'package:dejavu/core/app_update/update_service.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/settings/update_panel.dart';
import 'package:dejavu/features/settings/update_widgets.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'support/update_fixture.dart';

class _Browser extends UrlLauncherPlatform {
  String? opened;
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened = url;
    return true;
  }
}

class _File extends Mock implements File {}

class _Service extends UpdateService {
  _Service(this.http)
    : super(
        dio: Dio()..httpClientAdapter = http,
        cacheDir: () => throw StateError('no disk'),
        currentVersion: '1.0.0',
      );
  final ReleaseHttp http;
  @override
  Future<({AppRelease? release, String? etag})> latest({
    AppRelease? cached,
    String? etag,
  }) async => (release: AppRelease.parse(http.data), etag: null);
  final data = Completer<void>();
  final verify = Completer<void>();
  bool damaged = true;

  @override
  Future<int> inspectUpdateCacheBytes() async => 0;
  @override
  Future<VerifiedApk> download({
    required AppRelease release,
    required ReleaseAsset apk,
    required CancelToken cancel,
    required void Function(DownloadProgress) onProgress,
    required void Function(String) onVerifying,
  }) async {
    onProgress((
      receivedBytes: 640000,
      totalBytes: 1000000,
      bytesPerSecond: 300000,
    ));
    await data.future;
    onVerifying(apkHash);
    await verify.future;
    if (damaged) throw const VerificationFailure('已自动删除损坏文件');
    final file = _File();
    when(file.exists).thenAnswer((_) async => true);
    when(() => file.path).thenReturn('updates/ok.apk');
    return (file: file, sha256: apkHash);
  }
}

void main() {
  test('the installer and its cache use the same decimal transfer units', () {
    expect(formatUpdateBytes(0), '0 B');
    expect(formatUpdateBytes(222865851), '222.9\u00a0MB');
    expect(formatUpdateBytes(128000), '128.0\u00a0KB');
  });

  testWidgets('short release notes never hide text behind a redundant toggle', (
    tester,
  ) async {
    Future<void> show(String body) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SizedBox(width: 180, child: ReleaseNotes(body))),
        ),
      );
    }

    final expand = find.textContaining('展开完整说明');
    for (final body in ['一条说明', '* 第一条\n* 第二条', '第一段\n\n第二段']) {
      await show(body);
      expect(expand, findsNothing);
      expect(find.text('收起说明'), findsNothing);
    }
    await show('* ${'很长的完整说明。' * 5}');
    expect(tester.widget<Text>(find.byType(Text).first).maxLines, isNull);
    for (final extra in ['## 标题', '安装说明']) {
      await show('$extra\n\n* 一条');
      expect(find.text('展开完整说明 (1 项)'), findsOneWidget);
      await tester.tap(expand);
      await tester.pumpAndSettle();
      expect(
        find.textContaining(extra.replaceFirst('## ', ''), findRichText: true),
        findsOneWidget,
      );
      await tester.tap(find.text('收起说明'));
      await tester.pumpAndSettle();
    }
  });

  for (final theme in [
    DejavuThemeTokens.xuanPaper,
    DejavuThemeTokens.songYan,
    DejavuThemeTokens.xuanQi,
  ]) {
    for (final android in [false, true]) {
      testWidgets(
        '320dp 1.5x release panel, android=$android, ${theme.bgCanvas}',
        (tester) async {
          final browser = _Browser();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          final old = UrlLauncherPlatform.instance;
          UrlLauncherPlatform.instance = browser;
          addTearDown(() => UrlLauncherPlatform.instance = old);
          SharedPreferences.setMockInitialValues({});
          final prefs = await SharedPreferences.getInstance();
          final http = ReleaseHttp()..data = updateJson(tag: 'v1.0.0');
          final service = _Service(http);
          final installer = TestInstaller();
          final update = AppUpdate(
            prefs: prefs,
            service: service,
            platform: android ? installer : null,
          );
          await update.check();
          await tester.binding.setSurfaceSize(const Size(320, 720));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                appUpdateProvider.overrideWith((_) => update),
                appSettingsProvider.overrideWith(
                  () => AppSettingsController(
                    prefs: prefs,
                    initialSecretStore: MemorySecretStore(),
                  ),
                ),
              ],
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(theme),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(1.5),
                    disableAnimations: true,
                  ),
                  child: child!,
                ),
                home: const Scaffold(
                  body: SingleChildScrollView(
                    padding: EdgeInsets.all(20),
                    child: UpdatePanel(),
                  ),
                ),
              ),
            ),
          );
          Future<void> tap(Finder f) async {
            await tester.ensureVisible(f);
            await tester.pumpAndSettle();
            await tester.tap(f);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }

          expect(find.text('已是最新'), findsOneWidget);
          expect(find.text('Dejavu v1.0.0'), findsOneWidget);
          await tap(find.text('启动时静默检查更新'));
          expect(update.autoCheckUpdates, isFalse);
          http.data = updateJson();
          await tap(find.text('检查更新'));
          expect(find.text('发现 v1.1.0'), findsOneWidget);
          expect(
            find.textContaining('第二条', findRichText: true),
            findsOneWidget,
          );
          final third = find.textContaining('第三条', findRichText: true);
          expect(third, findsNothing);
          await tap(find.text('展开完整说明 (3 项)'));
          expect(third, findsOneWidget);
          expect(
            find.textContaining('功能改进', findRichText: true),
            findsOneWidget,
          );
          await tap(find.text('收起说明'));
          expect(third, findsNothing);
          if (!android) {
            expect(find.textContaining('下载'), findsNothing);
            expect(find.textContaining('MB'), findsNothing);
            await tap(find.text('前往 GitHub Release (v1.1.0)'));
            expect(
              browser.opened,
              'https://github.com/xndcn/dejavu/releases/tag/v1.1.0',
            );
            await tap(find.text('忽略此版本'));
            expect(find.text('已忽略'), findsOneWidget);
            await tap(find.text('查看 v1.1.0'));
            expect(update.badge, 'v1.1.0');
          } else {
            await tap(find.textContaining('下载并安装'));
            expect(find.text('下载 64%'), findsOneWidget);
            expect(find.text('取消下载'), findsOneWidget);
            expect(
              tester
                  .widget<EditorialAiHairline>(find.byType(EditorialAiHairline))
                  .determinateProgress,
              .64,
            );
            service.data.complete();
            await tester.pumpAndSettle();
            expect(find.textContaining('正在校验 SHA-256 摘要…'), findsOneWidget);
            service.verify.complete();
            await tester.pumpAndSettle();
            expect(find.text('校验失败'), findsOneWidget);
            expect(find.text('浏览器下载'), findsOneWidget);
            service.damaged = false;
            await tap(find.text('重新下载'));
            expect(
              update.phase,
              UpdatePhase.permissionRequired,
              reason: update.error,
            );
            expect(find.text('需要授权'), findsOneWidget);
            await tap(find.text('前往系统设置授权'));
            expect(installer.opened, 1);
            installer.allowed = true;
            await update.onResume();
            await tester.pumpAndSettle();
            expect(find.textContaining('SHA-256 校验通过'), findsOneWidget);
            await tap(find.text('立即安装 v1.1.0'));
            expect(installer.installs, hasLength(2));
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
