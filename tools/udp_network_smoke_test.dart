import 'dart:async';
import 'dart:io';

import '../src/lib/allstar/iax2_network.dart';
import '../src/lib/allstar/iax2_network_io.dart';
import '../src/lib/echolink/echolink_network.dart';
import '../src/lib/echolink/echolink_network_io.dart';

Future<void> main() async {
  await _checkIax2ReceiveBurst();
  await _checkEchoLinkReceiveBurst();
  stdout.writeln('UDP loopback receive checks passed.');
}

Future<void> _checkIax2ReceiveBurst() async {
  const count = 24;
  final network = DartIoIax2Network(bindAddress: InternetAddress.loopbackIPv4);
  final sender = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
  final packets = <int>[];
  final complete = Completer<void>();
  StreamSubscription<Iax2Datagram>? subscription;

  try {
    await network.open();
    subscription = network.datagramsIn.listen((datagram) {
      if (datagram.data.length != 1) return;
      packets.add(datagram.data.single);
      if (packets.length == count && !complete.isCompleted) {
        complete.complete();
      }
    });
    for (var value = 0; value < count; value++) {
      sender.send([value], InternetAddress.loopbackIPv4, network.boundPort!);
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    try {
      await complete.future.timeout(const Duration(seconds: 3));
    } on TimeoutException {
      throw StateError('IAX2 loopback received ${packets.length}/$count');
    }
    _expectSequence('IAX2', packets, count);
  } finally {
    await subscription?.cancel();
    sender.close();
    await network.close();
  }
}

Future<void> _checkEchoLinkReceiveBurst() async {
  const count = 24;
  final network = DartIoEchoLinkNetwork(
    audioBindPort: 0,
    controlBindPort: 0,
    bindAddress: InternetAddress.loopbackIPv4,
  );
  final sender = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
  final packets = <int>[];
  final complete = Completer<void>();
  StreamSubscription<EchoLinkDatagram>? subscription;

  try {
    await network.open();
    subscription = network.audioIn.listen((datagram) {
      if (datagram.data.length != 1) return;
      packets.add(datagram.data.single);
      if (packets.length == count && !complete.isCompleted) {
        complete.complete();
      }
    });
    for (var value = 0; value < count; value++) {
      sender.send(
        [value],
        InternetAddress.loopbackIPv4,
        network.boundAudioPort!,
      );
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    await complete.future.timeout(const Duration(seconds: 3));
    _expectSequence('EchoLink', packets, count);
  } finally {
    await subscription?.cancel();
    sender.close();
    await network.close();
  }
}

void _expectSequence(String name, List<int> actual, int count) {
  for (var value = 0; value < count; value++) {
    if (actual[value] != value) {
      throw StateError('$name UDP packet $value arrived out of order or lost');
    }
  }
}
