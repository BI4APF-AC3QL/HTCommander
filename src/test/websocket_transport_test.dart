import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:htcommander/radio/radio_transport.dart';
import 'package:htcommander/radio/websocket_transport.dart';

void main() {
  test('a stalled WebSocket handshake times out and retries', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final sockets = <Socket>[];
    final accepted = Completer<void>();
    var count = 0;
    final subscription = server.listen((socket) {
      sockets.add(socket);
      count++;
      if (!accepted.isCompleted) accepted.complete();
    });
    final transport = WebSocketRadioTransport(
      connectTimeout: const Duration(milliseconds: 80),
      reconnectInitialDelay: const Duration(milliseconds: 20),
      reconnectMaxDelay: const Duration(milliseconds: 40),
    );

    try {
      final stopwatch = Stopwatch()..start();
      expect(
        await transport.connect(
          DiscoveredDevice(
            id: 'ws://127.0.0.1:${server.port}/websocket.aspx',
            name: 'host',
            type: BluetoothType.classic,
            rssi: 0,
            serviceUuids: const [],
          ),
        ),
        isTrue,
      );
      expect(stopwatch.elapsed, lessThan(const Duration(milliseconds: 200)));

      await accepted.future.timeout(const Duration(seconds: 1));
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(count, greaterThanOrEqualTo(2));
      expect(transport.state, TransportState.connecting);
    } finally {
      await transport.dispose();
      await subscription.cancel();
      for (final socket in sockets) {
        socket.destroy();
      }
      await server.close();
    }
  });

  test('disconnect during a handshake prevents delayed reconnects', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final sockets = <Socket>[];
    var count = 0;
    final subscription = server.listen((socket) {
      sockets.add(socket);
      count++;
    });
    final transport = WebSocketRadioTransport(
      connectTimeout: const Duration(seconds: 1),
      reconnectInitialDelay: const Duration(milliseconds: 20),
      reconnectMaxDelay: const Duration(milliseconds: 40),
    );

    try {
      await transport.connect(
        DiscoveredDevice(
          id: 'ws://127.0.0.1:${server.port}/websocket.aspx',
          name: 'host',
          type: BluetoothType.classic,
          rssi: 0,
          serviceUuids: const [],
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(count, 1);

      await transport.disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(count, 1);
      expect(transport.state, TransportState.disconnected);
    } finally {
      await transport.dispose();
      await subscription.cancel();
      for (final socket in sockets) {
        socket.destroy();
      }
      await server.close();
    }
  });
}
