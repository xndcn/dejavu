import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app.dart';
import 'core/providers.dart';
import 'core/settings_state.dart';
import 'core/window_chrome.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final deps = await AppDependencies.createProduction();
  await initDesktopWindow(prefs: deps.prefs);
  final settingsController = AppSettingsController(
    prefs: deps.prefs,
    initialSecretStore: deps.secretStore,
    supportDirPath: deps.supportDirPath,
  );

  runApp(
    ProviderScope(
      overrides: [
        appDependenciesProvider.overrideWithValue(deps),
        appSettingsProvider.overrideWith(() => settingsController),
      ],
      child: _BootstrapSecretLoader(
        onMounted: () => unawaited(settingsController.loadSecret()),
        child: const DejavuApp(),
      ),
    ),
  );
}

class _BootstrapSecretLoader extends StatefulWidget {
  const _BootstrapSecretLoader({required this.onMounted, required this.child});

  final VoidCallback onMounted;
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
  Widget build(BuildContext context) => widget.child;
}
