import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Reads an HTTP body with explicit idle, total-time, and memory limits.
///
/// [abortRequest] should trigger the matching `http.AbortableRequest` so a
/// timeout or oversized body also stops the underlying network transfer.
Future<Uint8List> readBoundedHttpResponse(
  http.StreamedResponse response, {
  required int maxBytes,
  required Duration idleTimeout,
  required Duration totalTimeout,
  required void Function() abortRequest,
}) async {
  if (maxBytes <= 0) throw ArgumentError.value(maxBytes, 'maxBytes');

  try {
    final contentLength = response.contentLength;
    if (contentLength != null && contentLength > maxBytes) {
      throw HttpResponseTooLargeException(maxBytes);
    }

    final builder = BytesBuilder(copy: false);
    var received = 0;
    Future<Uint8List> read() async {
      await for (final chunk in response.stream.timeout(idleTimeout)) {
        received += chunk.length;
        if (received > maxBytes) {
          throw HttpResponseTooLargeException(maxBytes);
        }
        builder.add(chunk);
      }
      return builder.takeBytes();
    }

    return await read().timeout(totalTimeout);
  } catch (_) {
    abortRequest();
    rethrow;
  }
}

class HttpResponseTooLargeException implements Exception {
  const HttpResponseTooLargeException(this.maxBytes);

  final int maxBytes;

  @override
  String toString() => 'HTTP response exceeds $maxBytes bytes';
}
