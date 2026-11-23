import 'dart:math';

import 'games/bagh_chal_game.dart';
import 'games/counter_game.dart';
import 'games/hangman_game.dart';
import 'games/in_sync_game.dart';
import 'games/most_likely_to_game.dart';
import 'games/odd_one_out_game.dart';
import 'games/sketch_game.dart';
import 'games/snakes_ladders_game.dart';
import 'games/who_game.dart';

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
  ) =>
      state;

  /// Called when a player gives up their seat for good (not on disconnect).
  Map<String, Object?> playerLeft(
    Map<String, Object?> state,
    String playerId,
  ) =>
      state;

  /// What [playerId] is allowed to see. Override to hide secrets such as
  /// other players' answers or cards. The default shows everything.
  Map<String, Object?> viewFor(Map<String, Object?> state, String playerId) =>
      state;

  /// A move the host makes by itself after a delay, such as "time's up".
  /// The host asks after every change. While the returned [GameTimer.key]
  /// stays the same the timer keeps running; a new key restarts it and
  /// null cancels it. The action arrives with [hostPlayerId] as the player.
  GameTimer? timer(Map<String, Object?> state) => null;

  /// Actions sent many times a second, such as pen strokes. The host
  /// applies them as usual, but instead of sending everyone the whole state
  /// it relays just the action, and clients fold it into their copy with
  /// [applyStreamed]. Streamed actions must not need hiding from anyone.
  bool isStreamed(Map<String, Object?> action) => false;

  /// Large state entries (such as a drawing) that players usually already
  /// have. The host sends each one only when it changed since that player
  /// last received it; otherwise the update lists it in `kept` and the
  /// player keeps their copy. Values must be replaced, never changed in
  /// place, so "unchanged" can be checked by identity.
  Set<String> get heavyKeys => const {};

  /// Folds a relayed streamed [action] into a player's [view]. Must not
  /// throw; ignore anything that does not fit.
  Map<String, Object?> applyStreamed(
    Map<String, Object?> view,
    String playerId,
    Map<String, Object?> action,
  ) =>
      view;
}

/// The player id the host uses for moves it makes itself.
const hostPlayerId = '';

/// While a game timer runs, the host adds this key to every action it
/// applies: the milliseconds left, by the host's clock. Anything a client
/// sent under this key is replaced, so speed bonuses cannot be faked.
const timerLeftKey = 'timerLeftMs';

/// See [GameRules.timer].
class GameTimer {
  const GameTimer({
    required this.key,
    required this.after,
    required this.action,
  });

  final String key;
  final Duration after;
  final Map<String, Object?> action;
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
  'sketch': SketchGame(),
  'who_is_it': WhoGame(),
  'odd_one_out': OddOneOutGame(),
  'most_likely_to': MostLikelyToGame(),
  'bagh_chal': BaghChalGame(),
  'hangman': HangmanGame(),
  'snakes_ladders': SnakesLaddersGame(),
};
