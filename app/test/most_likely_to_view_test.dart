import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_core/game_core.dart';
import 'package:tavs/games/most_likely_to_view.dart';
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
      ..gameId = 'most_likely_to'
      ..status = ConnectionStatus.inRoom
      ..players = _players
      ..timerEndsAt = DateTime.now().add(const Duration(seconds: 20))
      ..state = state;

Map<String, Object?> _base(String phase,
        [Map<String, Object?> extra = const {}]) =>
    {
      'phase': phase,
      'players': ['p1', 'p2', 'p3', 'p4'],
      'roundPlayers': ['p1', 'p2', 'p3', 'p4'],
      'rounds': 10,
      'round': 2,
      'prompt': 'miss their own flight',
      'scores': {'p1': 2, 'p2': 1, 'p3': 0, 'p4': 1},
      'history': <Object?>[],
      ...extra,
    };

Future<void> _pump(WidgetTester tester, GameClient client) async {
  tester.view.physicalSize = const Size(375, 812);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: MostLikelyToView(client: client)),
  ));
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('voting on a prompt', (tester) async {
    await _pump(
        tester,
        _client(_base('vote', {
          'voted': ['p2'],
          'myVote': 'p3'
        })));
    expect(tester.takeException(), isNull);
    expect(find.text('miss their own flight?'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
  });

  testWidgets('the reveal, with a tie', (tester) async {
    await _pump(
      tester,
      _client(_base('reveal', {
        'tally': {'p2': 2, 'p3': 2},
        'winners': ['p2', 'p3'],
        'gains': {'p1': 1, 'p4': 1},
      })),
    );
    expect(tester.takeException(), isNull);
    // Both title winners wear a crown (the leaderboard's leader has one too).
    expect(find.text('👑'), findsAtLeastNWidgets(2));
    expect(find.text('You read the room! +1'), findsOneWidget);
  });

  testWidgets('the results', (tester) async {
    await _pump(
      tester,
      _client({
        'phase': 'done',
        'players': ['p1', 'p2', 'p3', 'p4'],
        'rounds': 2,
        'round': 2,
        'scores': {'p1': 2, 'p2': 1, 'p3': 0, 'p4': 1},
        'history': [
          {
            'prompt': 'nap',
            'winners': ['p3'],
            'tally': {'p3': 3}
          },
          {
            'prompt': 'sing',
            'winners': ['p3'],
            'tally': {'p3': 2}
          },
        ],
      }),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Most titles'), findsOneWidget);
  });
}
