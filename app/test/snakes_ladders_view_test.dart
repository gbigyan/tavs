import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_core/game_core.dart';
import 'package:tavs/games/snakes_ladders_view.dart';
import 'package:tavs/net/game_client.dart';

const _players = [
  PlayerInfo(id: 'p1', name: 'Asha', connected: true),
  PlayerInfo(id: 'p2', name: 'Bikash', connected: true),
];

GameClient _client(Map<String, Object?> state) =>
    GameClient(Uri.parse('ws://x'))
      ..playerId = 'p1'
      ..code = 'ABCD'
      ..gameId = 'snakes_ladders'
      ..status = ConnectionStatus.inRoom
      ..players = _players
      ..timerEndsAt = DateTime.now().add(const Duration(seconds: 15))
      ..state = state;

Map<String, Object?> _playing({
  required int move,
  required Map<String, int> positions,
  required String turn,
  Map<String, Object?>? lastRoll,
}) =>
    {
      'phase': 'playing',
      'players': ['p1', 'p2'],
      'game': 0,
      'wins': <String, Object?>{},
      'rollSeconds': 15,
      'positions': positions,
      'stats': <String, Object?>{},
      'turn': turn,
      'sixes': 0,
      'move': move,
      'lastRoll': lastRoll,
    };

/// Bumped to rebuild the view after the test changes the client's state,
/// as a new snapshot from the host would.
final _updates = ValueNotifier(0);

Future<void> _show(WidgetTester tester, GameClient client) async {
  if (tester.any(find.byKey(const ValueKey('page')))) {
    _updates.value++;
    await tester.pump();
    return;
  }
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData.dark(),
    home: Scaffold(
      body: RepaintBoundary(
        key: const ValueKey('page'),
        child: ValueListenableBuilder(
          valueListenable: _updates,
          builder: (context, _, __) => SnakesLaddersView(client: client),
        ),
      ),
    ),
  ));
}

void main() {
  testWidgets('a snake swallows a token, which then bumps another home',
      (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = _client(_playing(
      move: 1,
      positions: {'p1': 6, 'p2': 12},
      turn: 'p2',
    ));
    await _show(tester, client);
    await tester.pump(const Duration(milliseconds: 100));

    // Bikash rolls 4 from 12: onto the snake at 16, down to 6, where Asha
    // is, so she goes back to the start.
    client.state = _playing(
      move: 2,
      positions: {'p1': 0, 'p2': 6},
      turn: 'p1',
      lastRoll: {
        'by': 'p2',
        'die': 4,
        'from': 12,
        'to': 6,
        'via': {'kind': 'snake', 'at': 16, 'name': 'Greed'},
        'bumped': ['p1'],
      },
    );
    await _show(tester, client);

    // Die, four hops, the swallow, the bump: step through all of it.
    for (var t = 0; t < 5400; t += 50) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
    }
    expect(find.textContaining('Greed!'), findsOneWidget);
    expect(find.textContaining('Knocked You back to the start'), findsNothing);
    expect(find.textContaining('back to the start'), findsOneWidget);
  });

  testWidgets('a roll that is not a 1 leaves you at the start', (tester) async {
    final client = _client(_playing(
      move: 1,
      positions: {'p1': 0, 'p2': 0},
      turn: 'p1',
    ));
    await _show(tester, client);
    client.state = _playing(
      move: 2,
      positions: {'p1': 0, 'p2': 0},
      turn: 'p2',
      lastRoll: {'by': 'p1', 'die': 4, 'from': 0, 'to': 0, 'stuck': true},
    );
    await _show(tester, client);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('A 1 is needed to start'), findsOneWidget);
  });
}
