import 'dart:async';
import 'dart:io';

import 'package:game_core/game_core.dart';

/// One player's place in a room. Survives disconnects so the player can
/// come back with their token.
class Seat {
  Seat({required this.id, required this.name, required this.token});

  final String id;
  final String name;
  final String token;
  WebSocket? socket;

  bool get connected => socket != null;
}

class Room {
  Room({required this.code, required this.game, required this.capacity});

  final String code;
  final GameRules game;
  final int capacity;

  /// Seats in join order, keyed by player id.
  final Map<String, Seat> seats = {};
  Map<String, Object?> state = const {};
  Timer? expiry;
  int _nextId = 1;

  String nextPlayerId() => 'p${_nextId++}';

  bool get isFull => seats.length >= capacity;

  bool get hasNoConnectedPlayers => seats.values.every((s) => !s.connected);

  Seat? seatForToken(String token) {
    for (final seat in seats.values) {
      if (seat.token == token) return seat;
    }
    return null;
  }

  /// Sends each connected player their own view of the room.
  void broadcast() {
    final players = [
      for (final s in seats.values)
        PlayerInfo(id: s.id, name: s.name, connected: s.connected),
    ];
    for (final seat in seats.values) {
      final socket = seat.socket;
      if (socket == null) continue;
      socket.add(RoomUpdate(
        players: players,
        state: game.viewFor(state, seat.id),
      ).encode());
    }
  }
}
