import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:htcommander/utils/bounded_http_response.dart';

void main() {
  test('reads a body within the configured byte limit', () async {
    var aborted = false;
    final response = http.StreamedResponse(
      http.ByteStream(
        Stream<List<int>>.fromIterable([
          [1, 2],
          [3, 4],
        ]),
      ),
      200,
      contentLength: 4,
    );

    final bytes = await readBoundedHttpResponse(
      response,
      maxBytes: 4,
      idleTimeout: const Duration(seconds: 1),
      totalTimeout: const Duration(seconds: 1),
      abortRequest: () => aborted = true,
    );

    expect(bytes, [1, 2, 3, 4]);
    expect(aborted, isFalse);
  });

  test('aborts before reading a declared oversized response', () async {
    var aborted = false;
    final response = http.StreamedResponse(
      http.ByteStream(Stream<List<int>>.empty()),
      200,
      contentLength: 5,
    );

    await expectLater(
      readBoundedHttpResponse(
        response,
        maxBytes: 4,
        idleTimeout: const Duration(seconds: 1),
        totalTimeout: const Duration(seconds: 1),
        abortRequest: () => aborted = true,
      ),
      throwsA(isA<HttpResponseTooLargeException>()),
    );
    expect(aborted, isTrue);
  });

  test('aborts when a chunked response exceeds the limit', () async {
    var aborted = false;
    final response = http.StreamedResponse(
      http.ByteStream(
        Stream<List<int>>.fromIterable([
          [1, 2],
          [3, 4, 5],
        ]),
      ),
      200,
    );

    await expectLater(
      readBoundedHttpResponse(
        response,
        maxBytes: 4,
        idleTimeout: const Duration(seconds: 1),
        totalTimeout: const Duration(seconds: 1),
        abortRequest: () => aborted = true,
      ),
      throwsA(isA<HttpResponseTooLargeException>()),
    );
    expect(aborted, isTrue);
  });

  test('aborts when the response stream is idle beyond its limit', () async {
    var aborted = false;
    final controller = StreamController<List<int>>();
    final response = http.StreamedResponse(
      http.ByteStream(controller.stream),
      200,
    );

    await expectLater(
      readBoundedHttpResponse(
        response,
        maxBytes: 4,
        idleTimeout: const Duration(milliseconds: 10),
        totalTimeout: const Duration(seconds: 1),
        abortRequest: () => aborted = true,
      ),
      throwsA(isA<TimeoutException>()),
    );
    expect(aborted, isTrue);
    await controller.close();
  });
}
