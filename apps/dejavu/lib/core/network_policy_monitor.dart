import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import 'debug/image_trace.dart';

enum AutoFullImageMode { off, wifiOrEthernet, always }

final class NetworkPolicyMonitor {
  NetworkPolicyMonitor({
    Future<List<ConnectivityResult>> Function()? check,
    Stream<List<ConnectivityResult>>? changes,
  }) : _check = check ?? _defaultCheck,
       _changes = changes ?? Connectivity().onConnectivityChanged;

  static Future<List<ConnectivityResult>> _defaultCheck() =>
      Connectivity().checkConnectivity();

  final Future<List<ConnectivityResult>> Function() _check;
  final Stream<List<ConnectivityResult>> _changes;
  final _unmetered = ValueNotifier<bool>(false);
  ValueListenable<bool> get unmetered => _unmetered;
  final _offline = ValueNotifier<bool>(false);
  ValueListenable<bool> get offline => _offline;
  bool get isOffline => _offline.value;
  ImageNetwork _transport = ImageNetwork.unknown;
  ImageNetwork get transport => _transport;

  StreamSubscription<List<ConnectivityResult>>? _subscription;
  int _generation = 0;
  bool _disposed = false;

  bool allows(AutoFullImageMode mode) => switch (mode) {
    AutoFullImageMode.off => false,
    AutoFullImageMode.wifiOrEthernet => _unmetered.value,
    AutoFullImageMode.always => true,
  };

  void start() {
    if (_disposed || _subscription != null) return;
    _subscription = _changes.listen(
      _update,
      onError: (Object _) => _update(const []),
    );
    unawaited(refresh());
  }

  Future<void> refresh() async {
    if (_disposed) return;
    final generation = ++_generation;
    try {
      final results = await _check();
      if (!_disposed && generation == _generation) _update(results);
    } catch (_) {
      if (!_disposed && generation == _generation) _update(const []);
    }
  }

  void _update(List<ConnectivityResult> results) {
    _generation++;
    // Snapshot only the transport category, never network identifiers.
    _transport = switch (results) {
      [] => ImageNetwork.unknown,
      _ when results.contains(ConnectivityResult.vpn) => ImageNetwork.vpn,
      _ when results.contains(ConnectivityResult.wifi) => ImageNetwork.wifi,
      _ when results.contains(ConnectivityResult.ethernet) =>
        ImageNetwork.ethernet,
      _ when results.contains(ConnectivityResult.mobile) => ImageNetwork.mobile,
      _ when results.every((r) => r == ConnectivityResult.none) =>
        ImageNetwork.offline,
      _ => ImageNetwork.other,
    };
    _unmetered.value =
        results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet);
    _offline.value =
        results.isNotEmpty &&
        results.every((r) => r == ConnectivityResult.none);
  }

  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    _unmetered.dispose();
    _offline.dispose();
  }
}
