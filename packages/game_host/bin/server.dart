import 'dart:io';

import 'package:game_host/game_host.dart';

/// Standalone host for local development and online play.
///
///   dart run bin/server.dart
///   PORT=9000 dart run bin/server.dart
///   WEB_ROOT=../../app/build/web dart run bin/server.dart   # also serve the site
Future<void> main() async {
  final env = Platform.environment;
  final port = int.tryParse(env['PORT'] ?? '') ?? 8080;
  final webRoot = env['WEB_ROOT'];
  if (webRoot != null && !Directory(webRoot).existsSync()) {
    stderr
        .writeln('WEB_ROOT not found: $webRoot (run flutter build web first)');
    exit(64);
  }
  final server = HostServer(
    port: port,
    webRoot: webRoot,
    // On Fly.io the real client address arrives in a header from Fly's proxy.
    trustProxyHeaders: env.containsKey('FLY_APP_NAME'),
  );
  await server.start();
  stdout.writeln('Tavs host on port ${server.boundPort} (WebSocket path /ws)');
  if (webRoot != null) {
    stdout.writeln('Serving $webRoot at http://localhost:${server.boundPort}/');
  }

  // Fly sends SIGINT to stop a machine; plain `docker stop` sends SIGTERM.
  for (final signal in [ProcessSignal.sigint, ProcessSignal.sigterm]) {
    signal.watch().listen((_) async {
      await server.stop();
      exit(0);
    });
  }
}
