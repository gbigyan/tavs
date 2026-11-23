import 'dart:math';

import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

void main() {
  const game = SnakesLaddersGame();
  final rng = Random(1);
  const ladders = SnakesLaddersGame.ladders;
  const snakes = SnakesLaddersGame.snakes;

  Map<String, Object?> started([List<String> players = const ['p1', 'p2']]) {
    var s = game.initialState([players.first], rng);
    for (final p in players.skip(1)) {
      s = game.playerJoined(s, p);
    }
    return game.apply(s, 'p1', {'type': 'start'}, rng);
  }

  /// [state] with [player] on [square] and on turn.
  Map<String, Object?> at(
          Map<String, Object?> state, String player, int square) =>
      {
        ...state,
        'positions': {...(state['positions'] as Map), player: square},
        'turn': player,
      };

  int pos(Map<String, Object?> s, String p) =>
      (s['positions'] as Map)[p] as int;

  group('the board', () {
    test('snakes and ladders never share a square or end on one', () {
      final starts = {...ladders.keys, ...snakes.keys};
      expect(starts, hasLength(ladders.length + snakes.length));
      for (final l in ladders.entries) {
        expect(l.value.to, greaterThan(l.key));
        expect(starts.contains(l.value.to), isFalse, reason: '${l.key}');
      }
      for (final s in snakes.entries) {
        expect(s.value.to, lessThan(s.key));
        expect(starts.contains(s.value.to), isFalse, reason: '${s.key}');
      }
      expect(starts.every((q) => q > 1 && q < 100), isTrue);
    });
  });

  group('setup', () {
    test('is registered and needs two players', () {
      expect(games['snakes_ladders'], isA<SnakesLaddersGame>());
      final lone = game.initialState(['p1'], rng);
      expect(() => game.apply(lone, 'p1', {'type': 'start'}, rng),
          throwsA(isA<IllegalAction>()));
    });

    test('everyone starts off the board and the first player rolls', () {
      final s = started(['p1', 'p2', 'p3']);
      expect(s['phase'], 'playing');
      expect(s['positions'], {'p1': 0, 'p2': 0, 'p3': 0});
      expect(s['turn'], 'p1');
    });

    test('only the player on turn may roll', () {
      final s = started();
      expect(() => game.apply(s, 'p2', {'type': 'roll'}, rng),
          throwsA(isA<IllegalAction>()));
      final after = game.apply(s, 'p1', {'type': 'roll'}, rng);
      expect((after['lastRoll'] as Map)['by'], 'p1');
    });
  });

  group('the start', () {
    test('only a 1 gets you onto the board', () {
      var s = game.roll(started(), 4);
      expect(pos(s, 'p1'), 0);
      expect(s['lastRoll'],
          {'by': 'p1', 'die': 4, 'from': 0, 'to': 0, 'stuck': true});
      expect(s['turn'], 'p2');
      s = game.roll(s, 1);
      expect(pos(s, 'p2'), 1);
      // A 1 is a bonus roll, so p2 goes again.
      expect(s['turn'], 'p2');
    });

    test('a six at the start still rolls again', () {
      final s = game.roll(started(), 6);
      expect(pos(s, 'p1'), 0);
      expect(s['turn'], 'p1');
      expect(s['streak'], 1);
    });
  });

  group('moving', () {
    test('a roll moves you on and passes the die', () {
      final s = game.roll(at(started(), 'p1', 1), 3);
      expect(pos(s, 'p1'), 4);
      expect(s['turn'], 'p2');
      expect(s['lastRoll'], {'by': 'p1', 'die': 3, 'from': 1, 'to': 4});
    });

    test('a ladder lifts you and a snake drags you down', () {
      var s = game.roll(at(started(), 'p1', 1), 1);
      expect(pos(s, 'p1'), 23);
      expect((s['lastRoll'] as Map)['via'],
          {'kind': 'ladder', 'at': 2, 'name': 'Generosity'});
      s = game.roll(at(s, 'p2', 12), 4);
      expect(pos(s, 'p2'), 6);
      expect(((s['lastRoll'] as Map)['via'] as Map)['name'], 'Greed');
      expect((s['stats'] as Map)['p1'], {'rolls': 1, 'ladders': 1});
      expect((s['stats'] as Map)['p2'], {'rolls': 1, 'snakes': 1});
    });

    test('a 1 or a 6 rolls again; the third in a row loses the turn', () {
      var s = game.roll(at(started(), 'p1', 1), 6);
      expect(s['turn'], 'p1');
      s = game.roll(s, 1);
      expect(s['turn'], 'p1');
      expect(pos(s, 'p1'), 8);
      s = game.roll(s, 6);
      expect(pos(s, 'p1'), 8);
      expect((s['lastRoll'] as Map)['forfeit'], true);
      expect(s['turn'], 'p2');
      expect(s['streak'], 0);
    });

    test('any other number starts the count again', () {
      var s = game.roll(at(started(), 'p1', 1), 6);
      s = game.roll(s, 1);
      s = game.roll(s, 2); // 10: no jump there
      expect(pos(s, 'p1'), 10);
      expect(s['turn'], 'p2');
      s = game.roll(at(s, 'p1', 10), 1);
      expect(s['streak'], 1);
      expect(s['turn'], 'p1');
    });
  });

  group('bumping', () {
    test('landing on a player sends them back to the start', () {
      var s = at(at(started(['p1', 'p2', 'p3']), 'p2', 11), 'p1', 8);
      s = game.roll(s, 3);
      expect(pos(s, 'p1'), 11);
      expect(pos(s, 'p2'), 0);
      expect((s['lastRoll'] as Map)['bumped'], ['p2']);
      expect(((s['stats'] as Map)['p1'] as Map)['bumps'], 1);
      expect(((s['stats'] as Map)['p2'] as Map)['bumped'], 1);
    });

    test('it counts where a ladder or snake leaves you', () {
      var s = at(at(started(), 'p2', 23), 'p1', 1);
      s = game.roll(s, 1); // 2, up the ladder to 23
      expect(pos(s, 'p1'), 23);
      expect(pos(s, 'p2'), 0);
      // Only passing over someone, or landing at a ladder's foot, is fine.
      s = at(at(s, 'p2', 2), 'p1', 1);
      s = game.roll(s, 1);
      expect(pos(s, 'p2'), 2);
      expect((s['lastRoll'] as Map).containsKey('bumped'), isFalse);
    });

    test('a bumped player needs a 1 again', () {
      var s = at(at(started(), 'p2', 11), 'p1', 8);
      s = game.roll(s, 3);
      s = game.roll(s, 5);
      expect(pos(s, 'p2'), 0);
      expect((s['lastRoll'] as Map)['stuck'], true);
    });
  });

  group('the finish', () {
    test('landing exactly on 100 wins', () {
      var s = game.roll(at(started(), 'p1', 97), 3);
      expect(s['phase'], 'done');
      expect(s['winner'], 'p1');
      expect(s['wins'], {'p1': 1});
    });

    test('overshooting bounces back', () {
      var s = game.roll(at(started(), 'p1', 97), 5); // 102 → 98, a snake
      final last = s['lastRoll'] as Map;
      expect(last['bounced'], true);
      expect((last['via'] as Map)['at'], 98);
      expect(pos(s, 'p1'), 78);
      s = game.roll(at(s, 'p1', 99), 4); // 103 → 97
      expect(pos(s, 'p1'), 97);
      expect(s['phase'], 'playing');
    });

    test('the ladder of wisdom reaches 100', () {
      final s = game.roll(at(started(), 'p1', 77), 3);
      expect(s['winner'], 'p1');
    });

    test('a rematch resets the board and another player opens', () {
      var s = game.roll(at(started(), 'p1', 97), 3);
      s = game.apply(s, 'p2', {'type': 'start'}, rng);
      expect(s['phase'], 'playing');
      expect(s['positions'], {'p1': 0, 'p2': 0});
      expect(s['turn'], 'p2');
      expect(s['wins'], {'p1': 1});
    });
  });

  group('the clock and the room', () {
    test('the host rolls for a player who runs out of time', () {
      final s = started();
      final t = game.timer(s)!;
      final after = game.apply(s, hostPlayerId, t.action, rng);
      expect((after['lastRoll'] as Map)['by'], 'p1');
      expect((after['lastRoll'] as Map)['auto'], true);
      expect(game.timer(after)!.key, isNot(t.key));
      // A stale timer does nothing.
      expect(identical(game.apply(after, hostPlayerId, t.action, rng), after),
          isTrue);
    });

    test('a latecomer starts off the board', () {
      final s = game.playerJoined(started(), 'p3');
      expect(pos(s, 'p3'), 0);
    });

    test('the player on turn leaving passes the die on', () {
      final s = game.playerLeft(started(['p1', 'p2', 'p3']), 'p1');
      expect(s['turn'], 'p2');
      expect((s['positions'] as Map).containsKey('p1'), isFalse);
    });

    test('dropping below two players goes back to the lobby', () {
      final s = game.playerLeft(started(), 'p2');
      expect(s['phase'], 'lobby');
    });
  });
}
