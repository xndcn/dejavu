import 'dart:io';

import 'package:dejavu/features/reader/content_view.dart';
import 'package:dejavu/features/reader/editorial_video_widgets.dart';
import 'package:dejavu/features/reader/video_player_backend.dart';
import 'package:dejavu/features/reader/youtube_video_session.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const id = String.fromEnvironment('YOUTUBE_WALK_ID');
  testWidgets('YouTube anchor plays, enters darkroom and releases the player', (
    tester,
  ) async {
    final coordinator = ReaderVideoPlaybackCoordinator();
    final resolver = VideoMediaResolver();
    addTearDown(resolver.dispose);
    addTearDown(coordinator.dispose);
    const url = 'https://www.youtube.com/watch?v=$id';
    final content = DiscuzContentParser.parseRawHtml(
      '<a href="$url" target="_blank">$url</a><br />接着阅读',
    ).content;
    final external = <String>[];
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
        home: Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              controller: scroll,
              padding: const EdgeInsets.only(bottom: 1200),
              child: Center(
                child: SizedBox(
                  width: 680,
                  child: PostContentView(
                    postId: 'walk',
                    content: content,
                    videoEnvironment: ReaderVideoEnvironment(
                      coordinator: coordinator,
                      resolver: resolver,
                      onOpenExternalUrl: external.add,
                    ),
                    onLocatePost: (_) {},
                    onOpenImage: (_, _) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('接着阅读'), findsOneWidget);
    expect(coordinator.activeSession, isNull);
    await tester.tap(find.byKey(const ValueKey('video_stage_video_walk_0')));
    await tester.pump();
    final session = coordinator.activeSession! as YouTubeVideoSession;
    Future<void> verifyPlaying() async {
      final start = session.state.value.position;
      for (var i = 0; i < 70; i++) {
        await tester.pump(const Duration(milliseconds: 500));
        final snap = session.state.value;
        if (i % 6 == 0) {
          debugPrint(
            'YouTube ready=${snap.initialized} playing=${snap.playing} time=${snap.position} duration=${snap.duration} error=${snap.errorMessage}',
          );
        }
        expect(snap.errorMessage, isNull);
        if (snap.playing &&
            snap.position >= start + const Duration(seconds: 3)) {
          debugPrint('Playback advanced from $start to ${snap.position}');
          return;
        }
      }
      fail('No advancing playback time');
    }

    Future<void> tapControl(String key) async {
      final button = find.byKey(ValueKey(key)).hitTestable();
      for (var i = 0; i < 40 && button.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(button, findsOneWidget);
      await tester.tap(button, warnIfMissed: true);
      await tester.pump();
    }

    Future<void> enterDarkroom() async {
      await tapControl('video_fullscreen_video_walk_0');
      // Pump through rotation so that Android gets the final viewport.
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(coordinator.activeSession, same(session));
      expect(coordinator.hasFullscreen, isTrue);
    }

    Future<void> leaveDarkroom() async {
      expect(coordinator.hasFullscreen, isTrue);
      await tapControl('youtube_close');
      for (var i = 0; i < 30 && coordinator.hasFullscreen; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump();
      expect(coordinator.hasFullscreen, isFalse);
    }

    Future<void> verifyPaused() async {
      for (var i = 0; i < 40 && session.state.value.playing; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(session.state.value.playing, isFalse);
      expect(session.state.value.hasError, isFalse);
    }

    await verifyPlaying();
    if (Platform.isAndroid) {
      expect(coordinator.hasFullscreen, isFalse);
      await enterDarkroom();
      await verifyPlaying();
    }
    await leaveDarkroom();
    if (Platform.isAndroid) {
      expect(coordinator.activeSession, same(session));
      await verifyPlaying();
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      await verifyPaused();
      scroll.jumpTo(0);
      await tester.pump(const Duration(seconds: 1));
      expect(session.state.value.playing, isFalse);
      debugPrint('Offscreen pause confirmed');
      // Explicit user play/pause before entering fullscreen again.
      await session.play();
      await verifyPlaying();
      await session.pause();
      await verifyPaused();
      await enterDarkroom();
      await leaveDarkroom();
      await tester.pump(const Duration(seconds: 1));
      expect(session.state.value.playing, isFalse);
      debugPrint('Paused round trip confirmed');
      await tapControl('video_stop_video_walk_0');
    }
    expect(external, isEmpty);
    expect(coordinator.activeSession, isNull);
    expect(coordinator.hasFullscreen, isFalse);
    expect(find.textContaining('接着阅读'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  }, skip: id.isEmpty);
}
