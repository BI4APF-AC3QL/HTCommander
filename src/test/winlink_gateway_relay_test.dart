import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:htcommander/services/data_broker_client.dart';
import 'package:htcommander/winlink/winlink_gateway_relay.dart';

void main() {
  test(
    'a CMS server that never sends its prompt is closed after timeout',
    () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final accepted = Completer<Socket>();
      final sockets = <Socket>[];
      final subscription = server.listen((socket) {
        sockets.add(socket);
        if (!accepted.isCompleted) accepted.complete(socket);
      });
      final broker = DataBrokerClient();
      final relay = WinlinkGatewayRelay(
        7,
        broker,
        server: InternetAddress.loopbackIPv4.address,
        port: server.port,
        useTls: false,
      );

      try {
        final stopwatch = Stopwatch()..start();
        expect(await relay.connectAsync('BI4APF', timeoutMs: 60), isFalse);
        expect(stopwatch.elapsed, lessThan(const Duration(seconds: 1)));
        await accepted.future.timeout(const Duration(seconds: 1));
        expect(relay.isConnected, isFalse);
      } finally {
        relay.dispose();
        broker.dispose();
        await subscription.cancel();
        for (final socket in sockets) {
          socket.destroy();
        }
        await server.close();
      }
    },
  );
}
