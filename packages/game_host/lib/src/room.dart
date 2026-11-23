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

  /// The heavy state values (see `GameRules.heavyKeys`) this connection
  /// already has, so unchanged ones are not sent again. Reset whenever a
  /// new connection takes the seat.
  final Map<String, Object?> sentHeavy = {};

  /// When this player last sent a reaction, to keep them from spamming.
  DateTime? lastReaction;

  bool get connected => socket != null;
}

class Room {
  Room({required this.code, required this.game, required this.capacity});

  final String code;

  /// What the room is playing. The host can switch it.
  GameRules game;
  int capacity;

  /// Seats in join order, keyed by player id.
  final Map<String, Seat> seats = {};
  Map<String, Object?> state = const {};
  Timer? expiry;
  int _nextId = 1;

  // The game's own timer (see GameRules.timer).
  String? timerKey;
  Timer? turnTimer;
  DateTime? timerEndsAt;

  void cancelTimer() {
    turnTimer?.cancel();
    turnTimer = null;
    timerKey = null;
    timerEndsAt = null;
  }

  /// Stops every timer, for a room that is being thrown away.
  void dispose() {
    expiry?.cancel();
    expiry = null;
    cancelTimer();
  }

  String nextPlayerId() => 'p${_nextId++}';

  bool get isFull => seats.length >= capacity;

  bool get hasNoConnectedPlayers => seats.values.every((s) => !s.connected);

  /// Names (lowercase) and tokens of players the host removed; they may
  /// not come back.
  final Set<String> kickedNames = {};
  final Set<String> kickedTokens = {};

  /// The host is whoever has been in the room longest: the creator, or the
  /// next oldest once the creator leaves.
  String? get hostId => seats.isEmpty ? null : seats.keys.first;

  Seat? seatForName(String name) {
    final wanted = name.trim().toLowerCase();
    for (final seat in seats.values) {
      if (seat.name.trim().toLowerCase() == wanted) return seat;
    }
    return null;
  }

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
    final timerMs = timerEndsAt
        ?.difference(DateTime.now())
        .inMilliseconds
        .clamp(0, 1 << 31);
    final heavy = game.heavyKeys;
    for (final seat in seats.values) {
      final socket = seat.socket;
      if (socket == null) continue;
      final view = game.viewFor(state, seat.id);
      final kept = <String>[];
      for (final key in heavy) {
        if (!view.containsKey(key)) continue;
        if (seat.sentHeavy.containsKey(key) &&
            identical(view[key], seat.sentHeavy[key])) {
          view.remove(key);
          kept.add(key);
        } else {
          seat.sentHeavy[key] = view[key];
        }
      }
      socket.add(RoomUpdate(
        players: players,
        state: view,
        timerMs: timerMs,
        kept: kept,
        gameId: game.id,
      ).encode());
    }
  }

  /// Sends [message] to every connected player.
  void sendAll(ServerMessage message) {
    final encoded = message.encode();
    for (final seat in seats.values) {
      seat.socket?.add(encoded);
    }
  }

  /// Passes a streamed action from [fromId] to everyone else.
  void relay(String fromId, Map<String, Object?> action) {
    final message = Relay(from: fromId, action: action).encode();
    final heavy = game.heavyKeys;
    for (final seat in seats.values) {
      if (seat.id == fromId || seat.socket == null) continue;
      seat.socket!.add(message);
      // Folding in the relay brings their copy level with ours.
      if (heavy.isNotEmpty) {
        final view = game.viewFor(state, seat.id);
        for (final key in heavy) {
          if (view.containsKey(key)) seat.sentHeavy[key] = view[key];
        }
      }
    }
  }
}
