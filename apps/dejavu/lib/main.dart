import 'dart:async';
import 'dart:isolate';
import 'dart:ui';
import 'core/debug/riverpod_debug_observer.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app.dart';
import 'core/providers.dart';
import 'core/settings_state.dart';
import 'core/window_chrome.dart';
import 'features/feedback/editorial_error_recovery.dart';
import 'features/reader/video_player_backend.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerEditorialVideoPlayerBackend();
  final deps = await AppDependencies.createProduction();
  installEditorialErrorWidgetBuilder(
    deps.debugHub,
    threadUriBuilder: deps.adapter.threadWebUri,
  );
  final originalFlutter = FlutterError.onError;
  FlutterError.onError = (details) {
    deps.debugHub.recordError(
      details.exception,
      details.stack,
      source: 'flutter',
    );
    originalFlutter?.call(details);
  };
  final originalPlatform = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    deps.debugHub.recordError(error, stack, source: 'platform');
    return originalPlatform?.call(error, stack) ?? false;
  };
  final isolateErrorPort = RawReceivePort((dynamic pair) {
    if (pair is List && pair.isNotEmpty) {
      final err = pair[0]?.toString() ?? 'Isolate error';
      final st = pair.length > 1 && pair[1] != null
          ? StackTrace.fromString(pair[1].toString())
          : null;
      deps.debugHub.recordError(err, st, source: 'isolate');
    }
  });
  Isolate.current.addErrorListener(isolateErrorPort.sendPort);
  await initDesktopWindow(prefs: deps.prefs);
  final settingsController = AppSettingsController(
    prefs: deps.prefs,
    initialSecretStore: deps.secretStore,
    supportDirPath: deps.supportDirPath,
  );

  runApp(
    ProviderScope(
      observers: [DejavuRiverpodDebugObserver(deps.debugHub)],
      overrides: [
        appDependenciesProvider.overrideWithValue(deps),
        appSettingsProvider.overrideWith(() => settingsController),
      ],
      child: _BootstrapSecretLoader(
        onMounted: () => unawaited(settingsController.loadSecret()),
        onDispose: deps.disposeImages,
        child: const DejavuApp(startUpdates: true),
      ),
    ),
  );
}

class _BootstrapSecretLoader extends StatefulWidget {
  const _BootstrapSecretLoader({
    required this.onMounted,
    required this.onDispose,
    required this.child,
  });

  final VoidCallback onMounted, onDispose;
  final Widget child;

  @override
  State<_BootstrapSecretLoader> createState() => _BootstrapSecretLoaderState();
}

class _BootstrapSecretLoaderState extends State<_BootstrapSecretLoader> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onMounted());
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
