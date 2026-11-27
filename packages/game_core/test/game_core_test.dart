import 'dart:math';

import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

void main() {
  group('CounterGame', () {
    const game = CounterGame();

    test('increments and records who tapped', () {
      var state = game.initialState(['p1'], Random(1));
      state = game.apply(state, 'p1', {'type': 'increment'}, Random(1));
      state = game.apply(state, 'p2', {'type': 'increment'}, Random(1));
      expect(state['count'], 2);
      expect(state['lastBy'], 'p2');
    });

    test('rejects unknown actions', () {
      expect(
        () => game.apply(
            game.initialState(['p1'], Random(1)),
            'p1',
            {
              'type': 'nope',
            },
            Random(1)),
        throwsA(isA<IllegalAction>()),
      );
    });

    test('is registered', () {
      expect(games['counter'], isA<CounterGame>());
    });
  });

  group('InSyncGame', () {
    const game = InSyncGame(
      rounds: 2,
      questions: [
        InSyncQuestion('Tea or coffee?', ['Tea', 'Coffee']),
        InSyncQuestion(
            'Who cooks better?',
            [
              'Me',
              'You',
              'Tie',
            ],
            personal: true),
      ],
    );

    Map<String, Object?> lobby() =>
        game.playerJoined(game.initialState(['p1'], Random(1)), 'p2');

    Map<String, Object?> act(
      Map<String, Object?> s,
      String p,
      Map<String, Object?> a,
    ) =>
        game.apply(s, p, a, Random(1));

    int questionId(Map<String, Object?> s) =>
        (s['deck'] as List)[s['round'] as int] as int;

    test('needs two players to start', () {
      final solo = game.initialState(['p1'], Random(1));
      expect(
        () => act(solo, 'p1', {'type': 'start'}),
        throwsA(isA<IllegalAction>()),
      );
      expect(act(lobby(), 'p1', {'type': 'start'})['phase'], 'question');
    });

    test('a second start does not restart the game', () {
      var s = act(lobby(), 'p1', {'type': 'start'});
      s = act(s, 'p1', {'type': 'answer', 'choice': 0});
      expect(act(s, 'p2', {'type': 'start'}), same(s));
    });

    test('hides the partner\'s answer until both have answered', () {
      var s = act(lobby(), 'p1', {'type': 'start'});
      s = act(s, 'p1', {'type': 'answer', 'choice': 1});
      final p2View = game.viewFor(s, 'p2');
      expect(p2View['answers'], isEmpty);
      expect(p2View['answered'], ['p1']);
      expect(p2View.containsKey('deck'), isFalse);
      expect(game.viewFor(s, 'p1')['answers'], {'p1': 1});
    });

    test('reveals and scores a match', () {
      var s = act(lobby(), 'p1', {'type': 'start'});
      final q = game.questions[questionId(s)];
      // Both pick the same thing in the eyes of the game.
      final a1 = q.personal ? 0 : 1; // "Me" from p1 means p1
      final a2 = q.personal ? 1 : 1; // "You" from p2 also means p1
      s = act(s, 'p1', {'type': 'answer', 'choice': a1});
      s = act(s, 'p2', {'type': 'answer', 'choice': a2});
      expect(s['phase'], 'reveal');
      expect(s['score'], 1);
      expect(s['streak'], 1);
      expect(game.viewFor(s, 'p2')['answers'], {'p1': a1, 'p2': a2});
    });

    test('personal questions: both saying "Me" is not a match', () {
      final personal = InSyncGame(rounds: 1, questions: [game.questions[1]]);
      var s = personal.playerJoined(
        personal.initialState(['p1'], Random(1)),
        'p2',
      );
      s = personal.apply(s, 'p1', {'type': 'start'}, Random(1));
      s = personal.apply(s, 'p1', {'type': 'answer', 'choice': 0}, Random(1));
      s = personal.apply(s, 'p2', {'type': 'answer', 'choice': 0}, Random(1));
      expect(s['score'], 0);
      expect((s['history'] as List).single, containsPair('match', false));
    });

    test('next only advances once per round, then finishes', () {
      var s = act(lobby(), 'p1', {'type': 'start'});
      s = act(s, 'p1', {'type': 'answer', 'choice': 2 % 2});
      s = act(s, 'p2', {'type': 'answer', 'choice': 2 % 2});
      s = act(s, 'p1', {'type': 'next', 'round': 0});
      s = act(s, 'p2', {'type': 'next', 'round': 0}); // late duplicate
      expect(s['round'], 1);
      expect(s['phase'], 'question');
      s = act(s, 'p1', {'type': 'answer', 'choice': 0});
      s = act(s, 'p2', {'type': 'answer', 'choice': 0});
      s = act(s, 'p1', {'type': 'next', 'round': 1});
      expect(s['phase'], 'done');
      expect(act(s, 'p2', {'type': 'start'})['phase'], 'question');
    });

    test('rejects an out-of-range answer', () {
      final s = act(lobby(), 'p1', {'type': 'start'});
      expect(
        () => act(s, 'p1', {'type': 'answer', 'choice': 9}),
        throwsA(isA<IllegalAction>()),
      );
    });

    test('a partner leaving returns to the lobby', () {
      var s = act(lobby(), 'p1', {'type': 'start'});
      s = game.playerLeft(s, 'p2');
      expect(s['phase'], 'lobby');
      expect(s['players'], ['p1']);
    });

    test('replays skip played questions until the bank runs out', () {
      const big = InSyncGame(
        rounds: 3,
        questions: [
          InSyncQuestion('A', ['x', 'y']),
          InSyncQuestion('B', ['x', 'y']),
          InSyncQuestion('C', ['x', 'y']),
          InSyncQuestion('D', ['x', 'y']),
          InSyncQuestion('E', ['x', 'y']),
          InSyncQuestion('F', ['x', 'y']),
          InSyncQuestion('G', ['x', 'y']),
        ],
      );
      final rng = Random(7);
      var s = big.playerJoined(big.initialState(['p1'], rng), 'p2');
      s = big.apply(s, 'p1', {'type': 'start'}, rng);
      final first = (s['deck'] as List).toSet();
      s = big.apply(s, 'p1', {'type': 'start'}, rng); // ignored mid-game
      s = {...s, 'phase': 'done'};
      s = big.apply(s, 'p1', {'type': 'start'}, rng);
      final second = (s['deck'] as List).toSet();
      expect(first.intersection(second), isEmpty);
      // Only one unseen question is left, so the bank starts over.
      s = big.apply({...s, 'phase': 'done'}, 'p1', {'type': 'start'}, rng);
      expect((s['deck'] as List).toSet(), hasLength(3));
      expect(s['seen'], hasLength(3));
      expect(big.viewFor(s, 'p1').containsKey('seen'), isFalse);
    });

    test('the real bank has 100 unique questions', () {
      expect(inSyncQuestions, hasLength(100));
      expect(inSyncQuestions.map((q) => q.prompt).toSet(), hasLength(100));
      for (final q in inSyncQuestions.where((q) => q.personal)) {
        expect(q.choices.length, greaterThanOrEqualTo(2), reason: q.prompt);
      }
    });

    test('is registered and the deck is valid', () {
      expect(games['in_sync'], isA<InSyncGame>());
      expect(inSyncQuestions.length, greaterThanOrEqualTo(10));
      for (final q in inSyncQuestions) {
        expect(q.choices.length, inInclusiveRange(2, 5), reason: q.prompt);
        if (q.personal) expect(q.choices.length, greaterThanOrEqualTo(2));
      }
    });
  });

  group('protocol', () {
    test('client messages round-trip', () {
      const messages = <ClientMessage>[
        CreateRoom(name: 'Ana', gameId: 'counter'),
        JoinRoom(code: 'ABCD', name: 'Ben', token: 't'),
        JoinRoom(code: 'ABCD', name: 'Ben'),
        SendAction({'type': 'increment'}),
        LeaveRoom(),
      ];
      for (final m in messages) {
        expect(ClientMessage.decode(m.encode()).toJson(), m.toJson());
      }
    });

    test('server messages round-trip', () {
      const messages = <ServerMessage>[
        Welcome(code: 'ABCD', playerId: 'p1', token: 't', gameId: 'counter'),
        RoomUpdate(
          players: [PlayerInfo(id: 'p1', name: 'Ana', connected: true)],
          state: {'count': 3},
        ),
        ErrorMessage('Room is full'),
      ];
      for (final m in messages) {
        expect(ServerMessage.decode(m.encode()).toJson(), m.toJson());
      }
    });
  });

  group('SketchGame', () {
    const game = SketchGame(words: ['Cat', 'Dog', 'Sun', 'Hat']);
    final rng = Random(3);

    Map<String, Object?> act(
      Map<String, Object?> s,
      String p,
      Map<String, Object?> a,
    ) =>
        game.apply(s, p, a, rng);

    Map<String, Object?> lobby(List<String> players) {
      var s = game.initialState([players.first], rng);
      for (final p in players.skip(1)) {
        s = game.playerJoined(s, p);
      }
      return s;
    }

    Map<String, Object?> started(List<String> players, {int turnsEach = 1}) =>
        act(lobby(players), players.first,
            {'type': 'start', 'turnsEach': turnsEach});

    Map<String, Object?> scores(Map<String, Object?> s) =>
        Map<String, Object?>.from(s['scores'] as Map);

    test('allows up to 8 players and the first player draws first', () {
      expect(game.maxPlayers, 8);
      final s = started(['p1', 'p2', 'p3']);
      expect(s['phase'], 'drawing');
      expect(s['drawer'], 'p1');
      expect(game.viewFor(s, 'p1')['word'], isNotNull);
      expect(game.viewFor(s, 'p2').containsKey('word'), isFalse);
      expect(game.viewFor(s, 'p3').containsKey('word'), isFalse);
      expect(game.timer(s)!.after, const Duration(seconds: 90));
    });

    test('everyone draws turnsEach times in order, then the game ends', () {
      var s = started(['p1', 'p2', 'p3'], turnsEach: 2);
      final drawers = <Object?>[];
      while (s['phase'] != 'done') {
        drawers.add(s['drawer']);
        s = act(s, hostPlayerId, {'type': 'timeout', 'round': s['round']});
        s = act(s, hostPlayerId, {'type': 'next', 'round': s['round']});
      }
      expect(drawers, ['p1', 'p2', 'p3', 'p1', 'p2', 'p3']);
      expect(SketchGame.turnProgress(s), (6, 6));
    });

    test('the drawer picks who got it; faster guesses score more', () {
      var s = started(['p1', 'p2', 'p3']);
      // Not one of the test words, so it cannot win the turn by itself.
      s = act(s, 'p3', {'type': 'guess', 'text': ' a cow? '});
      expect(s['guesses'], [
        {'by': 'p3', 'text': 'a cow?'},
      ]);
      expect(
        () => act(s, 'p1', {'type': 'correct', 'by': 'p1'}),
        throwsA(isA<IllegalAction>()),
      );
      expect(
        () => act(s, 'p2', {'type': 'correct', 'by': 'p3'}),
        throwsA(isA<IllegalAction>()),
      );
      // 80 of 90 seconds left: within the first 15, full points.
      s = act(s, 'p1', {'type': 'correct', 'by': 'p3', timerLeftKey: 80000});
      expect(s['phase'], 'reveal');
      expect(s['winner'], 'p3');
      expect(s['points'], 10);
      // The drawer gets half, rounded up.
      expect(scores(s), {'p1': 5, 'p2': 0, 'p3': 10});
      expect(game.viewFor(s, 'p2')['word'], isNotNull);
    });

    test('the drawer\'s share shrinks with a slow drawing too', () {
      expect(SketchGame.drawerPointsFor(10), 5); // within 15 seconds
      expect(SketchGame.drawerPointsFor(7), 4);
      expect(SketchGame.drawerPointsFor(3), 2); // at the buzzer
    });

    test('guess points slide from 10 to 3 over the turn', () {
      expect(game.guessPoints(const Duration(seconds: 90)), 10);
      expect(game.guessPoints(const Duration(seconds: 75)), 10);
      expect(game.guessPoints(const Duration(seconds: 37, milliseconds: 500)),
          7); // Halfway down the slide.
      expect(game.guessPoints(Duration.zero), 3);
      expect(game.guessPoints(null), 10);
    });

    test('a timeout scores nobody, and the reveal moves on by itself', () {
      var s = started(['p1', 'p2']);
      expect(act(s, 'p2', {'type': 'timeout', 'round': 0}), same(s));
      s = act(s, hostPlayerId, {'type': 'timeout', 'round': 0});
      expect(s['result'], 'timeout');
      expect(scores(s), {'p1': 0, 'p2': 0});
      final reveal = game.timer(s)!;
      expect(reveal.key, 'reveal:0');
      expect(reveal.after, const Duration(seconds: 10));
      s = act(s, hostPlayerId, reveal.action);
      expect(s['drawer'], 'p2');
      // A late tap on "next" from the old reveal is ignored.
      expect(act(s, 'p1', {'type': 'next', 'round': 0}), same(s));
    });

    test('strokes are built from streamed segments', () {
      var s = started(['p1', 'p2']);
      expect(game.isStreamed({'type': 'draw'}), isTrue);
      s = act(s, 'p1', {
        'type': 'draw',
        's': [
          {
            'i': 0,
            'c': 2,
            'w': 1,
            'p': [10, 10, 20, 20]
          },
        ],
      });
      s = act(s, 'p1', {
        'type': 'draw',
        's': [
          {
            'i': 0,
            'p': [30, 30]
          },
          {
            'i': 1,
            'c': 0,
            'w': 0,
            'p': [5000, -4]
          }, // clamped
          {
            'i': 7,
            'p': [1, 1]
          }, // out of order, dropped
        ],
      });
      expect(s['strokes'], [
        {
          'c': 2,
          'w': 1,
          'p': [10, 10, 20, 20, 30, 30]
        },
        {
          'c': 0,
          'w': 0,
          'p': [1000, 0]
        },
      ]);
      var view = game.viewFor(started(['p1', 'p2']), 'p2');
      view = game.applyStreamed(view, 'p1', {
        'type': 'draw',
        's': [
          {
            'i': 0,
            'c': 2,
            'w': 1,
            'p': [10, 10, 20, 20, 30, 30]
          },
          {
            'i': 1,
            'c': 0,
            'w': 0,
            'p': [5000, -4]
          },
        ],
      });
      expect(view['strokes'], s['strokes']);
      expect(game.applyStreamed(view, 'p2', {'type': 'draw', 's': []}),
          same(view));
      expect(
        () => act(s, 'p2', {'type': 'draw', 's': []}),
        throwsA(isA<IllegalAction>()),
      );
    });

    test('undo, clear and skip', () {
      var s = started(['p1', 'p2']);
      final word = s['word'];
      s = act(s, 'p1', {'type': 'skip'});
      expect(s['word'], isNot(word));
      s = act(s, 'p1', {
        'type': 'draw',
        's': [
          {
            'i': 0,
            'p': [1, 1]
          },
          {
            'i': 1,
            'p': [2, 2]
          },
        ],
      });
      expect(
        () => act(s, 'p1', {'type': 'skip'}),
        throwsA(isA<IllegalAction>()),
      );
      s = act(s, 'p1', {'type': 'undo'});
      expect(s['strokes'], hasLength(1));
      s = act(s, 'p1', {'type': 'clear'});
      expect(s['strokes'], isEmpty);
    });

    test('a late joiner enters the rotation; a leaving drawer is skipped', () {
      var s = started(['p1', 'p2']);
      s = game.playerJoined(s, 'p3');
      expect(scores(s)['p3'], 0);
      expect(SketchGame.turnProgress(s), (1, 3));
      s = act(s, hostPlayerId, {'type': 'timeout', 'round': 0});
      s = act(s, hostPlayerId, {'type': 'next', 'round': 0});
      expect(s['drawer'], 'p2');
      s = game.playerLeft(s, 'p2');
      expect(s['phase'], 'reveal');
      expect(s['result'], 'skipped');
      s = act(s, hostPlayerId, {'type': 'next', 'round': 1});
      expect(s['drawer'], 'p3');
      s = game.playerLeft(s, 'p1');
      expect(s['phase'], 'lobby'); // Only one player left.
    });

    test('replaying resets scores and keeps the turns setting', () {
      var s = started(['p1', 'p2']);
      s = act(s, 'p1', {'type': 'correct', 'by': 'p2'});
      s = act(s, hostPlayerId, {'type': 'next', 'round': 0});
      s = act(s, 'p2', {'type': 'correct', 'by': 'p1'});
      s = act(s, hostPlayerId, {'type': 'next', 'round': 1});
      expect(s['phase'], 'done');
      expect(scores(s), {'p1': 15, 'p2': 15});
      s = act(s, 'p2', {'type': 'start'});
      expect(s['turnsEach'], 1);
      expect(scores(s), {'p1': 0, 'p2': 0});
    });

    test('near misses are spotted', () {
      bool c(String g, String w) => SketchGame.isCloseGuess(g, w);
      expect(c('teddy bera', 'Teddy bear'), isTrue); // swapped letters
      expect(c('giraff', 'Giraffe'), isTrue); // one missing
      expect(c('teddy', 'Teddy bear'), isTrue); // one of two words
      expect(c('elefant', 'Elephant'), isTrue); // two off, long word
      expect(c('cat', 'Cat'), isFalse); // exact is not "close"
      expect(c('bat', 'Cat'), isFalse); // short words: no near misses
      expect(c('table', 'Apple'), isFalse);
    });

    test('a near miss is private, scores nothing, and is counted', () {
      const near = SketchGame(words: ['Giraffe']);
      var s = near.playerJoined(near.initialState(['p1'], rng), 'p2');
      s = near.playerJoined(s, 'p3');
      s = near.apply(s, 'p1', {'type': 'start', 'turnsEach': 1}, rng);
      s = near.apply(s, 'p2', {'type': 'guess', 'text': 'girafe'}, rng);
      expect(s['phase'], 'drawing');
      expect(s['guesses'], isEmpty); // Not shown to the others.
      expect(near.viewFor(s, 'p2')['close'], {'p2': 'girafe'});
      expect(near.viewFor(s, 'p3')['close'], isEmpty);
      expect(s['closeCounts'], {'p2': 1});
    });

    test('a new word restarts the turn clock', () {
      var s = started(['p1', 'p2']);
      final before = game.timer(s)!.key;
      s = act(s, 'p1', {'type': 'skip'});
      final after = game.timer(s)!;
      expect(after.key, isNot(before)); // The host re-arms on a new key.
      expect(after.after, const Duration(seconds: 90));
      expect(after.action, {'type': 'timeout', 'round': s['round']});
      // The next turn starts its own count again.
      s = act(s, hostPlayerId, {'type': 'timeout', 'round': 0});
      s = act(s, hostPlayerId, {'type': 'next', 'round': 0});
      expect(s['skips'], 0);
    });

    test('typed answers are matched forgivingly', () {
      bool m(String g, String w) => SketchGame.matchesWord(g, w);
      expect(m('teddy bear', 'Teddy bear'), isTrue);
      expect(m('  TeddyBear! ', 'Teddy bear'), isTrue);
      expect(m('a teddy-bear', 'Teddy bear'), isTrue);
      expect(m('the cats', 'Cat'), isTrue);
      expect(m('boxes', 'Box'), isTrue);
      expect(m('ice cream', 'Ice cream'), isTrue);
      expect(m('teddy', 'Teddy bear'), isFalse);
      expect(m('cat', 'Catapult'), isFalse);
      expect(m('', 'Cat'), isFalse);
    });

    test('typing the word ends the turn and scores the typist', () {
      var s = started(['p1', 'p2', 'p3']);
      final word = s['word'] as String;
      s = act(s, 'p2', {'type': 'guess', 'text': 'nope'});
      s = act(s, 'p3', {
        'type': 'guess',
        'text': ' ${word.toUpperCase()} ',
        timerLeftKey: 60000, // 30 seconds in.
      });
      expect(s['phase'], 'reveal');
      expect(s['winner'], 'p3');
      expect(s['points'], game.guessPoints(const Duration(seconds: 60)));
      expect(scores(s), {
        'p1': SketchGame.drawerPointsFor(s['points'] as int),
        'p2': 0,
        'p3': s['points'],
      });
      // The winning guess is not shown; the wrong one still is.
      expect(s['guesses'], [
        {'by': 'p2', 'text': 'nope'},
      ]);
    });

    test('a mid-game joiner prompts the host, who can restart', () {
      var s = started(['p1', 'p2']);
      s = act(s, 'p1', {'type': 'correct', 'by': 'p2'});
      s = game.playerJoined(s, 'p3');
      expect(s['lateJoiners'], ['p3']);
      // Only the host (the longest-seated player) decides.
      expect(
        () => act(s, 'p2', {'type': 'restart'}),
        throwsA(isA<IllegalAction>()),
      );
      final kept = act(s, 'p1', {'type': 'keepPlaying'});
      expect(kept['lateJoiners'], isEmpty);
      expect(kept['phase'], 'reveal');

      final round = s['round'] as int;
      s = act(s, 'p1', {'type': 'restart'});
      expect(s['phase'], 'drawing');
      expect(s['drawer'], 'p1');
      expect(s['lateJoiners'], isEmpty);
      expect(scores(s), {'p1': 0, 'p2': 0, 'p3': 0});
      expect(SketchGame.turnProgress(s), (1, 3));
      // A new round number, so the old timer cannot end the new turn.
      expect(s['round'], round + 1);
      expect(
          act(s, hostPlayerId, {'type': 'timeout', 'round': round}), same(s));
    });

    test('joining in the lobby is not a late join', () {
      final s = game.playerJoined(lobby(['p1', 'p2']), 'p3');
      expect(s['lateJoiners'], isNull);
    });

    test('the real word list has no duplicates', () {
      expect(sketchWords.length, greaterThanOrEqualTo(2000));
      // Typed answers ignore spaces and punctuation, so duplicates must too.
      expect(
        sketchWords
            .map((w) => w.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), ''))
            .toSet(),
        hasLength(sketchWords.length),
      );
      expect(
        sketchWords.map((w) => w.toLowerCase()).toSet(),
        hasLength(sketchWords.length),
      );
      expect(games['sketch'], isA<SketchGame>());
    });
  });

  group('WhoGame', () {
    const game = WhoGame(rounds: 2, maxQuestions: 3, people: ['A', 'B', 'C']);
    final rng = Random(5);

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

    test('the holder sees the person, the guesser does not', () {
      final s = started();
      expect(s['phase'], 'asking');
      expect(s['holder'], 'p1');
      expect(game.viewFor(s, 'p1')['person'], isIn(['A', 'B', 'C']));
      expect(game.viewFor(s, 'p2').containsKey('person'), isFalse);
      expect(game.viewFor(s, 'p2').containsKey('seen'), isFalse);
    });

    test('the person can be swapped or typed only before the first answer', () {
      var s = started();
      final first = s['person'];
      s = act(s, 'p1', {'type': 'skip'});
      expect(s['person'], isNot(first));
      s = act(s, 'p1', {'type': 'custom', 'name': '  My mom  '});
      expect(s['person'], 'My mom');
      expect(s['custom'], isTrue);
      expect(
        () => act(s, 'p2', {'type': 'custom', 'name': 'x'}),
        throwsA(isA<IllegalAction>()),
      );
      s = act(s, 'p1', {'type': 'answer', 'a': 'yes'});
      expect(
        () => act(s, 'p1', {'type': 'skip'}),
        throwsA(isA<IllegalAction>()),
      );
    });

    test('typed and spoken questions both use one up', () {
      var s = started();
      s = act(s, 'p2', {'type': 'ask', 'text': 'Are they real?'});
      expect(s['pending'], 'Are they real?');
      s = act(s, 'p1', {'type': 'answer', 'a': 'no'});
      s = act(s, 'p1', {'type': 'answer', 'a': 'maybe'}); // asked aloud
      expect(s['log'], [
        {'q': 'Are they real?', 'a': 'no'},
        {'q': null, 'a': 'maybe'},
      ]);
      expect(s['pending'], isNull);
      s = act(s, 'p1', {'type': 'undo'});
      expect(s['log'], hasLength(1));
      expect(
        () => act(s, 'p1', {'type': 'answer', 'a': 'perhaps'}),
        throwsA(isA<IllegalAction>()),
      );
    });

    test('running out of questions leaves a guess, then the holder ends it',
        () {
      var s = started();
      for (var i = 0; i < 3; i++) {
        s = act(s, 'p1', {'type': 'answer', 'a': 'no'});
      }
      expect(act(s, 'p1', {'type': 'answer', 'a': 'no'})['log'], hasLength(3));
      expect(
        () => act(s, 'p2', {'type': 'ask', 'text': 'One more?'}),
        throwsA(isA<IllegalAction>()),
      );
      s = act(s, 'p2', {'type': 'guess', 'text': 'Is it B?'});
      expect(s['guesses'], ['Is it B?']);
      s = act(s, 'p1', {'type': 'end'});
      expect(s['phase'], 'reveal');
      expect(s['result'], 'missed');
      expect(game.viewFor(s, 'p2')['person'], isNotNull);
    });

    test('the holder cannot end early, but the guesser can give up', () {
      var s = started();
      expect(
        () => act(s, 'p1', {'type': 'end'}),
        throwsA(isA<IllegalAction>()),
      );
      s = act(s, 'p2', {'type': 'end'});
      expect(s['result'], 'missed');
    });

    test('a correct guess scores, then roles swap and the game ends', () {
      var s = started();
      s = act(s, 'p1', {'type': 'answer', 'a': 'yes'});
      s = act(s, 'p1', {'type': 'correct'});
      expect(s['score'], 1);
      expect((s['history'] as List).single, containsPair('questions', 1));
      s = act(s, 'p2', {'type': 'next', 'round': 0});
      s = act(s, 'p1', {'type': 'next', 'round': 0}); // late duplicate
      expect(s['holder'], 'p2');
      expect(s['log'], isEmpty);
      s = act(s, 'p2', {'type': 'correct'});
      s = act(s, 'p1', {'type': 'next', 'round': 1});
      expect(s['phase'], 'done');
      expect(s['score'], 2);
    });

    test('the real list has no duplicates', () {
      expect(whoPeople.length, greaterThanOrEqualTo(100));
      expect(
        whoPeople.map((p) => p.toLowerCase()).toSet(),
        hasLength(whoPeople.length),
      );
      expect(games['who_is_it'], isA<WhoGame>());
    });
  });

  group('OddOneOutGame', () {
    const game = OddOneOutGame(categories: [
      (name: 'Fruit', words: ['Apple', 'Banana', 'Cherry']),
    ]);

    Map<String, Object?> act(
      Map<String, Object?> s,
      String p,
      Map<String, Object?> a, [
      int seed = 1,
    ]) =>
        game.apply(s, p, a, Random(seed));

    Map<String, Object?> started({int rounds = 2, int seed = 1}) {
      var s = game.initialState(['p1'], Random(seed));
      s = game.playerJoined(s, 'p2');
      s = game.playerJoined(s, 'p3');
      s = game.playerJoined(s, 'p4');
      return act(s, 'p1', {'type': 'start', 'rounds': rounds}, seed);
    }

    /// Everyone gives a clue in turn.
    Map<String, Object?> allClues(Map<String, Object?> s) {
      for (final p in (s['clueOrder'] as List).cast<String>()) {
        s = act(s, p, {'type': 'clue', 'text': 'clue from $p'});
      }
      return s;
    }

    String outsider(Map<String, Object?> s) => s['outsider'] as String;
    List<String> others(Map<String, Object?> s) => (s['players'] as List)
        .cast<String>()
        .where((p) => p != outsider(s))
        .toList();
    Map<String, Object?> scores(Map<String, Object?> s) =>
        Map<String, Object?>.from(s['scores'] as Map);

    test('needs three players; the odd one out sees only the category', () {
      var two = game.playerJoined(game.initialState(['p1'], Random(1)), 'p2');
      expect(() => act(two, 'p1', {'type': 'start'}),
          throwsA(isA<IllegalAction>()));

      final s = started();
      expect(s['phase'], 'clues');
      final odd = game.viewFor(s, outsider(s));
      expect(odd['youAreOutsider'], isTrue);
      expect(odd.containsKey('word'), isFalse);
      expect(odd['category'], 'Fruit');
      final normal = game.viewFor(s, others(s).first);
      expect(normal['youAreOutsider'], isFalse);
      expect(normal['word'], isIn(['Apple', 'Banana', 'Cherry']));
      expect(normal.containsKey('outsider'), isFalse); // Secret for everyone.
    });

    test('clues go round in order; a slow player is skipped', () {
      var s = started();
      final order = (s['clueOrder'] as List).cast<String>();
      expect(order.toSet(), {'p1', 'p2', 'p3', 'p4'});
      expect(
        () => act(s, order[1], {'type': 'clue', 'text': 'too early'}),
        throwsA(isA<IllegalAction>()),
      );
      s = act(s, order[0], {'type': 'clue', 'text': 'red'});
      s = act(s, hostPlayerId,
          {'type': 'timeout', 'phase': 'clues', 'round': 0, 'index': 1});
      expect((s['clues'] as List)[1], {'by': order[1], 'text': '…'});
      expect(game.timer(s)!.key, 'clue:0:2');
      s = act(s, order[2], {'type': 'clue', 'text': 'sweet'});
      s = act(s, order[3], {'type': 'clue', 'text': 'tree'});
      expect(s['phase'], 'vote');
    });

    test('votes are secret until the end, and not for yourself', () {
      var s = allClues(started());
      final voters = (s['players'] as List).cast<String>();
      expect(
        () => act(s, 'p1', {'type': 'vote', 'target': 'p1'}),
        throwsA(isA<IllegalAction>()),
      );
      s = act(s, voters[0], {'type': 'vote', 'target': voters[1]});
      final view = game.viewFor(s, voters[2]);
      expect(view['voted'], [voters[0]]);
      expect(view['votes'], isEmpty);
      expect(game.viewFor(s, voters[0])['votes'], {voters[0]: voters[1]});
    });

    test('caught, then a wrong guess: the detectives score', () {
      var s = allClues(started());
      final odd = outsider(s);
      final friends = others(s);
      for (final p in friends) {
        s = act(s, p, {'type': 'vote', 'target': odd});
      }
      s = act(s, odd, {'type': 'vote', 'target': friends.first});
      expect(s['phase'], 'guess');
      expect(game.viewFor(s, friends.first)['caught'], odd);
      s = act(s, odd, {'type': 'guessWord', 'text': 'Grape'});
      expect(s['phase'], 'reveal');
      expect(s['result'], 'caught');
      expect(scores(s), {
        for (final p in friends) p: OddOneOutGame.catchPoints,
        odd: 0,
      });
      expect(game.viewFor(s, friends.first)['outsider'], odd); // Revealed.
    });

    test('caught, but guessing the word steals points', () {
      var s = allClues(started());
      final odd = outsider(s);
      final word = s['word'] as String;
      for (final p in others(s)) {
        s = act(s, p, {'type': 'vote', 'target': odd});
      }
      s = act(s, odd, {'type': 'vote', 'target': others(s).first});
      s = act(
          s, odd, {'type': 'guessWord', 'text': ' the ${word.toLowerCase()} '});
      expect(s['result'], 'stolen');
      expect(scores(s)[odd], OddOneOutGame.stealPoints);
    });

    test('a tie or a wrong pick lets the odd one out escape', () {
      var s = allClues(started());
      final odd = outsider(s);
      final [a, b, c] = others(s);
      // Two votes each on two players: nobody stands out.
      s = act(s, a, {'type': 'vote', 'target': odd});
      s = act(s, odd, {'type': 'vote', 'target': b});
      s = act(s, b, {'type': 'vote', 'target': odd});
      s = act(s, c, {'type': 'vote', 'target': b});
      expect(s['result'], 'escaped');
      expect(scores(s)[odd], OddOneOutGame.escapePoints);
      expect(scores(s)[a], OddOneOutGame.catchPoints); // Right, if outvoted.
      expect(scores(s)[c], 0);
    });

    test('the vote timer counts whatever votes are in', () {
      var s = allClues(started());
      s = act(
          s, hostPlayerId, {'type': 'timeout', 'phase': 'vote', 'round': 0});
      expect(s['result'], 'escaped'); // Nobody voted.
    });

    test('rounds move on and the game ends; late joiners wait', () {
      var s = allClues(started(rounds: 2));
      s = act(
          s, hostPlayerId, {'type': 'timeout', 'phase': 'vote', 'round': 0});
      s = game.playerJoined(s, 'p5');
      expect(game.timer(s)!.action, {'type': 'next', 'round': 0});
      s = act(s, hostPlayerId, {'type': 'next', 'round': 0});
      expect(s['round'], 1);
      expect((s['roundPlayers'] as List), contains('p5'));
      expect(s['word'], isNot((s['history'] as List).single['word']));
      s = allClues(s);
      s = act(
          s, hostPlayerId, {'type': 'timeout', 'phase': 'vote', 'round': 1});
      s = act(s, hostPlayerId, {'type': 'next', 'round': 1});
      expect(s['phase'], 'done');
    });

    test('a joiner mid-round cannot vote until the next round', () {
      var s = allClues(started());
      s = game.playerJoined(s, 'p5');
      expect(
        () => act(s, 'p5', {'type': 'vote', 'target': 'p1'}),
        throwsA(isA<IllegalAction>()),
      );
    });

    test('if the odd one out leaves, the round is void', () {
      var s = started();
      s = game.playerLeft(s, outsider(s));
      expect(s['phase'], 'reveal');
      expect(s['result'], 'void');
      expect((s['scores'] as Map).values.every((v) => v == 0), isTrue);
    });

    test('a clue giver leaving passes the turn on', () {
      var s = started();
      final order = (s['clueOrder'] as List).cast<String>();
      final leaver = order[0] == outsider(s) ? order[1] : order[0];
      s = game.playerLeft(s, leaver);
      expect((s['clueOrder'] as List), isNot(contains(leaver)));
      expect(s['phase'], 'clues');
    });

    test('only the chosen categories are played', () {
      const many = OddOneOutGame(categories: [
        (name: 'Fruit', words: ['Apple', 'Banana']),
        (name: 'Pets', words: ['Dog', 'Cat']),
        (name: 'Tools', words: ['Saw', 'Drill']),
      ]);
      var s = many.initialState(['p1'], Random(1));
      for (final p in ['p2', 'p3']) {
        s = many.playerJoined(s, p);
      }
      s = many.apply(
          s,
          'p1',
          {
            'type': 'start',
            'rounds': 6,
            'categories': ['Pets', 'Nope'],
          },
          Random(1));
      expect(s['chosen'], ['Pets']);
      // Six rounds from a category of two words: every round is still Pets.
      for (var round = 0; round < 6; round++) {
        expect(s['category'], 'Pets');
        s = many.apply(
            s,
            hostPlayerId,
            {'type': 'timeout', 'phase': 'vote', 'round': s['round']},
            Random(round));
        while (s['phase'] != 'reveal') {
          s = many.apply(
              s,
              hostPlayerId,
              {
                'type': 'timeout',
                'phase': s['phase'],
                'round': s['round'],
                'index': s['clueIndex'],
              },
              Random(round));
        }
        s = many.apply(
            s, 'p1', {'type': 'next', 'round': s['round']}, Random(round));
        if (s['phase'] == 'done') break;
      }
      // Asking for nothing that exists plays everything.
      final all = many.apply({...s, 'phase': 'lobby'}, 'p1',
          {'type': 'start', 'categories': []}, Random(1));
      expect(all['chosen'], isEmpty);
    });

    test('the real word bank is sound', () {
      expect(oddOneOutCategories.length, greaterThanOrEqualTo(45));
      // Every category sits in exactly one pack.
      final inPacks = [for (final p in oddOneOutPacks) ...p.categories];
      expect(inPacks.toSet(), hasLength(inPacks.length));
      expect(inPacks.toSet(), oddOneOutCategories.map((c) => c.name).toSet());
      for (final c in oddOneOutCategories) {
        expect(c.words.length, greaterThanOrEqualTo(16), reason: c.name);
        expect(c.words.map((w) => w.toLowerCase()).toSet(),
            hasLength(c.words.length),
            reason: c.name);
      }
      expect(games['odd_one_out'], isA<OddOneOutGame>());
    });
  });

  group('MostLikelyToGame', () {
    const game = MostLikelyToGame(prompts: ['nap', 'sing', 'dance']);

    Map<String, Object?> act(
      Map<String, Object?> s,
      String p,
      Map<String, Object?> a,
    ) =>
        game.apply(s, p, a, Random(2));

    Map<String, Object?> started({int rounds = 2}) {
      var s = game.initialState(['p1'], Random(2));
      for (final p in ['p2', 'p3', 'p4']) {
        s = game.playerJoined(s, p);
      }
      return act(s, 'p1', {'type': 'start', 'rounds': rounds});
    }

    Map<String, Object?> scores(Map<String, Object?> s) =>
        Map<String, Object?>.from(s['scores'] as Map);

    test('needs three players and deals a prompt', () {
      final two = game.playerJoined(game.initialState(['p1'], Random(1)), 'p2');
      expect(() => act(two, 'p1', {'type': 'start'}),
          throwsA(isA<IllegalAction>()));
      final s = started();
      expect(s['phase'], 'vote');
      expect(s['prompt'], isIn(['nap', 'sing', 'dance']));
      expect(game.viewFor(s, 'p1').containsKey('deck'), isFalse);
    });

    test('votes stay anonymous, even at the reveal', () {
      var s = started();
      s = act(s, 'p1', {'type': 'vote', 'target': 'p1'}); // Self is fine.
      final view = game.viewFor(s, 'p2');
      expect(view['voted'], ['p1']);
      expect(view.containsKey('votes'), isFalse);
      expect(view.containsKey('myVote'), isFalse);
      expect(game.viewFor(s, 'p1')['myVote'], 'p1');
      for (final p in ['p2', 'p3', 'p4']) {
        s = act(s, p, {'type': 'vote', 'target': 'p2'});
      }
      expect(s['phase'], 'reveal');
      expect(game.viewFor(s, 'p3').containsKey('votes'), isFalse);
      expect(s['tally'], {'p1': 1, 'p2': 3});
    });

    test('the title goes to the most votes; voting with the room scores', () {
      var s = started();
      s = act(s, 'p1', {'type': 'vote', 'target': 'p2'});
      s = act(s, 'p2', {'type': 'vote', 'target': 'p3'});
      s = act(s, 'p3', {'type': 'vote', 'target': 'p2'});
      s = act(s, 'p4', {'type': 'vote', 'target': 'p4'});
      expect(s['winners'], ['p2']);
      expect(scores(s), {'p1': 1, 'p2': 0, 'p3': 1, 'p4': 0});
    });

    test('ties share the title', () {
      var s = started();
      s = act(s, 'p1', {'type': 'vote', 'target': 'p2'});
      s = act(s, 'p2', {'type': 'vote', 'target': 'p3'});
      s = act(s, 'p3', {'type': 'vote', 'target': 'p2'});
      s = act(s, 'p4', {'type': 'vote', 'target': 'p3'});
      expect(s['winners'], ['p2', 'p3']);
      expect(scores(s).values.every((v) => v == 1), isTrue);
    });

    test('the timer reveals what is in; then prompts run out', () {
      var s = started(rounds: 2);
      s = act(s, 'p1', {'type': 'vote', 'target': 'p4'});
      s = act(s, hostPlayerId, {'type': 'timeout', 'round': 0});
      expect(s['winners'], ['p4']);
      expect(game.timer(s)!.action, {'type': 'next', 'round': 0});
      s = act(s, hostPlayerId, {'type': 'next', 'round': 0});
      expect(s['prompt'], isNot((s['history'] as List).single['prompt']));
      s = act(s, hostPlayerId, {'type': 'timeout', 'round': 1});
      s = act(s, hostPlayerId, {'type': 'next', 'round': 1});
      expect(s['phase'], 'done');
    });

    test('a leaver\'s votes vanish, and the round can finish without them', () {
      var s = started();
      for (final p in ['p1', 'p2', 'p3']) {
        s = act(s, p, {'type': 'vote', 'target': 'p1'});
      }
      s = game.playerLeft(s, 'p4');
      expect(s['phase'], 'reveal');
      s = game.playerLeft(s, 'p3');
      expect(s['phase'], 'lobby'); // Two left: not enough.
    });

    test('the real prompts are unique and plentiful', () {
      expect(mostLikelyToPrompts.length, greaterThanOrEqualTo(80));
      expect(
          mostLikelyToPrompts.toSet(), hasLength(mostLikelyToPrompts.length));
      expect(games['most_likely_to'], isA<MostLikelyToGame>());
    });
  });
}
