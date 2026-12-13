import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:htcommander/utils/map_tile_provider_io.dart';
import 'package:htcommander/services/data_broker.dart';

void main() {
  tearDown(DataBroker.reset);

  test('retries a transient tile server failure once', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var requests = 0;
    final subscription = server.listen((request) async {
      requests++;
      if (requests == 1) {
        request.response.statusCode = HttpStatus.serviceUnavailable;
      } else {
        request.response.add([1, 2, 3, 4]);
      }
      await request.response.close();
    });
    final provider = CachedMapTileProvider(offline: false);
    addTearDown(() async {
      provider.dispose();
      await subscription.cancel();
      await server.close(force: true);
    });

    final bytes = await provider.fetchTile(
      'http://127.0.0.1:${server.port}/tile',
      const {},
    );

    expect(bytes, [1, 2, 3, 4]);
    expect(requests, 2);
  });
}
