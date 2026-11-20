import 'dart:io';

import 'package:game_host/game_host.dart';

class LocalHost {
  static HostServer? _server;

  static bool get supported => true;
  static bool get running => _server?.isRunning ?? false;

  /// Starts the host and returns this device's address on the local
  /// network (the hotspot or Wi-Fi) for other players to join.
  static Future<String> start({int port = 8080}) async {
    final server = _server ??= HostServer(port: port);
    await server.start();
    return _lanAddress();
  }

  static Future<void> stop() async {
    await _server?.stop();
    _server = null;
  }

  static Future<String> _lanAddress() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    final addresses = [
      for (final i in interfaces)
        for (final a in i.addresses) a.address,
    ];
    // Hotspots and home Wi-Fi use private ranges; prefer those.
    for (final prefix in ['192.168.', '172.', '10.']) {
      for (final a in addresses) {
        if (a.startsWith(prefix)) return a;
      }
    }
    return addresses.isNotEmpty ? addresses.first : '127.0.0.1';
  }
}
