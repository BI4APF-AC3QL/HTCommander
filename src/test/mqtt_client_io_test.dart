import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:htcommander/services/mqtt/mqtt_client_io.dart';

void main() {
  test('MQTT handshake timeout closes an unresponsive broker connection',
      () async {
    final broker = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final sockets = <Socket>[];
    final subscription = broker.listen(sockets.add);
    final client = MqttClientFacade(
      url: 'mqtt://127.0.0.1:${broker.port}',
      connectTimeout: const Duration(milliseconds: 300),
    );

    try {
      final result = await client.connect();

      expect(result.ok, isFalse);
      expect(result.error, contains('timed out'));
      expect(client.isConnected, isFalse);
    } finally {
      client.dispose();
      for (final socket in sockets) {
        socket.destroy();
      }
      await subscription.cancel();
      await broker.close();
    }
  });
}
