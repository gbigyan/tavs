import 'dart:math';

import 'games/counter_game.dart';
import 'games/in_sync_game.dart';

/// A game plugged into the hub.
///
/// Implementations must be pure: same input, same output, no I/O.
/// Randomness comes in through the [Random] the host passes, so dice and
/// shuffles happen on the host and tests can use a seeded one.
/// State is a JSON-compatible map so it can be sent over the wire as is.
/// Never mutate the state you are given; return a new map.
abstract class GameRules {
  const GameRules();

  /// Stable identifier sent over the wire, e.g. `in_sync`.
  String get id;

  /// Name shown to players.
  String get displayName;

  int get minPlayers;
  int get maxPlayers;

  /// State for a freshly created room. [playerIds] holds the creator.
  Map<String, Object?> initialState(List<String> playerIds, Random random);

  /// Applies [action] by [playerId] and returns the new state.
  /// Throws [IllegalAction] if the move is not allowed.
  Map<String, Object?> apply(
    Map<String, Object?> state,
    String playerId,
    Map<String, Object?> action,
    Random random,
  );

  /// Called when a new player takes a seat (not on reconnect).
  Map<String, Object?> playerJoined(
    Map<String, Object?> state,
    String playerId,
  ) => state;

  /// Called when a player gives up their seat for good (not on disconnect).
  Map<String, Object?> playerLeft(
    Map<String, Object?> state,
    String playerId,
  ) => state;

  /// What [playerId] is allowed to see. Override to hide secrets such as
  /// other players' answers or cards. The default shows everything.
  Map<String, Object?> viewFor(Map<String, Object?> state, String playerId) =>
      state;
}

/// Thrown by [GameRules.apply] when a move is rejected.
class IllegalAction implements Exception {
  const IllegalAction(this.reason);
  final String reason;

  @override
  String toString() => 'IllegalAction: $reason';
}

/// Every game the hub knows about, by [GameRules.id].
const Map<String, GameRules> games = {
  'counter': CounterGame(),
  'in_sync': InSyncGame(),
};
