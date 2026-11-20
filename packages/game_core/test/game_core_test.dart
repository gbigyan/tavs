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
    const game = SketchGame(rounds: 2, words: ['Cat', 'Dog', 'Sun']);
    final rng = Random(3);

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

    List<Object?> strokes(Map<String, Object?> s) => s['strokes'] as List;

    test('the first player draws a hidden word with a 90 second timer', () {
      final s = started();
      expect(s['phase'], 'drawing');
      expect(s['drawer'], 'p1');
      expect(game.viewFor(s, 'p1')['word'], isIn(['Cat', 'Dog', 'Sun']));
      expect(game.viewFor(s, 'p2').containsKey('word'), isFalse);
      final timer = game.timer(s)!;
      expect(timer.after, const Duration(seconds: 90));
      expect(timer.action, {'type': 'timeout', 'round': 0});
      expect(const SketchGame().turnTime, const Duration(seconds: 90));
    });

    test('strokes are built from streamed segments', () {
      var s = started();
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
      expect(strokes(s), [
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
      // The guesser's copy, built from relays, ends up the same.
      var view = game.viewFor(started(), 'p2');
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
      expect(view['strokes'], strokes(s));
      // Only the drawer's strokes count.
      expect(game.applyStreamed(view, 'p2', {'type': 'draw', 's': []}),
          same(view));
      expect(
        () => act(s, 'p2', {'type': 'draw', 's': []}),
        throwsA(isA<IllegalAction>()),
      );
    });

    test('undo, clear and skip', () {
      var s = started();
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
      expect(strokes(s), hasLength(1));
      s = act(s, 'p1', {'type': 'clear'});
      expect(strokes(s), isEmpty);
    });

    test('guesses, a correct call, and roles swapping', () {
      var s = started();
      s = act(s, 'p2', {'type': 'guess', 'text': '  a cat?  '});
      expect(s['guesses'], ['a cat?']);
      expect(
        () => act(s, 'p2', {'type': 'correct'}),
        throwsA(isA<IllegalAction>()),
      );
      s = act(s, 'p1', {'type': 'correct'});
      expect(s['phase'], 'reveal');
      expect(s['result'], 'correct');
      expect(s['score'], 1);
      expect(game.timer(s), isNull);
      expect(game.viewFor(s, 'p2')['word'], isNotNull);
      s = act(s, 'p2', {'type': 'next', 'round': 0});
      s = act(s, 'p1', {'type': 'next', 'round': 0}); // late duplicate
      expect(s['round'], 1);
      expect(s['drawer'], 'p2');
      expect(game.timer(s)!.key, isNot('turn:0'));
    });

    test('only the host can time a turn out', () {
      var s = started();
      expect(act(s, 'p2', {'type': 'timeout', 'round': 0}), same(s));
      expect(act(s, hostPlayerId, {'type': 'timeout', 'round': 9}), same(s));
      s = act(s, hostPlayerId, {'type': 'timeout', 'round': 0});
      expect(s['result'], 'timeout');
      expect(s['score'], 0);
      s = act(s, 'p1', {'type': 'next', 'round': 0});
      s = act(s, hostPlayerId, {'type': 'timeout', 'round': 1});
      s = act(s, 'p1', {'type': 'next', 'round': 1});
      expect(s['phase'], 'done');
      expect(s['history'], hasLength(2));
    });

    test('words do not repeat until the list runs out', () {
      var s = started();
      final drawn = <Object?>{s['word']};
      s = act(s, 'p1', {'type': 'skip'});
      drawn.add(s['word']);
      s = act(s, 'p1', {'type': 'skip'});
      drawn.add(s['word']);
      expect(drawn, hasLength(3));
      expect(game.viewFor(s, 'p1').containsKey('seen'), isFalse);
    });

    test('the real word list has no duplicates', () {
      expect(sketchWords.length, greaterThanOrEqualTo(150));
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
}
