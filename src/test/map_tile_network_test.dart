import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:htcommander/utils/map_tile_provider_io.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('streams map tile responses and enforces the byte limit', () async {
    final client = MockClient((_) async => http.Response.bytes([1, 2, 3], 200));
    addTearDown(client.close);

    final bytes = await downloadMapTile(
      client,
      'https://tiles.example/{z}/{x}/{y}.png',
      const {},
      maxBytes: 3,
    );
    expect(bytes, Uint8List.fromList([1, 2, 3]));

    await expectLater(
      downloadMapTile(
        client,
        'https://tiles.example/{z}/{x}/{y}.png',
        const {},
        maxBytes: 2,
      ),
      throwsStateError,
    );
  });
}
