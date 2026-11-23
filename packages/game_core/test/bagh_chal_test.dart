import 'dart:math';

import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

void main() {
  const game = BaghChalGame();
  final rng = Random(1);
  const T = BaghChalGame.tiger, G = BaghChalGame.goat, E = BaghChalGame.empty;

  Map<String, Object?> act(
    Map<String, Object?> s,
    String p,
    Map<String, Object?> a,
  ) =>
      game.apply(s, p, a, rng);

  Map<String, Object?> started() {
    final s = game.playerJoined(game.initialState(['p1'], rng), 'p2');
    return act(s, 'p1', {'type': 'start'});
  }

  /// A game in progress on [board] (point → piece), all goats placed
  /// unless [placed] says otherwise. p1 has the goats, p2 the tigers.
  Map<String, Object?> position(
    Map<int, String> pieces, {
    String turn = G,
    int placed = 20,
    int captured = 0,
  }) {
    final board = List.filled(25, E);
    pieces.forEach((i, p) => board[i] = p);
    return {
      ...started(),
      'board': board,
      'turn': turn,
      'placed': placed,
      'captured': captured,
      'seen': <String, Object?>{},
    };
  }

  group('board', () {
    test('every point joins its orthogonal neighbours', () {
      expect(BaghChalGame.neighbours(7)..sort(), [2, 6, 8, 12]);
      expect(BaghChalGame.neighbours(1)..sort(), [0, 2, 6]);
    });

    test('points with an even row plus column also join diagonals', () {
      expect(BaghChalGame.neighbours(0)..sort(), [1, 5, 6]);
      expect(
          BaghChalGame.neighbours(12)..sort(), [6, 7, 8, 11, 13, 16, 17, 18]);
      expect(BaghChalGame.neighbours(24)..sort(), [18, 19, 23]);
    });
  });

  group('setup', () {
    test('needs two players to start', () {
      final s = game.initialState(['p1'], rng);
      expect(
          () => act(s, 'p1', {'type': 'start'}), throwsA(isA<IllegalAction>()));
    });

    test('tigers start on the corners, goats move first', () {
      final s = started();
      final board = BaghChalGame.boardOf(s);
      expect([
        for (var i = 0; i < 25; i++)
          if (board[i] == T) i
      ], BaghChalGame.corners);
      expect(board.where((p) => p == G), isEmpty);
      expect(s['turn'], G);
      expect(s['goats'], 'p1');
      expect(s['tigers'], 'p2');
    });

    test('is registered and hides the repetition counts', () {
      expect(games['bagh_chal'], isA<BaghChalGame>());
      final s = started();
      expect(s.containsKey('seen'), isTrue);
      expect(game.viewFor(s, 'p1').containsKey('seen'), isFalse);
    });
  });

  group('placing', () {
    test('goats place one per turn, then the tigers move', () {
      var s = started();
      s = act(s, 'p1', {'type': 'place', 'to': 12});
      expect(BaghChalGame.boardOf(s)[12], G);
      expect(s['placed'], 1);
      expect(s['turn'], T);
      expect(() => act(s, 'p1', {'type': 'place', 'to': 13}),
          throwsA(isA<IllegalAction>()));
      s = act(s, 'p2', {'type': 'move', 'from': 0, 'to': 1});
      expect(s['turn'], G);
    });

    test('cannot place on a taken point', () {
      final s = started();
      expect(() => act(s, 'p1', {'type': 'place', 'to': 0}),
          throwsA(isA<IllegalAction>()));
    });

    test('goats cannot move until all twenty are placed', () {
      final s = position({0: T, 12: G}, placed: 5);
      expect(() => act(s, 'p1', {'type': 'move', 'from': 12, 'to': 13}),
          throwsA(isA<IllegalAction>()));
    });

    test('goats cannot place once all twenty are down', () {
      final s = position({0: T, 12: G});
      expect(() => act(s, 'p1', {'type': 'place', 'to': 13}),
          throwsA(isA<IllegalAction>()));
    });
  });

  group('moving', () {
    test('a step must follow a line to an empty neighbour', () {
      final s = position({1: T, 24: G}, turn: T);
      // Point 1 has no diagonals.
      expect(() => act(s, 'p2', {'type': 'move', 'from': 1, 'to': 7}),
          throwsA(isA<IllegalAction>()));
      expect(() => act(s, 'p2', {'type': 'move', 'from': 1, 'to': 3}),
          throwsA(isA<IllegalAction>()));
      final after = act(s, 'p2', {'type': 'move', 'from': 1, 'to': 6});
      expect(BaghChalGame.boardOf(after)[6], T);
    });

    test('only your own pieces, only on your turn', () {
      final s = position({0: T, 12: G}, turn: T);
      expect(() => act(s, 'p2', {'type': 'move', 'from': 12, 'to': 13}),
          throwsA(isA<IllegalAction>()));
      expect(() => act(s, 'p1', {'type': 'move', 'from': 12, 'to': 13}),
          throwsA(isA<IllegalAction>()));
    });

    test('a tiger captures by jumping in a straight line', () {
      var s = position({0: T, 1: G, 24: G}, turn: T);
      s = act(s, 'p2', {'type': 'move', 'from': 0, 'to': 2});
      final board = BaghChalGame.boardOf(s);
      expect(board[1], E);
      expect(board[2], T);
      expect(s['captured'], 1);
      expect(s['lastMove'], {'by': T, 'from': 0, 'to': 2, 'over': 1});
    });

    test('diagonal captures only along diagonal lines', () {
      var s = position({0: T, 6: G, 24: G}, turn: T);
      s = act(s, 'p2', {'type': 'move', 'from': 0, 'to': 12});
      expect(s['captured'], 1);

      // From 1 there is no diagonal line through 7 to 13.
      final s2 = position({1: T, 7: G, 24: G}, turn: T);
      expect(() => act(s2, 'p2', {'type': 'move', 'from': 1, 'to': 13}),
          throwsA(isA<IllegalAction>()));
    });

    test('cannot jump onto a taken point or over a tiger', () {
      final s = position({0: T, 1: G, 2: G, 5: T, 24: G}, turn: T);
      expect(() => act(s, 'p2', {'type': 'move', 'from': 0, 'to': 2}),
          throwsA(isA<IllegalAction>()));
      expect(() => act(s, 'p2', {'type': 'move', 'from': 0, 'to': 10}),
          throwsA(isA<IllegalAction>()));
    });
  });

  group('winning', () {
    test('tigers win with five captures', () {
      var s = position({0: T, 1: G, 24: G}, turn: T, captured: 4);
      s = act(s, 'p2', {'type': 'move', 'from': 0, 'to': 2});
      expect(s['phase'], 'done');
      expect(s['winner'], T);
      expect(s['reason'], 'captured');
      expect(s['wins'], {'p2': 1});
    });

    test('goats win by trapping every tiger', () {
      // The tiger on 0 is boxed in once a goat steps onto 12.
      var s = position({0: T, 1: G, 2: G, 5: G, 10: G, 6: G, 13: G});
      s = act(s, 'p1', {'type': 'move', 'from': 13, 'to': 12});
      expect(s['phase'], 'done');
      expect(s['winner'], G);
      expect(s['reason'], 'trapped');
      expect(s['wins'], {'p1': 1});
    });

    test('a position coming up a third time is a draw', () {
      var s = position({0: T, 24: G}, turn: G);
      for (var i = 0; i < 3; i++) {
        s = act(s, 'p1', {'type': 'move', 'from': 24, 'to': 23});
        s = act(s, 'p2', {'type': 'move', 'from': 0, 'to': 1});
        s = act(s, 'p1', {'type': 'move', 'from': 23, 'to': 24});
        if (s['phase'] == 'done') break;
        s = act(s, 'p2', {'type': 'move', 'from': 1, 'to': 0});
      }
      expect(s['phase'], 'done');
      expect(s['winner'], 'draw');
      expect(s['reason'], 'repetition');
    });

    test('resigning hands the win to the other side', () {
      var s = started();
      s = act(s, 'p1', {'type': 'resign'});
      expect(s['winner'], T);
      expect(s['wins'], {'p2': 1});
    });

    test('a rematch swaps the animals and keeps the tally', () {
      var s = act(started(), 'p1', {'type': 'resign'});
      s = act(s, 'p2', {'type': 'start'});
      expect(s['phase'], 'playing');
      expect(s['goats'], 'p2');
      expect(s['tigers'], 'p1');
      expect(s['wins'], {'p2': 1});
      expect(s['captured'], 0);
    });
  });

  test('a partner leaving sends the room back to the lobby', () {
    final s = game.playerLeft(started(), 'p2');
    expect(s['phase'], 'lobby');
    expect(s['players'], ['p1']);
  });
}
