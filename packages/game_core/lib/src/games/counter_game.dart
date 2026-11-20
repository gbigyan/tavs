import 'dart:math';

import '../game.dart';

/// A trivial shared counter used to prove the multiplayer loop:
/// any player taps, everyone sees the number go up.
class CounterGame extends GameRules {
  const CounterGame();

  @override
  String get id => 'counter';

  @override
  String get displayName => 'Tap Counter';

  @override
  int get minPlayers => 1;

  @override
  int get maxPlayers => 10;

  @override
  Map<String, Object?> initialState(List<String> playerIds, Random random) => {
        'count': 0,
        'lastBy': null,
      };

  @override
  Map<String, Object?> apply(
    Map<String, Object?> state,
    String playerId,
    Map<String, Object?> action,
    Random random,
  ) {
    switch (action['type']) {
      case 'increment':
        final count = (state['count'] as int? ?? 0) + 1;
        return {'count': count, 'lastBy': playerId};
      default:
        throw IllegalAction('Unknown action: ${action['type']}');
    }
  }
}
