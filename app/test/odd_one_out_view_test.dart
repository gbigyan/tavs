import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_core/game_core.dart';
import 'package:tavs/games/odd_one_out_view.dart';
import 'package:tavs/net/game_client.dart';

const _players = [
  PlayerInfo(id: 'p1', name: 'Ana', connected: true),
  PlayerInfo(id: 'p2', name: 'Ben', connected: true),
  PlayerInfo(id: 'p3', name: 'Bilal', connected: true),
  PlayerInfo(id: 'p4', name: 'Cat', connected: true),
];

GameClient _client(Map<String, Object?> state, {String me = 'p1'}) =>
    GameClient(Uri.parse('ws://x'))
      ..playerId = me
      ..code = 'ABCD'
      ..gameId = 'odd_one_out'
      ..status = ConnectionStatus.inRoom
      ..players = _players
      ..timerEndsAt = DateTime.now().add(const Duration(seconds: 20))
      ..state = state;

Map<String, Object?> _round(String phase,
        {Map<String, Object?> extra = const {}}) =>
    {
      'phase': phase,
      'players': ['p1', 'p2', 'p3', 'p4'],
      'roundPlayers': ['p1', 'p2', 'p3', 'p4'],
      'rounds': 5,
      'round': 1,
      'category': 'Food',
      'word': 'Pizza',
      'youAreOutsider': false,
      'clueOrder': ['p2', 'p1', 'p3', 'p4'],
      'clueIndex': 1,
      'clues': [
        {'by': 'p2', 'text': 'cheesy'},
      ],
      'scores': {'p1': 4, 'p2': 2, 'p3': 0, 'p4': 3},
      'history': <Object?>[],
      ...extra,
    };

Future<void> _pump(WidgetTester tester, GameClient client) async {
  tester.view.physicalSize = const Size(375, 812);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: OddOneOutView(client: client)),
  ));
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('my turn to give a clue', (tester) async {
    await _pump(tester, _client(_round('clues')));
    expect(tester.takeException(), isNull);
    expect(find.text('Pizza'), findsOneWidget);
    expect(find.text('Your turn! One quick clue:'), findsOneWidget);
    expect(find.text('cheesy'), findsOneWidget);
  });

  testWidgets('the odd one out sees the category, not the word',
      (tester) async {
    final state = _round('clues', extra: {'youAreOutsider': true})
      ..remove('word');
    await _pump(tester, _client(state));
    expect(tester.takeException(), isNull);
    expect(find.text('You\'re the Odd One Out!'), findsOneWidget);
    expect(find.text('Pizza'), findsNothing);
  });

  testWidgets('voting', (tester) async {
    await _pump(
      tester,
      _client(_round('vote', extra: {
        'clueIndex': 4,
        'clues': [
          {'by': 'p2', 'text': 'cheesy'},
          {'by': 'p1', 'text': 'round'},
          {'by': 'p3', 'text': 'italy'},
          {'by': 'p4', 'text': 'slices'},
        ],
        'voted': ['p2'],
        'votes': {'p1': 'p3'},
      })),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Who\'s the Odd One Out?'), findsOneWidget);
    expect(find.text('Your vote'), findsOneWidget);
  });

  testWidgets('last chance for the caught player', (tester) async {
    final state = _round('guess', extra: {
      'youAreOutsider': true,
      'caught': 'p1',
    })
      ..remove('word');
    await _pump(tester, _client(state));
    expect(tester.takeException(), isNull);
    expect(find.text('You\'ve been caught!'), findsOneWidget);
  });

  testWidgets('the reveal', (tester) async {
    await _pump(
      tester,
      _client(_round('reveal', extra: {
        'outsider': 'p3',
        'result': 'caught',
        'votes': {'p1': 'p3', 'p2': 'p3', 'p4': 'p3', 'p3': 'p1'},
        'gains': {'p1': 2, 'p2': 2, 'p4': 2},
      })),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Bilal'), findsWidgets);
    expect(find.textContaining('Caught!'), findsOneWidget);
  });

  testWidgets('the results', (tester) async {
    await _pump(
      tester,
      _client({
        'phase': 'done',
        'players': ['p1', 'p2', 'p3', 'p4'],
        'rounds': 2,
        'round': 2,
        'scores': {'p1': 6, 'p2': 2, 'p3': 3, 'p4': 2},
        'history': [
          {
            'outsider': 'p3',
            'result': 'escaped',
            'votes': {'p1': 'p2'},
          },
          {
            'outsider': 'p2',
            'result': 'caught',
            'votes': {'p1': 'p2', 'p3': 'p2'},
          },
        ],
      }),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('You win!'), findsOneWidget);
    expect(find.text('Master of disguise'), findsOneWidget);
    expect(find.text('Super sleuth'), findsOneWidget);
  });
}
