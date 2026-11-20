// Runs the room server on this device for offline play.
// On web there is no dart:io, so the stub reports it as unsupported.
export 'local_host_stub.dart' if (dart.library.io) 'local_host_io.dart';
