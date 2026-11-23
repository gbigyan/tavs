import 'dart:math';

import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

void main() {
  const game = HangmanGame(categories: [
    (name: 'Animals', words: ['Zebra', 'Sea lion']),
    (name: 'Food', words: ['Pizza', 'Ice cream']),
  ]);
  final rng = Random(1);

  Map<String, Object?> act(
    Map<String, Object?> s,
    String p,
    Map<String, Object?> a,
  ) =>
      game.apply(s, p, a, rng);

  Map<String, Object?> lobby([List<String> players = const ['p1', 'p2']]) {
    var s = game.initialState([players.first], rng);
    for (final p in players.skip(1)) {
      s = game.playerJoined(s, p);
    }
    return s;
  }

  /// A round in progress where p1 set [word] and the others guess.
  Map<String, Object?> guessing(
    String word, {
    List<String> players = const ['p1', 'p2', 'p3'],
    int turnsEach = 1,
  }) {
    var s =
        act(lobby(players), 'p1', {'type': 'start', 'turnsEach': turnsEach});
    expect(s['setter'], 'p1');
    return act(s, 'p1', {'type': 'set', 'word': word});
  }

  Map<String, Object?> letters(
      Map<String, Object?> s, String p, String letters) {
    for (final l in letters.split('')) {
      s = act(s, p, {'type': 'letter', 'letter': l});
    }
    return s;
  }

  /// The host's short pause once everyone is done, then the reveal.
  Map<String, Object?> finish(Map<String, Object?> s) {
    expect(s['finished'], true);
    expect(game.timer(s)!.key, startsWith('finish:'));
    return act(s, hostPlayerId, game.timer(s)!.action);
  }

  Map<String, Object?> mine(Map<String, Object?> s, String p) =>
      Map<String, Object?>.from((s['progress'] as Map)[p] as Map);

  group('words', () {
    test('a setter\'s word is tidied and checked', () {
      expect(HangmanGame.cleanWord('  ice   cream '), 'ICE CREAM');
      expect(HangmanGame.cleanWord("rock'n-roll"), "ROCK'N-ROLL");
      for (final bad in ['', 'ab', 'r2d2', 'hello!', '-cat', 'a' * 31]) {
        expect(() => HangmanGame.cleanWord(bad), throwsA(isA<IllegalAction>()),
            reason: bad);
      }
    });

    test('masking hides letters but keeps spaces and punctuation', () {
      expect(HangmanGame.mask("SEA LION'S", {'S', 'O'}), "S__ __O_'S");
    });

    test('nearly every built-in word can be played', () {
      const real = HangmanGame();
      var ok = 0, all = 0;
      for (final c in real.categories) {
        for (final w in c.words) {
          all++;
          try {
            HangmanGame.cleanWord(w);
            ok++;
          } on IllegalAction {
            // Too short (such as "DJ"): never suggested.
          }
        }
      }
      expect(ok, greaterThan(all * 0.95));
    });
  });

  group('choosing', () {
    test('is registered, needs two players, and the first player sets', () {
      expect(games['hangman'], isA<HangmanGame>());
      expect(() => act(lobby(['p1']), 'p1', {'type': 'start'}),
          throwsA(isA<IllegalAction>()));
      final s = act(lobby(), 'p2', {'type': 'start'});
      expect(s['phase'], 'choose');
      expect(s['setter'], 'p1');
      expect((s['suggestion'] as Map)['category'], isNotNull);
    });

    test('only the setter sees the suggestion and can pick', () {
      final s = act(lobby(), 'p1', {'type': 'start'});
      expect(game.viewFor(s, 'p1')['suggestion'], isNotNull);
      expect(game.viewFor(s, 'p2').containsKey('suggestion'), isFalse);
      expect(
          () => act(s, 'p2', {'type': 'set'}), throwsA(isA<IllegalAction>()));
    });

    test('the setter can use the suggestion, or time runs out on it', () {
      final s = act(lobby(), 'p1', {'type': 'start'});
      final suggested = (s['suggestion'] as Map)['word'];
      final used = act(s, 'p1', {'type': 'set'});
      expect(used['phase'], 'guess');
      expect(used['word'], suggested);
      expect(used['custom'], false);
      final timedOut = act(s, hostPlayerId,
          {'type': 'timeout', 'phase': 'choose', 'round': s['round']});
      expect(timedOut['word'], suggested);
    });

    test('shuffling offers a word not used yet', () {
      var s = act(lobby(), 'p1', {'type': 'start'});
      final words = {(s['suggestion'] as Map)['word']};
      for (var i = 0; i < 3; i++) {
        s = act(s, 'p1', {'type': 'shuffle'});
        words.add((s['suggestion'] as Map)['word']);
      }
      expect(words, hasLength(4));
    });

    test('a typed word comes with an optional hint', () {
      var s = act(lobby(), 'p1', {'type': 'start'});
      s = act(
          s, 'p1', {'type': 'set', 'word': 'kathmandu', 'category': 'City'});
      expect(s['word'], 'KATHMANDU');
      expect(s['category'], 'City');
      expect(s['custom'], true);
    });
  });

  group('guessing', () {
    test('guessers see the blanks, never the word or others\' letters', () {
      var s = guessing('Zebra');
      s = letters(s, 'p2', 'EX');
      final view = game.viewFor(s, 'p2');
      expect(view.containsKey('word'), isFalse);
      expect(view['masked'], '_E___');
      final p3 = game.viewFor(s, 'p3');
      expect(p3['masked'], '_____');
      expect(((p3['progress'] as Map)['p2'] as Map).containsKey('letters'),
          isFalse);
      expect(((p3['progress'] as Map)['p2'] as Map)['misses'], 1);
      // The setter watches everything.
      expect(game.viewFor(s, 'p1')['word'], 'ZEBRA');
    });

    test('the setter cannot guess and a letter only counts once', () {
      var s = guessing('Zebra');
      expect(() => act(s, 'p1', {'type': 'letter', 'letter': 'A'}),
          throwsA(isA<IllegalAction>()));
      s = letters(s, 'p2', 'QQ');
      expect(mine(s, 'p2')['misses'], 1);
      expect(() => act(s, 'p2', {'type': 'letter', 'letter': '7'}),
          throwsA(isA<IllegalAction>()));
    });

    test('finding every letter solves it', () {
      var s = guessing('Sea lion');
      s = letters(s, 'p2', 'xsaelion');
      expect(mine(s, 'p2')['solved'], true);
      expect(mine(s, 'p2')['misses'], 1);
      expect(s['solvers'], ['p2']);
      expect(game.viewFor(s, 'p2')['masked'], 'SEA LION');
    });

    test('a wrong answer costs two misses; the right one solves', () {
      var s = guessing('Sea lion');
      s = act(s, 'p2', {'type': 'solve', 'text': 'seal'});
      expect(mine(s, 'p2')['misses'], 2);
      s = act(s, 'p2', {'type': 'solve', 'text': 'sea-lion'});
      expect(mine(s, 'p2')['solved'], true);
    });

    test('the sixth miss pops the balloon', () {
      var s = guessing('Zebra');
      s = letters(s, 'p2', 'QWTYU');
      expect(mine(s, 'p2')['out'], false);
      s = letters(s, 'p2', 'I');
      expect(mine(s, 'p2')['out'], true);
      expect(game.viewFor(s, 'p2')['masked'], 'ZEBRA');
      final after = act(s, 'p2', {'type': 'letter', 'letter': 'Z'});
      expect(identical(after, s), isTrue);
    });
  });

  group('scoring', () {
    test(
        'solvers score for misses left, the first gets a bonus, the '
        'setter scores the misses', () {
      var s = guessing('Zebra');
      s = letters(s, 'p3', 'QZEBRA'); // first, 1 miss
      s = letters(s, 'p2', 'QWZEBRA'); // second, 2 misses
      expect(s['phase'], 'guess');
      s = finish(s);
      expect(s['phase'], 'reveal');
      expect(s['result'], 'done');
      expect(s['gains'], {
        'p3': HangmanGame.solveBase + 5 + HangmanGame.firstBonus,
        'p2': HangmanGame.solveBase + 4,
        'p1': 3,
      });
      expect(s['scores'], {'p1': 3, 'p2': 8, 'p3': 11});
    });

    test('nobody solving it pays the setter nothing', () {
      var s = guessing('Zebra', players: ['p1', 'p2']);
      s = letters(s, 'p2', 'QWTYUI');
      s = finish(s);
      expect(s['phase'], 'reveal');
      expect(s['gains'], isEmpty);
    });

    test('time running out ends the round with what was solved', () {
      var s = guessing('Zebra');
      s = letters(s, 'p2', 'QZEBRA');
      s = act(s, hostPlayerId,
          {'type': 'timeout', 'phase': 'guess', 'round': s['round']});
      expect(s['phase'], 'reveal');
      expect(s['result'], 'time');
      expect(s['gains'], {'p2': 11, 'p1': 1});
    });
  });

  group('rounds', () {
    test('the setter goes round, then the game ends', () {
      var s = guessing('Zebra', players: ['p1', 'p2']);
      s = finish(letters(s, 'p2', 'ZEBRA'));
      s = act(s, 'p1', {'type': 'next', 'round': s['round']});
      expect(s['phase'], 'choose');
      expect(s['setter'], 'p2');
      expect(HangmanGame.roundProgress(s), (2, 2));
      s = act(s, 'p2', {'type': 'set', 'word': 'Pizza'});
      s = finish(letters(s, 'p1', 'PIZA'));
      s = act(s, 'p2', {'type': 'next', 'round': s['round']});
      expect(s['phase'], 'done');
      final again = act(s, 'p2', {'type': 'start'});
      expect(again['phase'], 'choose');
      expect(again['scores'], {'p1': 0, 'p2': 0});
    });

    test('a newcomer watches this round and sets later', () {
      var s = guessing('Zebra', players: ['p1', 'p2']);
      s = game.playerJoined(s, 'p3');
      expect((s['progress'] as Map).containsKey('p3'), isFalse);
      expect(() => act(s, 'p3', {'type': 'letter', 'letter': 'Z'}),
          throwsA(isA<IllegalAction>()));
      s = finish(letters(s, 'p2', 'ZEBRA'));
      s = act(s, 'p1', {'type': 'next', 'round': s['round']});
      expect(s['setter'], 'p2');
      expect((s['scores'] as Map)['p3'], 0);
    });

    test('the setter leaving ends the round without points', () {
      var s = guessing('Zebra');
      s = letters(s, 'p2', 'ZEB');
      s = game.playerLeft(s, 'p1');
      expect(s['phase'], 'reveal');
      expect(s['result'], 'void');
      expect(s['gains'], isEmpty);
    });

    test('the last guesser leaving ends the round', () {
      var s = guessing('Zebra');
      s = letters(s, 'p2', 'ZEBRA');
      s = finish(game.playerLeft(s, 'p3'));
      expect(s['phase'], 'reveal');
      expect((s['gains'] as Map)['p2'], greaterThan(0));
    });

    test('dropping below two players goes back to the lobby', () {
      final s = game.playerLeft(guessing('Zebra', players: ['p1', 'p2']), 'p2');
      expect(s['phase'], 'lobby');
    });
  });
}
