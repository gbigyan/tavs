import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:game_core/game_core.dart';

import 'room.dart';

/// Hosts game rooms over WebSockets at `ws://<host>:<port>/ws`.
///
/// The same class runs in the cloud (`bin/server.dart`) and on a player's
/// device for offline play over a hotspot.
class HostServer {
  HostServer({
    this.port = 8080,
    this.roomCapacity = 8,
    this.emptyRoomTtl = const Duration(minutes: 5),
    this.webRoot,
    this.maxRooms = 500,
    this.maxConnections = 2000,
    this.maxMessageBytes = 4096,
    this.maxMessagesPerSecond = 20,
    this.maxFailedJoinsPerIp = 30,
    this.failedJoinWindow = const Duration(minutes: 10),
    this.trustProxyHeaders = false,
    this.catalog = games,
  }) : assert(roomCapacity >= 1 && roomCapacity <= 10);

  /// Port to bind. Use 0 to pick a free port (handy in tests).
  final int port;

  /// Upper bound on players per room. Each game may allow fewer.
  final int roomCapacity;

  /// How long a room with nobody connected is kept for reconnects.
  final Duration emptyRoomTtl;

  /// Folder with a web build (for example `app/build/web`) to serve at `/`,
  /// so the page and the WebSocket share one origin. Null serves no files.
  final String? webRoot;

  // Limits that keep a public server from being flooded.

  /// Rooms that can exist at once. Creating more returns an error.
  final int maxRooms;

  /// Open WebSockets at once. Extra upgrade requests get HTTP 503.
  final int maxConnections;

  /// Larger messages close the connection.
  final int maxMessageBytes;

  /// A connection sending faster than this is closed.
  final int maxMessagesPerSecond;

  /// Wrong room codes allowed per IP address in [failedJoinWindow] before
  /// that address is refused, so codes cannot be guessed by brute force.
  final int maxFailedJoinsPerIp;
  final Duration failedJoinWindow;

  /// Read the client IP from the `Fly-Client-IP` header. Only enable behind
  /// a proxy that sets it, or clients could fake their address.
  final bool trustProxyHeaders;

  /// Games that rooms can be created for, by id. Tests swap in faster ones.
  final Map<String, GameRules> catalog;

  int _connections = 0;
  final Map<String, List<DateTime>> _failedJoins = {};

  HttpServer? _http;
  final Map<String, Room> _rooms = {};
  final Random _rng = Random.secure();

  bool get isRunning => _http != null;

  /// The port actually bound (differs from [port] when [port] is 0).
  int get boundPort => _http?.port ?? port;

  int get roomCount => _rooms.length;

  Future<void> start({Object? address}) async {
    if (_http != null) return;
    final http =
        await HttpServer.bind(address ?? InternetAddress.anyIPv4, port);
    // Gzip responses for clients that accept it: the web app's main script
    // shrinks from about 2.7 MB to 0.8 MB.
    http.autoCompress = true;
    _http = http;
    http.listen(_onRequest);
  }

  Future<void> stop() async {
    final http = _http;
    if (http == null) return;
    _http = null;
    final rooms = _rooms.values.toList();
    _rooms.clear();
    for (final room in rooms) {
      room.dispose();
      for (final seat in room.seats.values) {
        await seat.socket?.close(WebSocketStatus.goingAway, 'Host stopped');
      }
    }
    await http.close(force: true);
  }

  // -------------------------------------------------------------------------
  // HTTP
  // -------------------------------------------------------------------------

  Future<void> _onRequest(HttpRequest request) async {
    final path = request.uri.path;
    if (path == '/ws' && WebSocketTransformer.isUpgradeRequest(request)) {
      if (_connections >= maxConnections) {
        request.response.statusCode = HttpStatus.serviceUnavailable;
        await request.response.close();
        return;
      }
      final ip = _clientIp(request);
      final socket = await WebSocketTransformer.upgrade(request);
      // Detects dead connections, e.g. a phone that left the hotspot.
      socket.pingInterval = const Duration(seconds: 5);
      _connections++;
      _Connection(socket, ip).listen(this);
      return;
    }
    if (path.startsWith('/api/rooms/') && request.method == 'GET') {
      return _roomInfo(request, path.substring('/api/rooms/'.length));
    }
    if (path == '/health') {
      request.response
        ..headers.contentType = ContentType.json
        ..write('{"ok":true,"rooms":${_rooms.length}}');
      await request.response.close();
      return;
    }
    if (webRoot != null &&
        (request.method == 'GET' || request.method == 'HEAD')) {
      await _serveFile(request, webRoot!);
      return;
    }
    request.response.statusCode = HttpStatus.notFound;
    await request.response.close();
  }

  /// `GET /api/rooms/CODE`: whether a room exists and which game it plays,
  /// so an old invite link can offer a new game instead of a dead join.
  /// Misses count as failed joins, so codes cannot be guessed this way.
  Future<void> _roomInfo(HttpRequest request, String code) async {
    final response = request.response
      ..headers.contentType = ContentType.json
      ..headers.set('Access-Control-Allow-Origin', '*')
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    final ip = _clientIp(request);
    if (_tooManyFailedJoins(ip)) {
      response
        ..statusCode = HttpStatus.tooManyRequests
        ..write('{"error":"Too many wrong codes. Try again later."}');
      return response.close();
    }
    final room = _rooms[code.trim().toUpperCase()];
    if (room == null) {
      _failedJoins.putIfAbsent(ip, () => []).add(DateTime.now());
      response.write('{"exists":false}');
    } else {
      response.write('{"exists":true,"gameId":"${room.game.id}"}');
    }
    return response.close();
  }

  static const _contentTypes = {
    'html': 'text/html; charset=utf-8',
    'js': 'text/javascript; charset=utf-8',
    'mjs': 'text/javascript; charset=utf-8',
    'css': 'text/css; charset=utf-8',
    'json': 'application/json',
    'wasm': 'application/wasm',
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'svg': 'image/svg+xml',
    'ico': 'image/x-icon',
    'ttf': 'font/ttf',
    'otf': 'font/otf',
    'woff2': 'font/woff2',
    'txt': 'text/plain; charset=utf-8',
  };

  Future<void> _serveFile(HttpRequest request, String root) async {
    final response = request.response;
    final segments = request.uri.pathSegments.where((s) => s.isNotEmpty);
    // Refuse anything that tries to climb out of the web folder.
    if (segments.any((s) => s == '..' || s.contains('/') || s.contains('\\'))) {
      response.statusCode = HttpStatus.badRequest;
      return response.close();
    }
    var file = File([root, ...segments].join('/'));
    if (segments.isEmpty || await FileSystemEntity.isDirectory(file.path)) {
      file = File([root, ...segments, 'index.html'].join('/'));
    }
    if (!await file.exists()) {
      // Unknown paths without a file extension are app routes.
      final last = segments.isEmpty ? '' : segments.last;
      if (last.contains('.')) {
        response.statusCode = HttpStatus.notFound;
        return response.close();
      }
      file = File('$root/index.html');
      if (!await file.exists()) {
        response.statusCode = HttpStatus.notFound;
        return response.close();
      }
    }

    final modified = (await file.lastModified()).toUtc();
    final since = request.headers.ifModifiedSince;
    // Flutter web file names are not content-hashed, so always revalidate.
    response.headers
      // Cross-origin isolation, so Flutter's WebAssembly renderer can draw
      // on a background thread and leave the main thread free for scrolling
      // and taps. "credentialless" still lets the page load Google's emoji
      // font and renderer files. Browsers without support ignore these.
      ..set('Cross-Origin-Opener-Policy', 'same-origin')
      ..set('Cross-Origin-Embedder-Policy', 'credentialless')
      ..set(HttpHeaders.cacheControlHeader, 'no-cache')
      ..set(HttpHeaders.lastModifiedHeader, HttpDate.format(modified));
    if (since != null &&
        !modified.isAfter(since.add(const Duration(seconds: 1)))) {
      response.statusCode = HttpStatus.notModified;
      return response.close();
    }
    final ext = file.path.split('.').last.toLowerCase();
    response.headers.set(HttpHeaders.contentTypeHeader,
        _contentTypes[ext] ?? 'application/octet-stream');
    if (request.method == 'HEAD') return response.close();
    await response.addStream(file.openRead());
    await response.close();
  }

  // -------------------------------------------------------------------------
  // Messages
  // -------------------------------------------------------------------------

  void _onMessage(_Connection conn, ClientMessage message) {
    switch (message) {
      case CreateRoom(:final name, :final gameId):
        _create(conn, name, gameId);
      case JoinRoom(:final code, :final name, :final token):
        _join(conn, code, name, token);
      case SendAction(:final action):
        _act(conn, action);
      case LeaveRoom():
        _leave(conn);
      case KickPlayer(:final playerId):
        _kick(conn, playerId);
      case SwitchGame(:final gameId):
        _switch(conn, gameId);
      case React(:final emoji):
        _react(conn, emoji);
    }
  }

  void _create(_Connection conn, String name, String gameId) {
    if (conn.seat != null) {
      return conn.send(const ErrorMessage('Already in a room'));
    }
    final game = catalog[gameId];
    if (game == null) return conn.send(ErrorMessage('Unknown game: $gameId'));
    final cleanName = _cleanName(name);
    if (cleanName == null) return conn.send(const ErrorMessage('Enter a name'));

    if (_rooms.length >= maxRooms) {
      return conn.send(
          const ErrorMessage('The server is busy. Try again in a minute.'));
    }

    final room = Room(
      code: _newRoomCode(),
      game: game,
      capacity: min(roomCapacity, game.maxPlayers),
    );
    _rooms[room.code] = room;
    final seat = _addSeat(room, cleanName);
    room.state = game.initialState([seat.id], _rng);
    _seatConnection(conn, room, seat);
  }

  void _join(_Connection conn, String code, String name, String? token) {
    if (conn.seat != null) {
      return conn.send(const ErrorMessage('Already in a room'));
    }
    if (_tooManyFailedJoins(conn.ip)) {
      return conn
          .send(const ErrorMessage('Too many wrong codes. Try again later.'));
    }
    final room = _rooms[code.trim().toUpperCase()];
    if (room == null) {
      // Forget stale addresses now and then so the map cannot grow forever.
      if (_failedJoins.length > 10000) {
        _failedJoins.keys.toList().forEach(_tooManyFailedJoins);
      }
      _failedJoins.putIfAbsent(conn.ip, () => []).add(DateTime.now());
      return conn.send(const ErrorMessage('Room not found'));
    }

    if (token != null && room.kickedTokens.contains(token)) {
      return conn.send(const ErrorMessage('You were removed from this room'));
    }

    // Reconnect: reclaim the existing seat.
    final existing = token == null ? null : room.seatForToken(token);
    if (existing != null) {
      final old = existing.socket;
      existing.socket = null;
      old?.close(seatTakenCloseCode, 'Seat taken by a new connection');
      return _seatConnection(conn, room, existing);
    }

    final cleanName = _cleanName(name);
    if (cleanName == null) return conn.send(const ErrorMessage('Enter a name'));
    if (room.kickedNames.contains(cleanName.toLowerCase())) {
      return conn.send(const ErrorMessage('You were removed from this room'));
    }

    // Same name as a player who lost connection: that is them coming back
    // without their token (a new device, or cleared storage).
    final sameName = room.seatForName(cleanName);
    if (sameName != null) {
      if (sameName.connected) {
        return conn.send(
            ErrorMessage('Someone called ${sameName.name} is already playing. '
                'Pick another name.'));
      }
      return _seatConnection(conn, room, sameName);
    }

    if (room.isFull) return conn.send(const ErrorMessage('Room is full'));
    final seat = _addSeat(room, cleanName);
    room.state = room.game.playerJoined(room.state, seat.id);
    _seatConnection(conn, room, seat);
  }

  void _act(_Connection conn, Map<String, Object?> action) {
    final room = conn.room;
    final seat = conn.seat;
    if (room == null || seat == null) {
      return conn.send(const ErrorMessage('Join a room first'));
    }
    final before = room.state;
    final streamed = room.game.isStreamed(action);
    // Stamp the time left on the game's timer, replacing any client value.
    final endsAt = room.timerEndsAt;
    if (!streamed && (endsAt != null || action.containsKey(timerLeftKey))) {
      action = {...action}..remove(timerLeftKey);
      if (endsAt != null) {
        action[timerLeftKey] =
            max(0, endsAt.difference(DateTime.now()).inMilliseconds);
      }
    }
    try {
      room.state = room.game.apply(room.state, seat.id, action, _rng);
    } on IllegalAction catch (e) {
      return conn.send(ErrorMessage(e.reason));
    }
    if (streamed) {
      // Everyone else gets just this action, not the whole state again.
      if (!identical(before, room.state)) room.relay(seat.id, action);
      return;
    }
    _broadcast(room);
  }

  void _leave(_Connection conn) {
    final room = conn.room;
    final seat = conn.seat;
    conn.room = null;
    conn.seat = null;
    if (room == null || seat == null) return;
    room.seats.remove(seat.id);
    room.state = room.game.playerLeft(room.state, seat.id);
    if (room.seats.isEmpty) {
      room.dispose();
      _rooms.remove(room.code);
      return;
    }
    _broadcast(room);
    _expireIfEmpty(room);
  }

  void _kick(_Connection conn, String targetId) {
    final room = conn.room;
    final seat = conn.seat;
    if (room == null || seat == null) return;
    if (room.hostId != seat.id) {
      return conn.send(const ErrorMessage('Only the host can remove players'));
    }
    final target = room.seats[targetId];
    if (target == null || target.id == seat.id) return;

    room.seats.remove(target.id);
    room.kickedNames.add(target.name.trim().toLowerCase());
    room.kickedTokens.add(target.token);
    // Detach first, so the closing socket is not treated as a drop.
    final socket = target.socket;
    target.socket = null;
    socket?.close(kickedCloseCode, 'Removed by the host');
    room.state = room.game.playerLeft(room.state, target.id);
    _broadcast(room);
  }

  /// The host starts the room over with another game (or the same one),
  /// keeping every seat, in order.
  void _switch(_Connection conn, String gameId) {
    final room = conn.room;
    final seat = conn.seat;
    if (room == null || seat == null) return;
    if (room.hostId != seat.id) {
      return conn.send(const ErrorMessage('Only the host can change the game'));
    }
    final game = catalog[gameId];
    if (game == null) return conn.send(ErrorMessage('Unknown game: $gameId'));
    final capacity = min(roomCapacity, game.maxPlayers);
    if (room.seats.length > capacity) {
      return conn.send(ErrorMessage(
          '${game.displayName} takes at most $capacity players'));
    }
    room.cancelTimer();
    room
      ..game = game
      ..capacity = capacity;
    final ids = room.seats.keys.toList();
    var state = game.initialState([ids.first], _rng);
    for (final id in ids.skip(1)) {
      state = game.playerJoined(state, id);
    }
    room.state = state;
    for (final s in room.seats.values) {
      s.sentHeavy.clear();
    }
    _broadcast(room);
  }

  /// Passes a reaction on to everyone, at most a few a second per player.
  void _react(_Connection conn, String emoji) {
    final room = conn.room;
    final seat = conn.seat;
    if (room == null || seat == null || !reactionEmojis.contains(emoji)) {
      return;
    }
    final now = DateTime.now();
    final last = seat.lastReaction;
    if (last != null && now.difference(last) < reactionGap) return;
    seat.lastReaction = now;
    room.sendAll(Reaction(from: seat.id, emoji: emoji));
  }

  /// Reactions closer together than this from one player are dropped.
  static const reactionGap = Duration(milliseconds: 250);

  void _onDisconnect(_Connection conn) {
    _connections--;
    final room = conn.room;
    final seat = conn.seat;
    // Ignore if the seat has already moved to a newer connection.
    if (room == null || seat == null || !identical(seat.socket, conn.socket)) {
      return;
    }
    seat.socket = null;
    if (!isRunning) return;
    _broadcast(room);
    _expireIfEmpty(room);
  }

  // -------------------------------------------------------------------------
  // Helpers
  // -------------------------------------------------------------------------

  void _seatConnection(_Connection conn, Room room, Seat seat) {
    seat.socket = conn.socket;
    seat.sentHeavy.clear(); // A new connection has nothing yet.
    conn
      ..room = room
      ..seat = seat;
    room.expiry?.cancel();
    room.expiry = null;
    conn.send(Welcome(
      code: room.code,
      playerId: seat.id,
      token: seat.token,
      gameId: room.game.id,
    ));
    _broadcast(room);
  }

  /// Sends everyone the new state, after starting or stopping the game's
  /// timer to match it.
  void _broadcast(Room room) {
    _syncTimer(room);
    room.broadcast();
  }

  void _syncTimer(Room room) {
    final timer = room.game.timer(room.state);
    if (timer?.key == room.timerKey) return;
    room.cancelTimer();
    if (timer == null) return;
    room
      ..timerKey = timer.key
      ..timerEndsAt = DateTime.now().add(timer.after)
      ..turnTimer = Timer(timer.after, () => _fireTimer(room, timer));
  }

  void _fireTimer(Room room, GameTimer timer) {
    room.turnTimer = null;
    if (!identical(_rooms[room.code], room)) return;
    try {
      room.state =
          room.game.apply(room.state, hostPlayerId, timer.action, _rng);
    } on IllegalAction {
      // The game moved on; nothing to do.
    }
    _broadcast(room);
  }

  Seat _addSeat(Room room, String name) {
    final seat = Seat(id: room.nextPlayerId(), name: name, token: _newToken());
    room.seats[seat.id] = seat;
    return seat;
  }

  void _expireIfEmpty(Room room) {
    if (!room.hasNoConnectedPlayers) return;
    room.expiry?.cancel();
    room.expiry = Timer(emptyRoomTtl, () {
      if (!room.hasNoConnectedPlayers) return;
      room.dispose();
      _rooms.remove(room.code);
    });
  }

  String _clientIp(HttpRequest request) {
    if (trustProxyHeaders) {
      final forwarded = request.headers.value('fly-client-ip');
      if (forwarded != null && forwarded.isNotEmpty) return forwarded;
    }
    return request.connectionInfo?.remoteAddress.address ?? 'unknown';
  }

  bool _tooManyFailedJoins(String ip) {
    final cutoff = DateTime.now().subtract(failedJoinWindow);
    final times = _failedJoins[ip];
    if (times == null) return false;
    times.removeWhere((t) => t.isBefore(cutoff));
    if (times.isEmpty) {
      _failedJoins.remove(ip);
      return false;
    }
    return times.length >= maxFailedJoinsPerIp;
  }

  String? _cleanName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    return trimmed.length > 20 ? trimmed.substring(0, 20) : trimmed;
  }

  // No I or O, so codes are easy to read aloud and type.
  static const _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ';

  String _newRoomCode() {
    while (true) {
      final code = String.fromCharCodes(List.generate(
        4,
        (_) => _codeAlphabet.codeUnitAt(_rng.nextInt(_codeAlphabet.length)),
      ));
      if (!_rooms.containsKey(code)) return code;
    }
  }

  String _newToken() => List.generate(
        16,
        (_) => _rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
}

/// One WebSocket and the seat it currently holds, if any.
class _Connection {
  _Connection(this.socket, this.ip);

  final WebSocket socket;
  final String ip;
  Room? room;
  Seat? seat;

  // Messages in the current one-second window, for rate limiting.
  int _windowCount = 0;
  DateTime _windowStart = DateTime.now();

  bool _overRate(int limit) {
    final now = DateTime.now();
    if (now.difference(_windowStart) >= const Duration(seconds: 1)) {
      _windowStart = now;
      _windowCount = 0;
    }
    return ++_windowCount > limit;
  }

  void send(ServerMessage message) => socket.add(message.encode());

  void listen(HostServer server) {
    socket.listen(
      (data) {
        if (data is! String) return;
        if (data.length > server.maxMessageBytes) {
          socket.close(WebSocketStatus.messageTooBig, 'Message too big');
          return;
        }
        if (_overRate(server.maxMessagesPerSecond)) {
          socket.close(WebSocketStatus.policyViolation, 'Too many messages');
          return;
        }
        final ClientMessage message;
        try {
          message = ClientMessage.decode(data);
        } catch (_) {
          send(const ErrorMessage('Malformed message'));
          return;
        }
        server._onMessage(this, message);
      },
      onDone: () => server._onDisconnect(this),
      onError: (_) {},
      cancelOnError: true,
    );
  }
}
