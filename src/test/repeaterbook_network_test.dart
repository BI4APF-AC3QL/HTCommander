import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:htcommander/radio/repeaterbook_client.dart';

void main() {
  test('RepeaterBook request has a finite timeout', () async {
    final client = RepeaterBookClient(
      httpClient: MockClient((_) => Completer<http.Response>().future),
      requestTimeout: const Duration(milliseconds: 20),
    );
    try {
      await expectLater(
        client.search(
          RepeaterBookQuery(country: 'United States', state: 'Virginia'),
          'test-token',
        ),
        throwsA(
          isA<RepeaterBookException>().having(
            (error) => error.message,
            'message',
            contains('TimeoutException'),
          ),
        ),
      );
    } finally {
      client.close();
    }
  });
}
