import 'dart:math';

import '../game.dart';

/// Bagh-Chal ("move the tigers"), the traditional board game of Nepal.
///
/// Two players on a 5×5 grid of points joined by lines: four tigers start
/// on the corners, twenty goats wait off the board. Goats move first.
///
/// - Goats: while any are left to place, each goat turn places one on an
///   empty point. After all twenty are down, a goat moves one step along a
///   line to an empty neighbour.
/// - Tigers: one step along a line to an empty neighbour, or a capture:
///   jump over a neighbouring goat, in a straight line, onto the empty
///   point right behind it. One capture per turn.
/// - Tigers win by capturing [goatsToWin] goats, or when the goats cannot
///   move. Goats win by trapping every tiger so none can move.
/// - The same position (with the same side to move) coming up a third
///   time is a draw, as is a game that drags past [maxMoves] moves.
///
/// Points are numbered 0–24, row by row from the top left. Every point
/// joins its neighbours up, down, left and right; points whose row plus
/// column is even also join their diagonal neighbours.
///
/// Phases: `lobby` → `playing` → `done` (→ `playing` on a rematch).
/// Players swap animals every game.
///
/// Actions:
/// - `{type: start}` from `lobby` or `done`. Anyone.
/// - `{type: place, to}` goats, while placing.
/// - `{type: move, from, to}` tigers any time, goats once all are placed.
/// - `{type: resign}` either player: the other one wins.
class BaghChalGame extends GameRules {
  const BaghChalGame({this.goatsToWin = 5, this.maxMoves = 300});

  /// Captures the tigers need. Five is the usual rule.
  final int goatsToWin;

  /// A safety net so a game can never run forever.
  final int maxMoves;

  static const size = 5;
  static const points = size * size;
  static const totalGoats = 20;
  static const tiger = 'T';
  static const goat = 'G';
  static const empty = '';
  static const corners = [0, 4, 20, 24];

  @override
  String get id => 'bagh_chal';

  @override
  String get displayName => 'Bagh-Chal';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 2;

  @override
  Map<String, Object?> initialState(List<String> playerIds, Random random) => {
        'phase': 'lobby',
        'players': List<String>.of(playerIds),
        'goatsToWin': goatsToWin,
        'game': 0,
        'wins': <String, Object?>{},
      };

  @override
  Map<String, Object?> apply(
    Map<String, Object?> state,
    String playerId,
    Map<String, Object?> action,
    Random random,
  ) {
    final phase = state['phase'];
    final type = action['type'];

    if (type == 'start') {
      if (phase == 'playing') return state;
      if (_players(state).length < 2) {
        throw const IllegalAction('Waiting for your partner to join');
      }
      return _newGame(state);
    }

    if (phase != 'playing') return state;
    final players = _players(state);
    if (!players.contains(playerId)) return state;
    final side = playerId == state['tigers'] ? tiger : goat;

    if (type == 'resign') {
      return _finish(state,
          winner: side == tiger ? goat : tiger, reason: 'resigned');
    }

    final turn = state['turn'];
    if (turn != side) throw const IllegalAction('Not your turn');

    final board = _board(state);
    final placed = state['placed'] as int;

    switch (type) {
      case 'place':
        if (side != goat) throw const IllegalAction('Tigers move, not place');
        if (placed >= totalGoats) {
          throw const IllegalAction('All goats are on the board. Move one.');
        }
        final to = _point(action['to']);
        if (board[to] != empty) {
          throw const IllegalAction('That point is taken');
        }
        board[to] = goat;
        return _afterMove(state, board, {
          'placed': placed + 1,
          'lastMove': {'by': goat, 'to': to},
        });

      case 'move':
        final from = _point(action['from']);
        final to = _point(action['to']);
        if (board[from] != side) {
          throw IllegalAction(side == tiger
              ? 'Pick one of your tigers'
              : 'Pick one of your goats');
        }
        if (side == goat && placed < totalGoats) {
          throw const IllegalAction('Place all your goats first');
        }
        final move =
            movesFrom(board, from).where((m) => m.to == to).firstOrNull;
        if (move == null) throw const IllegalAction('That move is not allowed');
        board[to] = side;
        board[from] = empty;
        var captured = state['captured'] as int;
        if (move.over != null) {
          board[move.over!] = empty;
          captured++;
        }
        return _afterMove(state, board, {
          'captured': captured,
          'lastMove': {
            'by': side,
            'from': from,
            'to': to,
            if (move.over != null) 'over': move.over,
          },
        });

      default:
        throw IllegalAction('Unknown action: $type');
    }
  }

  @override
  Map<String, Object?> playerJoined(
      Map<String, Object?> state, String playerId) {
    final players = _players(state);
    if (players.contains(playerId)) return state;
    return {
      ...state,
      'players': [...players, playerId],
    };
  }

  @override
  Map<String, Object?> playerLeft(Map<String, Object?> state, String playerId) {
    return {
      ...state,
      'players': [
        for (final p in _players(state))
          if (p != playerId) p,
      ],
      'phase': 'lobby',
    };
  }

  /// The repetition counts are only for the host.
  @override
  Map<String, Object?> viewFor(Map<String, Object?> state, String playerId) =>
      {...state}..remove('seen');

  // -------------------------------------------------------------------------
  // The board
  // -------------------------------------------------------------------------

  /// Whether a line joins point [a] to its neighbour in direction
  /// ([dr], [dc]), each -1, 0 or 1.
  static bool hasLine(int a, int dr, int dc) {
    final r = a ~/ size, c = a % size;
    final nr = r + dr, nc = c + dc;
    if (nr < 0 || nr >= size || nc < 0 || nc >= size) return false;
    if (dr != 0 && dc != 0) return (r + c).isEven;
    return dr != 0 || dc != 0;
  }

  static const _directions = [
    (-1, -1), (-1, 0), (-1, 1), //
    (0, -1), (0, 1), //
    (1, -1), (1, 0), (1, 1),
  ];

  /// Points joined to [a] by a line.
  static List<int> neighbours(int a) => [
        for (final (dr, dc) in _directions)
          if (hasLine(a, dr, dc)) a + dr * size + dc,
      ];

  /// Every legal move for the piece on [from]: steps to empty neighbours
  /// and, for a tiger, jumps over a goat onto the empty point behind it.
  static List<BaghChalMove> movesFrom(List<String> board, int from) {
    final piece = board[from];
    if (piece == empty) return const [];
    final moves = <BaghChalMove>[];
    for (final (dr, dc) in _directions) {
      if (!hasLine(from, dr, dc)) continue;
      final next = from + dr * size + dc;
      if (board[next] == empty) {
        moves.add(BaghChalMove(from, next));
      } else if (piece == tiger &&
          board[next] == goat &&
          hasLine(next, dr, dc)) {
        final landing = next + dr * size + dc;
        if (board[landing] == empty) {
          moves.add(BaghChalMove(from, landing, over: next));
        }
      }
    }
    return moves;
  }

  /// Whether [side] has any legal move. Goats with some left to place can
  /// always place one.
  static bool canMove(List<String> board, String side, {required int placed}) {
    if (side == goat && placed < totalGoats) return board.contains(empty);
    for (var i = 0; i < points; i++) {
      if (board[i] == side && movesFrom(board, i).isNotEmpty) return true;
    }
    return false;
  }

  /// A board read from state, for clients.
  static List<String> boardOf(Map<String, Object?> state) {
    final raw = state['board'];
    if (raw is! List || raw.length != points) return List.filled(points, empty);
    return [for (final p in raw) p is String ? p : empty];
  }

  // -------------------------------------------------------------------------

  Map<String, Object?> _newGame(Map<String, Object?> state) {
    final players = _players(state);
    final game = state['game'] as int? ?? 0;
    final board = List<String>.filled(points, empty);
    for (final c in corners) {
      board[c] = tiger;
    }
    // Swap animals every game; the room's creator starts with the goats.
    final goats = players[game % 2];
    final tigers = players[(game + 1) % 2];
    return {
      ...state,
      'phase': 'playing',
      'goats': goats,
      'tigers': tigers,
      'board': board,
      'turn': goat,
      'placed': 0,
      'captured': 0,
      'moves': 0,
      'lastMove': null,
      'winner': null,
      'reason': null,
      'seen': {_key(board, goat): 1},
    };
  }

  /// Hands the turn over and checks for the end of the game.
  Map<String, Object?> _afterMove(
    Map<String, Object?> state,
    List<String> board,
    Map<String, Object?> changes,
  ) {
    final mover = state['turn'] as String;
    final next = mover == tiger ? goat : tiger;
    final placed = changes['placed'] as int? ?? state['placed'] as int;
    final captured = changes['captured'] as int? ?? state['captured'] as int;
    final moves = (state['moves'] as int) + 1;

    // Captures and placements can never be undone, so positions from
    // before them cannot come back: start counting afresh.
    final irreversible =
        changes.containsKey('placed') || captured != state['captured'];
    final seen = irreversible
        ? <String, Object?>{}
        : Map<String, Object?>.from(state['seen'] as Map? ?? const {});
    final key = _key(board, next);
    final times = (seen[key] as int? ?? 0) + 1;
    seen[key] = times;

    final updated = <String, Object?>{
      ...state,
      ...changes,
      'board': board,
      'turn': next,
      'moves': moves,
      'seen': seen,
    };

    if (captured >= (state['goatsToWin'] as int? ?? goatsToWin)) {
      return _finish(updated, winner: tiger, reason: 'captured');
    }
    if (!canMove(board, next, placed: placed)) {
      return _finish(updated, winner: mover, reason: 'trapped');
    }
    if (times >= 3) return _finish(updated, winner: null, reason: 'repetition');
    if (moves >= maxMoves) {
      return _finish(updated, winner: null, reason: 'moves');
    }
    return updated;
  }

  /// [winner] is [tiger], [goat], or null for a draw.
  Map<String, Object?> _finish(
    Map<String, Object?> state, {
    required String? winner,
    required String reason,
  }) {
    final wins = Map<String, Object?>.from(state['wins'] as Map? ?? const {});
    if (winner != null) {
      final player = state[winner == tiger ? 'tigers' : 'goats'] as String;
      wins[player] = (wins[player] as int? ?? 0) + 1;
    }
    return {
      ...state,
      'phase': 'done',
      'winner': winner ?? 'draw',
      'reason': reason,
      'wins': wins,
      'game': (state['game'] as int? ?? 0) + 1,
      'seen': <String, Object?>{},
    };
  }

  static String _key(List<String> board, String toMove) =>
      '$toMove:${board.map((p) => p.isEmpty ? '.' : p).join()}';

  static int _point(Object? raw) {
    if (raw is int && raw >= 0 && raw < points) return raw;
    throw const IllegalAction('Pick a point on the board');
  }

  static List<String> _board(Map<String, Object?> state) =>
      List<String>.of(boardOf(state));

  static List<String> _players(Map<String, Object?> state) =>
      (state['players'] as List).cast<String>();
}

/// One step or jump. [over] is the goat a tiger captures, if any.
class BaghChalMove {
  const BaghChalMove(this.from, this.to, {this.over});

  final int from;
  final int to;
  final int? over;

  @override
  String toString() => over == null ? '$from→$to' : '$from→$to (x$over)';
}
