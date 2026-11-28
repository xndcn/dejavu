import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers.dart';
import '../settings_state.dart';
import 'debug_hub.dart';

final class DejavuRiverpodDebugObserver extends ProviderObserver {
  DejavuRiverpodDebugObserver(this.hub);
  final DebugHub hub;
  int _chromeUpdates = 0;
  Timer? _timer;
  @override
  void didAddProvider(ProviderObserverContext context, Object? value) {
    if (value is AppSettings) hub.configuredSecret = value.apiKey;
  }

  @override
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) {
    if (newValue is AppSettings) hub.configuredSecret = newValue.apiKey;
    if (!hub.recording) return;
    if (context.provider == mobileChromeHiddenProvider) {
      _chromeUpdates++;
      _timer ??= Timer(const Duration(milliseconds: 500), () {
        hub.log('RIVERPOD', 'mobileChromeHiddenProvider × $_chromeUpdates');
        _chromeUpdates = 0;
        _timer = null;
      });
    } else {
      hub.log(
        'RIVERPOD',
        context.provider.name ?? context.provider.runtimeType.toString(),
      );
    }
  }

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {
    hub.log(
      'RIVERPOD',
      '${context.provider.name ?? context.provider.runtimeType} · 失败',
    );
    hub.recordError(error, stackTrace);
  }
}
