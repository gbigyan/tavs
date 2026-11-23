import 'dart:convert';

import 'player.dart';

/// Messages are JSON text frames over a WebSocket at `/ws`.
///
/// Client -> host: create, join, action, leave, kick, switch, react.
/// Host -> client: welcome, room, relay, reaction, error.

/// WebSocket close code the host uses when the same seat connects again
/// from another tab or device. The old connection must not reconnect, or
/// the two would keep taking the seat from each other.
const seatTakenCloseCode = 4001;

/// WebSocket close code for a player the host removed from the room. The
/// client must not reconnect.
const kickedCloseCode = 4002;

/// Emoji players can send to the whole room as a quick reaction.
const reactionEmojis = ['😂', '😮', '👏', '❤️', '🔥', '😭', '🎉', '🙈'];

Map<String, Object?> _asMap(Object? value) =>
    Map<String, Object?>.from(value as Map);

// ---------------------------------------------------------------------------
// Client to host
// ---------------------------------------------------------------------------

sealed class ClientMessage {
  const ClientMessage();

  Map<String, Object?> toJson();

  String encode() => jsonEncode(toJson());

  static ClientMessage decode(String raw) {
    final json = _asMap(jsonDecode(raw));
    return switch (json['type']) {
      'create' => CreateRoom(
          name: json['name'] as String,
          gameId: json['gameId'] as String,
        ),
      'join' => JoinRoom(
          code: json['code'] as String,
          name: json['name'] as String,
          token: json['token'] as String?,
        ),
      'action' => SendAction(_asMap(json['action'])),
      'leave' => const LeaveRoom(),
      'kick' => KickPlayer(json['playerId'] as String),
      'switch' => SwitchGame(json['gameId'] as String),
      'react' => React(json['emoji'] as String),
      _ => throw FormatException('Unknown client message: ${json['type']}'),
    };
  }
}

/// Create a new room and take the first seat.
class CreateRoom extends ClientMessage {
  const CreateRoom({required this.name, required this.gameId});
  final String name;
  final String gameId;

  @override
  Map<String, Object?> toJson() => {
        'type': 'create',
        'name': name,
        'gameId': gameId,
      };
}

/// Join a room by code. Pass [token] to reclaim a seat after a disconnect.
class JoinRoom extends ClientMessage {
  const JoinRoom({required this.code, required this.name, this.token});
  final String code;
  final String name;
  final String? token;

  @override
  Map<String, Object?> toJson() => {
        'type': 'join',
        'code': code,
        'name': name,
        if (token != null) 'token': token,
      };
}

/// A game move. The shape of [action] is defined by each game.
class SendAction extends ClientMessage {
  const SendAction(this.action);
  final Map<String, Object?> action;

  @override
  Map<String, Object?> toJson() => {'type': 'action', 'action': action};
}

/// Remove another player from the room. Only the host (the player who has
/// been in the room longest) may do this.
class KickPlayer extends ClientMessage {
  const KickPlayer(this.playerId);
  final String playerId;

  @override
  Map<String, Object?> toJson() => {'type': 'kick', 'playerId': playerId};
}

/// Start the room over with [gameId], keeping everyone in it. The same
/// game restarts it. Only the host may do this.
class SwitchGame extends ClientMessage {
  const SwitchGame(this.gameId);
  final String gameId;

  @override
  Map<String, Object?> toJson() => {'type': 'switch', 'gameId': gameId};
}

/// Send one of [reactionEmojis] to everyone in the room.
class React extends ClientMessage {
  const React(this.emoji);
  final String emoji;

  @override
  Map<String, Object?> toJson() => {'type': 'react', 'emoji': emoji};
}

/// Give up the seat for good.
class LeaveRoom extends ClientMessage {
  const LeaveRoom();

  @override
  Map<String, Object?> toJson() => {'type': 'leave'};
}

// ---------------------------------------------------------------------------
// Host to client
// ---------------------------------------------------------------------------

sealed class ServerMessage {
  const ServerMessage();

  Map<String, Object?> toJson();

  String encode() => jsonEncode(toJson());

  static ServerMessage decode(String raw) {
    final json = _asMap(jsonDecode(raw));
    return switch (json['type']) {
      'welcome' => Welcome(
          code: json['code'] as String,
          playerId: json['playerId'] as String,
          token: json['token'] as String,
          gameId: json['gameId'] as String,
        ),
      'room' => RoomUpdate(
          players: [
            for (final p in json['players'] as List)
              PlayerInfo.fromJson(_asMap(p)),
          ],
          state: _asMap(json['state']),
          timerMs: json['timerMs'] as int?,
          kept: (json['kept'] as List?)?.cast<String>() ?? const [],
          gameId: json['gameId'] as String?,
        ),
      'relay' => Relay(
          from: json['from'] as String,
          action: _asMap(json['action']),
        ),
      'reaction' => Reaction(
          from: json['from'] as String,
          emoji: json['emoji'] as String,
        ),
      'error' => ErrorMessage(json['reason'] as String),
      _ => throw FormatException('Unknown server message: ${json['type']}'),
    };
  }
}

/// Sent once you hold a seat. Keep [token] to reconnect later.
class Welcome extends ServerMessage {
  const Welcome({
    required this.code,
    required this.playerId,
    required this.token,
    required this.gameId,
  });
  final String code;
  final String playerId;
  final String token;
  final String gameId;

  @override
  Map<String, Object?> toJson() => {
        'type': 'welcome',
        'code': code,
        'playerId': playerId,
        'token': token,
        'gameId': gameId,
      };
}

/// Full room snapshot, broadcast after every change.
class RoomUpdate extends ServerMessage {
  const RoomUpdate({
    required this.players,
    required this.state,
    this.timerMs,
    this.kept = const [],
    this.gameId,
  });
  final List<PlayerInfo> players;
  final Map<String, Object?> state;

  /// Milliseconds left on the game's timer, if one is running.
  final int? timerMs;

  /// State keys left out because they have not changed since this player
  /// last received them: keep the previous values (see
  /// `GameRules.heavyKeys`).
  final List<String> kept;

  /// The game the room is playing. It changes when the host switches.
  final String? gameId;

  @override
  Map<String, Object?> toJson() => {
        'type': 'room',
        'players': [for (final p in players) p.toJson()],
        'state': state,
        if (timerMs != null) 'timerMs': timerMs,
        if (kept.isNotEmpty) 'kept': kept,
        if (gameId != null) 'gameId': gameId,
      };
}

/// Someone in the room sent a reaction.
class Reaction extends ServerMessage {
  const Reaction({required this.from, required this.emoji});
  final String from;
  final String emoji;

  @override
  Map<String, Object?> toJson() =>
      {'type': 'reaction', 'from': from, 'emoji': emoji};
}

/// A streamed action from another player (see `GameRules.isStreamed`).
class Relay extends ServerMessage {
  const Relay({required this.from, required this.action});
  final String from;
  final Map<String, Object?> action;

  @override
  Map<String, Object?> toJson() => {
        'type': 'relay',
        'from': from,
        'action': action,
      };
}

class ErrorMessage extends ServerMessage {
  const ErrorMessage(this.reason);
  final String reason;

  @override
  Map<String, Object?> toJson() => {'type': 'error', 'reason': reason};
}
