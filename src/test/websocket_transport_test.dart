import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:htcommander/radio/radio_transport.dart';
import 'package:htcommander/radio/websocket_transport.dart';

DiscoveredDevice _device(Uri uri) => DiscoveredDevice(
  id: uri.toString(),
  name: 'HTCommander host',
  type: BluetoothType.ble,
);

void main() {
  test('rejects non-WebSocket and hostless connection URLs', () async {
    final transport = WebSocketRadioTransport();
    expect(
      await transport.connect(_device(Uri.parse('http://localhost/ws'))),
      isFalse,
    );
    expect(await transport.connect(_device(Uri.parse('wss:///ws'))), isFalse);
    await transport.dispose();
  });

  test('reconnects after a WebSocket closes', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final peers = <WebSocket>[];
    final accepted = Completer<void>();
    server.listen((request) async {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        request.response.statusCode = HttpStatus.badRequest;
        await request.response.close();
        return;
      }
      final peer = await WebSocketTransformer.upgrade(request);
      peers.add(peer);
      peer.add('wasconnected');
      if (peers.length >= 2 && !accepted.isCompleted) accepted.complete();
    });

    final transport = WebSocketRadioTransport(
      connectTimeout: const Duration(seconds: 1),
      minReconnectDelay: const Duration(milliseconds: 20),
      maxReconnectDelay: const Duration(milliseconds: 80),
    );
    final uri = Uri(
      scheme: 'ws',
      host: '127.0.0.1',
      port: server.port,
      path: '/websocket.aspx',
    );
    try {
      final initialConnected = transport.stateStream.firstWhere(
        (state) => state == TransportState.connected,
      );
      expect(await transport.connect(_device(uri)), isTrue);
      await initialConnected.timeout(const Duration(seconds: 2));
      expect(peers, hasLength(1));

      final reconnected = transport.stateStream.firstWhere(
        (state) => state == TransportState.connected,
      );
      await peers.first.close();
      await reconnected.timeout(const Duration(seconds: 2));
      await accepted.future.timeout(const Duration(seconds: 2));
      expect(peers, hasLength(2));
      expect(transport.state, TransportState.connected);
    } finally {
      await transport.dispose();
      for (final peer in peers) {
        try {
          await peer.close();
        } catch (_) {}
      }
      await server.close(force: true);
    }
  });

  test(
    'bounds a stalled handshake and cancels retries on disconnect',
    () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      var accepted = 0;
      final peers = <Socket>[];
      server.listen((socket) {
        accepted++;
        peers.add(
          socket,
        ); // Deliberately do not return an HTTP upgrade response.
      });

      final transport = WebSocketRadioTransport(
        connectTimeout: const Duration(milliseconds: 80),
        minReconnectDelay: const Duration(milliseconds: 20),
        maxReconnectDelay: const Duration(milliseconds: 40),
      );
      final uri = Uri(scheme: 'ws', host: '127.0.0.1', port: server.port);
      try {
        final watch = Stopwatch()..start();
        expect(await transport.connect(_device(uri)), isTrue);
        watch.stop();
        expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
        expect(transport.state, TransportState.connecting);
        await transport.disconnect();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(accepted, 1);
        expect(transport.state, TransportState.disconnected);
      } finally {
        await transport.dispose();
        for (final peer in peers) {
          peer.destroy();
        }
        await server.close();
      }
    },
  );
}
