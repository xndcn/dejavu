import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http2/transport.dart' as h2;

/// In-memory, real HTTP/2 frames. Never opens a network socket.
final class MemoryH2Socket extends Stream<Uint8List> implements SecureSocket {
  MemoryH2Socket([this.selectedProtocol = 'h2']);
  @override
  final String? selectedProtocol;
  final inbound = StreamController<List<int>>();
  final outbound = StreamController<List<int>>();
  late final server = h2.ServerTransportConnection.viaStreams(
    outbound.stream,
    inbound.sink,
  );
  bool destroyed = false;
  @override
  bool setOption(SocketOption option, bool enabled) => true;
  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => inbound.stream
      .map(Uint8List.fromList)
      .listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );
  @override
  void add(List<int> bytes) => outbound.add(bytes);
  @override
  Future<void> addStream(Stream<List<int>> stream) =>
      outbound.addStream(stream);
  @override
  Future<void> get done => outbound.done;
  @override
  Future<void> close() => outbound.close();
  @override
  void destroy() {
    destroyed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'Unexpected socket method: ${invocation.memberName}',
  );
}
