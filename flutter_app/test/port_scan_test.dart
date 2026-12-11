import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_console_app/core/port_scan.dart';

void main() {
  test('parsePorts', () {
    expect(parsePorts('1-65535')!.length, 65535);
    expect(parsePorts('443, 22,80-81,22'), [22, 80, 81, 443]);
    expect(parsePorts('0-10'), isNull);
    expect(parsePorts('10-5'), isNull);
    expect(parsePorts('70000'), isNull);
    expect(parsePorts('abc'), isNull);
    expect(parsePorts(''), isNull);
  });

  test('scanTimeout follows ping', () {
    expect(scanTimeout(1).inMilliseconds, 200);
    expect(scanTimeout(100).inMilliseconds, 450);
    expect(scanTimeout(5000).inMilliseconds, 1500);
    expect(scanTimeout(null).inMilliseconds, 600);
  });

  test('scanPorts finds a listening port', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((s) => s.destroy());
    final open = <int>[];
    var done = 0;
    await scanPorts(InternetAddress.loopbackIPv4, [server.port, server.port + 1],
        cancelled: () => false, onOpen: (p, _) => open.add(p), onDone: () => done++);
    await server.close();
    expect(open, [server.port]);
    expect(done, 2);
  });
}
