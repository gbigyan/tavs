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
        () => game.apply(game.initialState(['p1'], Random(1)), 'p1', {
          'type': 'nope',
        }, Random(1)),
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
        InSyncQuestion('Who cooks better?', [
          'Me',
          'You',
          'Tie',
        ], personal: true),
      ],
    );

    Map<String, Object?> lobby() =>
        game.playerJoined(game.initialState(['p1'], Random(1)), 'p2');

    Map<String, Object?> act(
      Map<String, Object?> s,
      String p,
      Map<String, Object?> a,
    ) => game.apply(s, p, a, Random(1));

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
}
