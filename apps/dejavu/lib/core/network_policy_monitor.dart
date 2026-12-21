import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'debug/image_trace.dart';

enum AutoFullImageMode { off, wifiOrEthernet, always }

final class NetworkPolicyMonitor {
  NetworkPolicyMonitor({
    this.onNetworkChanged,
    this.defaultChanges,
    Future<List<ConnectivityResult>> Function()? check,
    Stream<List<ConnectivityResult>>? changes,
  }) : _check = check ?? _defaultCheck,
       _changes = changes ?? Connectivity().onConnectivityChanged;

  static Future<List<ConnectivityResult>> _defaultCheck() =>
      Connectivity().checkConnectivity();

  final void Function()? onNetworkChanged;
  final Stream<void>? defaultChanges;
  StreamSubscription<void>? _defaultSubscription;

  // connectivity_plus only reports transport categories. A Wi-Fi to Wi-Fi
  // handover must invalidate route history even without a category change.
  static Stream<void> platformChanges() async* {
    if (Platform.isAndroid) {
      yield* const EventChannel(
        'io.dejavu.reader/default_network',
      ).receiveBroadcastStream().map<void>((_) {});
    } else if (Platform.isLinux) {
      final bus = DBusClient.system();
      const name = 'org.freedesktop.NetworkManager';
      try {
        if (!await bus.nameHasOwner(name)) return;
        final manager = DBusRemoteObject(
          bus,
          name: name,
          path: DBusObjectPath('/org/freedesktop/NetworkManager'),
        );
        yield* manager.propertiesChanged
            .where(
              (event) =>
                  event.propertiesInterface == name &&
                  (event.changedProperties.containsKey('PrimaryConnection') ||
                      event.invalidatedProperties.contains(
                        'PrimaryConnection',
                      )),
            )
            .map<void>((_) {});
      } finally {
        await bus.close();
      }
    }
  }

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
  Timer? _settling;

  void _routeChanged() {
    if (_disposed || onNetworkChanged == null) return;
    if (defaultChanges == null) {
      onNetworkChanged!();
      return;
    }
    // A handover reports loss, availability and transport in separate events.
    // Only coalesce pool resets. Offline/metering state stays synchronous.
    _settling?.cancel();
    _settling = Timer(const Duration(milliseconds: 120), onNetworkChanged!);
  }

  bool allows(AutoFullImageMode mode) => switch (mode) {
    AutoFullImageMode.off => false,
    AutoFullImageMode.wifiOrEthernet => _unmetered.value,
    AutoFullImageMode.always => true,
  };

  void start() {
    if (_disposed || _subscription != null) return;
    _defaultSubscription = defaultChanges?.listen(
      (_) {
        _routeChanged();
      },
      onError: (Object _) {
        // Systems without NetworkManager still use transport-category events.
      },
    );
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
    final previous = _transport;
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
    if (_transport != previous) _routeChanged();
    _unmetered.value =
        results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet);
    _offline.value =
        results.isNotEmpty &&
        results.every((r) => r == ConnectivityResult.none);
  }

  void dispose() {
    _disposed = true;
    _settling?.cancel();
    unawaited(_defaultSubscription?.cancel());
    unawaited(_subscription?.cancel());
    _unmetered.dispose();
    _offline.dispose();
  }
}
