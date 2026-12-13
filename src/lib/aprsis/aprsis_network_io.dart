/*
Copyright 2026 Ylian Saint-Hilaire
Licensed under the Apache License, Version 2.0 (the "License");
http://www.apache.org/licenses/LICENSE-2.0
*/

//
// aprsis_network_io.dart - dart:io TCP transport for the APRS-IS client.
//
// Opens a plain TCP connection to an APRS-IS server with Nagle's algorithm
// disabled (TCP_NODELAY), as recommended for bidirectional APRS-IS clients so
// small message packets are not delayed. Not exercised by unit tests (real
// sockets); the client's logic is tested against a fake network.
//

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'aprsis_client.dart';

class DartIoAprsIsNetwork implements AprsIsNetwork {
  DartIoAprsIsNetwork({
    this.connectTimeout = const Duration(seconds: 15),
    this.writeTimeout = const Duration(seconds: 5),
    this.maxPendingWriteBytes = 64 * 1024,
  }) : assert(connectTimeout > Duration.zero),
       assert(writeTimeout > Duration.zero),
       assert(maxPendingWriteBytes > 0);

  final Duration connectTimeout;
  final Duration writeTimeout;
  final int maxPendingWriteBytes;

  Socket? _socket;
  StreamSubscription<List<int>>? _sub;
  int _pendingWriteBytes = 0;
  bool _closed = true;
  final StreamController<String> _incoming = StreamController<String>();
  final Completer<void> _done = Completer<void>();

  @override
  Stream<String> get incoming => _incoming.stream;

  @override
  Future<void> get done => _done.future;

  @override
  Future<void> connect(String host, int port) async {
    final socket = await Socket.connect(host, port, timeout: connectTimeout);
    socket.setOption(SocketOption.tcpNoDelay, true);
    _socket = socket;
    _closed = false;
    _sub = socket.listen(
      _onData,
      onError: _onDone,
      onDone: () => _onDone(null),
      cancelOnError: true,
    );
  }

  void _onData(List<int> data) {
    // APRS-IS is Latin-1/ASCII on the wire but may carry non-UTF-8 bytes; decode
    // permissively so a stray byte never tears down the stream.
    final text = String.fromCharCodes(data);
    if (!_incoming.isClosed) _incoming.add(text);
  }

  void _onDone(Object? error) {
    _closed = true;
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<bool> sendLine(String line) async {
    final socket = _socket;
    if (socket == null || _closed) return false;
    final bytes = utf8.encode('$line\r\n');
    if (_pendingWriteBytes + bytes.length > maxPendingWriteBytes) {
      _failSocket(socket);
      return false;
    }
    _pendingWriteBytes += bytes.length;
    try {
      socket.add(bytes);
      await socket.flush().timeout(writeTimeout);
      return !_closed;
    } catch (_) {
      _failSocket(socket);
      return false;
    } finally {
      _pendingWriteBytes -= bytes.length;
    }
  }

  void _failSocket(Socket socket) {
    if (!identical(_socket, socket)) return;
    _closed = true;
    socket.destroy();
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> close() async {
    _closed = true;
    final socket = _socket;
    _socket = null;
    final sub = _sub;
    _sub = null;
    // Destroy first so a pending stream cancellation cannot wait forever for
    // a peer that has already abandoned the session.
    socket?.destroy();
    if (sub != null) unawaited(sub.cancel());
    if (!_incoming.isClosed) unawaited(_incoming.close());
    if (!_done.isCompleted) _done.complete();
  }
}
