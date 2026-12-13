/*
Copyright 2026 Ylian Saint-Hilaire

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

   http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
*/

//
// echolink_network_io.dart - dart:io implementation of EchoLinkNetwork.
//
// Binds the two EchoLink UDP ports (5198 audio / 5199 control) and performs the
// short-lived TCP directory exchange (port 5200). UDP loopback smoke coverage
// is in tools/udp_network_smoke_test.dart; client logic uses a fake network.
//

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'echolink_directory.dart';
import 'echolink_qso.dart';
import 'echolink_network.dart';

class DartIoEchoLinkNetwork implements EchoLinkNetwork {
  RawDatagramSocket? _audioSock;
  RawDatagramSocket? _controlSock;
  StreamSubscription<RawSocketEvent>? _audioSub;
  StreamSubscription<RawSocketEvent>? _controlSub;

  final StreamController<EchoLinkDatagram> _audioIn =
      StreamController<EchoLinkDatagram>.broadcast();
  final StreamController<EchoLinkDatagram> _controlIn =
      StreamController<EchoLinkDatagram>.broadcast();

  /// Timeout for the directory TCP exchange.
  final Duration directoryTimeout;
  final int audioBindPort;
  final int controlBindPort;
  final InternetAddress? bindAddress;

  DartIoEchoLinkNetwork({
    this.directoryTimeout = const Duration(seconds: 15),
    this.audioBindPort = echoLinkAudioPort,
    this.controlBindPort = echoLinkControlPort,
    this.bindAddress,
  });

  @override
  Stream<EchoLinkDatagram> get audioIn => _audioIn.stream;

  @override
  Stream<EchoLinkDatagram> get controlIn => _controlIn.stream;

  int? get boundAudioPort => _audioSock?.port;
  int? get boundControlPort => _controlSock?.port;

  @override
  Future<void> open() async {
    if (_audioSock != null && _controlSock != null) return;
    RawDatagramSocket? audioSock;
    RawDatagramSocket? controlSock;
    final InternetAddress address = bindAddress ?? InternetAddress.anyIPv4;
    try {
      audioSock = await RawDatagramSocket.bind(
          address, audioBindPort, reuseAddress: false);
      controlSock = await RawDatagramSocket.bind(
          address, controlBindPort, reuseAddress: false);
    } catch (_) {
      audioSock?.close();
      controlSock?.close();
      rethrow;
    }
    final RawDatagramSocket boundAudioSock = audioSock;
    final RawDatagramSocket boundControlSock = controlSock;
    _audioSock = boundAudioSock;
    _controlSock = boundControlSock;

    // Writable events are not needed by these receive-only sockets and can
    // starve queued reads on some Windows runtimes.
    boundAudioSock.writeEventsEnabled = false;
    boundAudioSock.readEventsEnabled = true;
    boundControlSock.writeEventsEnabled = false;
    boundControlSock.readEventsEnabled = true;

    _audioSub = boundAudioSock
        .listen((RawSocketEvent e) => _onRead(boundAudioSock, _audioIn, e));
    _controlSub = boundControlSock
        .listen((RawSocketEvent e) => _onRead(boundControlSock, _controlIn, e));
  }

  void _onRead(RawDatagramSocket sock, StreamController<EchoLinkDatagram> out,
      RawSocketEvent e) {
    if (e != RawSocketEvent.read) return;
    while (true) {
      final Datagram? dg = sock.receive();
      if (dg == null) return;
      if (out.isClosed) continue;
      out.add(EchoLinkDatagram(
          dg.address.address, dg.port, Uint8List.fromList(dg.data)));
    }
  }

  @override
  void sendAudio(String host, Uint8List data) {
    _sendTo(_audioSock, host, echoLinkAudioPort, data);
  }

  @override
  void sendControl(String host, Uint8List data) {
    _sendTo(_controlSock, host, echoLinkControlPort, data);
  }

  void _sendTo(RawDatagramSocket? sock, String host, int port, Uint8List data) {
    if (sock == null) return;
    sock.send(data, InternetAddress(host), port);
  }

  @override
  Future<Uint8List> directoryExchange(
      List<String> servers, Uint8List request,
      {int? maxBytes}) async {
    Object? lastError;
    final byteLimit = maxBytes ?? 2 * 1024 * 1024;
    for (final String server in servers) {
      Socket? socket;
      Timer? totalTimeout;
      var timedOut = false;
      try {
        socket = await Socket.connect(server, directoryServerPort,
            timeout: directoryTimeout);
        totalTimeout = Timer(directoryTimeout, () {
          timedOut = true;
          socket?.destroy();
        });
        socket.add(request);
        await socket.flush();

        final BytesBuilder buf = BytesBuilder();
        await for (final List<int> chunk
            in socket.timeout(directoryTimeout)) {
          if (buf.length + chunk.length > byteLimit) {
            throw StateError(
                'EchoLink directory response exceeds $byteLimit bytes');
          }
          buf.add(chunk);
          if (maxBytes != null && buf.length >= maxBytes) break;
        }
        if (timedOut) {
          throw TimeoutException('EchoLink directory exchange timed out');
        }
        return buf.toBytes();
      } catch (e) {
        lastError = e;
      } finally {
        totalTimeout?.cancel();
        socket?.destroy();
      }
    }
    throw StateError('Directory exchange failed: $lastError');
  }

  @override
  Future<void> close() async {
    await _audioSub?.cancel();
    await _controlSub?.cancel();
    _audioSub = null;
    _controlSub = null;
    _audioSock?.close();
    _controlSock?.close();
    _audioSock = null;
    _controlSock = null;
    await _audioIn.close();
    await _controlIn.close();
  }
}
