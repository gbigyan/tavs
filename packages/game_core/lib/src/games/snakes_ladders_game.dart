import 'dart:math';

import '../game.dart';

/// Snakes and Ladders, as it began: Moksha Patam, the ancient Indian game
/// of karma. Ladders are virtues that lift you up; snakes are vices that
/// drag you down. First to square [goal] (moksha, liberation) wins.
///
/// Rules:
/// - Players take turns rolling one die and moving that many squares.
///   Everyone starts off the board (square 0) and needs a 1 to enter it,
///   onto square 1.
/// - Landing on the foot of a ladder climbs it; landing on a snake's head
///   slides down to its tail.
/// - Ending a move on another player's square bumps them back to the
///   start, where they need a 1 again.
/// - You must land on [goal] exactly. A roll that would go past it
///   bounces back by the extra squares.
/// - A 1 or a 6 rolls again (even at the start), but a third such roll
///   in a row loses the turn without moving.
/// - A player who does not roll within [rollTime] has the host roll for
///   them, so nobody waits on someone who wandered off.
///
/// Phases: `lobby` → `playing` → `done` (→ `playing` on a rematch).
///
/// Actions:
/// - `{type: start}` from `lobby` or `done`. Anyone.
/// - `{type: roll}` from the player whose turn it is.
/// - `{type: roll, move}` from the host when the turn's time is up.
class SnakesLaddersGame extends GameRules {
  const SnakesLaddersGame({this.rollTime = const Duration(seconds: 15)});

  final Duration rollTime;

  static const goal = 100;
  /// Bonus rolls in a row that lose the turn instead.
  static const bonusesToForfeit = 3;

  /// Whether [die] earns another roll.
  static bool rollsAgain(int die) => die == 1 || die == 6;

  /// Ladders, foot → top, each named for the virtue that lifts you.
  static const ladders = <int, ({int to, String name})>{
    2: (to: 23, name: 'Generosity'),
    9: (to: 31, name: 'Faith'),
    21: (to: 42, name: 'Knowledge'),
    28: (to: 84, name: 'Devotion'),
    36: (to: 44, name: 'Kindness'),
    51: (to: 67, name: 'Truthfulness'),
    71: (to: 91, name: 'Courage'),
    80: (to: 100, name: 'Wisdom'),
  };

  /// Snakes, head → tail, each named for the vice that drags you down.
  static const snakes = <int, ({int to, String name})>{
    16: (to: 6, name: 'Greed'),
    47: (to: 26, name: 'Anger'),
    49: (to: 11, name: 'Vanity'),
    56: (to: 53, name: 'Envy'),
    62: (to: 19, name: 'Laziness'),
    64: (to: 60, name: 'Lying'),
    87: (to: 24, name: 'Pride'),
    93: (to: 73, name: 'Selfishness'),
    95: (to: 75, name: 'Theft'),
    98: (to: 78, name: 'Cruelty'),
  };

  @override
  String get id => 'snakes_ladders';

  @override
  String get displayName => 'Snakes and Ladders';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 6;

  @override
  Map<String, Object?> initialState(List<String> playerIds, Random random) => {
        'phase': 'lobby',
        'players': List<String>.of(playerIds),
        'game': 0,
        'wins': <String, Object?>{},
        'rollSeconds': rollTime.inSeconds,
      };

  @override
  Map<String, Object?> apply(
    Map<String, Object?> state,
    String playerId,
    Map<String, Object?> action,
    Random random,
  ) {
    final phase = state['phase'];
    switch (action['type']) {
      case 'start':
        if (phase == 'playing') return state;
        if (_players(state).length < minPlayers) {
          throw const IllegalAction('Waiting for at least one more player');
        }
        return _newGame(state);

      case 'roll':
        if (phase != 'playing') return state;
        if (playerId == hostPlayerId) {
          // Time ran out on this turn: roll for whoever's turn it is.
          if (action['move'] != state['move']) return state;
          return roll(state, random.nextInt(6) + 1, auto: true);
        }
        if (playerId != state['turn']) {
          throw const IllegalAction('Wait for your turn');
        }
        return roll(state, random.nextInt(6) + 1);

      default:
        throw IllegalAction('Unknown action: ${action['type']}');
    }
  }

  /// Plays a roll of [die] for the player whose turn it is. Public so
  /// tests can pick the die.
  Map<String, Object?> roll(
    Map<String, Object?> state,
    int die, {
    bool auto = false,
  }) {
    final by = state['turn'] as String;
    final positions = _map(state['positions']);
    final from = positions[by] as int? ?? 0;
    final streak = rollsAgain(die) ? (state['streak'] as int? ?? 0) + 1 : 0;
    final stats = _map(state['stats']);
    final mine = _map(stats[by]);
    mine['rolls'] = (mine['rolls'] as int? ?? 0) + 1;

    final move = <String, Object?>{
      'by': by,
      'die': die,
      'from': from,
      if (auto) 'auto': true,
    };
    var next = <String, Object?>{
      ...state,
      'move': (state['move'] as int? ?? 0) + 1,
    };

    if (streak >= bonusesToForfeit) {
      stats[by] = mine;
      return {
        ...next,
        'lastRoll': {...move, 'to': from, 'forfeit': true},
        'stats': stats,
        'streak': 0,
        'turn': _after(state, by),
      };
    }

    // Off the board, only a 1 gets you on.
    if (from == 0 && die != 1) {
      stats[by] = mine;
      next = {
        ...next,
        'lastRoll': {...move, 'to': 0, 'stuck': true},
        'stats': stats,
      };
      return rollsAgain(die)
          ? {...next, 'streak': streak}
          : {...next, 'streak': 0, 'turn': _after(state, by)};
    }

    var landed = from + die;
    var bounced = false;
    if (landed > goal) {
      landed = goal - (landed - goal);
      bounced = true;
    }
    var to = landed;
    Map<String, Object?>? via;
    final ladder = ladders[landed];
    final snake = snakes[landed];
    if (ladder != null) {
      to = ladder.to;
      via = {'kind': 'ladder', 'at': landed, 'name': ladder.name};
      mine['ladders'] = (mine['ladders'] as int? ?? 0) + 1;
    } else if (snake != null) {
      to = snake.to;
      via = {'kind': 'snake', 'at': landed, 'name': snake.name};
      mine['snakes'] = (mine['snakes'] as int? ?? 0) + 1;
    }
    positions[by] = to;
    // Anyone already on that square goes back to the start.
    final bumped = <String>[];
    if (to != goal) {
      for (final e in positions.entries) {
        if (e.key != by && e.value == to) bumped.add(e.key);
      }
      for (final p in bumped) {
        positions[p] = 0;
        final theirs = _map(stats[p]);
        theirs['bumped'] = (theirs['bumped'] as int? ?? 0) + 1;
        stats[p] = theirs;
      }
      if (bumped.isNotEmpty) {
        mine['bumps'] = (mine['bumps'] as int? ?? 0) + bumped.length;
      }
    }
    stats[by] = mine;
    next = {
      ...next,
      'positions': positions,
      'stats': stats,
      'lastRoll': {
        ...move,
        'to': to,
        if (bounced) 'bounced': true,
        if (via != null) 'via': via,
        if (bumped.isNotEmpty) 'bumped': bumped,
      },
    };

    if (to == goal) {
      final wins = _map(state['wins']);
      wins[by] = (wins[by] as int? ?? 0) + 1;
      return {
        ...next,
        'phase': 'done',
        'winner': by,
        'wins': wins,
        'game': (state['game'] as int? ?? 0) + 1,
        'streak': 0,
      };
    }
    // A 1 or a 6 goes again; anything else passes the die on.
    return rollsAgain(die)
        ? {...next, 'streak': streak}
        : {...next, 'streak': 0, 'turn': _after(state, by)};
  }

  @override
  GameTimer? timer(Map<String, Object?> state) {
    if (state['phase'] != 'playing') return null;
    final move = state['move'];
    return GameTimer(
      key: 'roll:$move',
      after: rollTime,
      action: {'type': 'roll', 'move': move},
    );
  }

  @override
  Map<String, Object?> playerJoined(
    Map<String, Object?> state,
    String playerId,
  ) {
    final players = _players(state);
    if (players.contains(playerId)) return state;
    // A latecomer starts off the board and takes turns like everyone else.
    return {
      ...state,
      'players': [...players, playerId],
      if (state['phase'] == 'playing')
        'positions': {..._map(state['positions']), playerId: 0},
    };
  }

  @override
  Map<String, Object?> playerLeft(Map<String, Object?> state, String playerId) {
    final players = _players(state);
    final remaining = [
      for (final p in players)
        if (p != playerId) p,
    ];
    final next = <String, Object?>{
      ...state,
      'players': remaining,
      'positions': _map(state['positions'])..remove(playerId),
    };
    if (remaining.length < minPlayers) return {...next, 'phase': 'lobby'};
    if (state['phase'] == 'playing' && state['turn'] == playerId) {
      return {
        ...next,
        'turn': _after(state, playerId),
        'streak': 0,
        'move': (state['move'] as int? ?? 0) + 1,
      };
    }
    return next;
  }

  // -------------------------------------------------------------------------

  /// Where a snake or ladder starting on [square] leads, or [square].
  static int jumpFrom(int square) =>
      ladders[square]?.to ?? snakes[square]?.to ?? square;

  Map<String, Object?> _newGame(Map<String, Object?> state) {
    final players = _players(state);
    final game = state['game'] as int? ?? 0;
    // A different player opens each game.
    return {
      ...state,
      'phase': 'playing',
      'positions': <String, Object?>{for (final p in players) p: 0},
      'stats': <String, Object?>{},
      'turn': players[game % players.length],
      'streak': 0,
      'move': (state['move'] as int? ?? 0) + 1,
      'lastRoll': null,
      'winner': null,
    };
  }

  /// The player after [id] in seat order.
  static String _after(Map<String, Object?> state, String id) {
    final players = _players(state);
    final i = players.indexOf(id);
    return players[(i + 1) % players.length];
  }

  static List<String> _players(Map<String, Object?> state) =>
      (state['players'] as List).cast<String>();

  static Map<String, Object?> _map(Object? value) =>
      value is Map ? Map<String, Object?>.from(value) : <String, Object?>{};
}
