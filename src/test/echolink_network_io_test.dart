import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:htcommander/echolink/echolink_network_io.dart';

void main() {
  test(
    'failed control-port bind releases the already-bound audio port',
    () async {
      final audioReservation = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: false,
      );
      final audioPort = audioReservation.port;
      audioReservation.close();
      final controlReservation = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: false,
      );
      final network = DartIoEchoLinkNetwork(
        audioBindPort: audioPort,
        controlBindPort: controlReservation.port,
      );

      try {
        await expectLater(network.open(), throwsA(isA<SocketException>()));
        final probe = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          audioPort,
          reuseAddress: false,
        );
        probe.close();
      } finally {
        await network.close();
        controlReservation.close();
      }
    },
  );
}
