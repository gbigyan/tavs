import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_core/game_core.dart';
import 'package:tavs/games/sketch_view.dart';
import 'package:tavs/net/game_client.dart';

/// A client already in a three-player room, with [state] as its view.
GameClient _client(Map<String, Object?> state) =>
    GameClient(Uri.parse('ws://x'))
      ..playerId = 'p1'
      ..code = 'ABCD'
      ..gameId = 'sketch'
      ..status = ConnectionStatus.inRoom
      ..players = const [
        PlayerInfo(id: 'p1', name: 'Ana', connected: true),
        PlayerInfo(id: 'p2', name: 'Cal', connected: true),
        PlayerInfo(id: 'p3', name: 'Ben', connected: true),
      ]
      ..state = state;

Future<void> _pumpAtPhoneSize(WidgetTester tester, GameClient client) async {
  tester.view.physicalSize = const Size(375, 812);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: SketchView(client: client)),
  ));
  // Let the podium rise, rows pop in and the confetti finish.
  await tester.pump(const Duration(seconds: 3));
  await tester.pump(const Duration(seconds: 3));
}

const _players = ['p1', 'p2', 'p3'];

void main() {
  testWidgets('the podium fits a phone, with a shared first place',
      (tester) async {
    await _pumpAtPhoneSize(
      tester,
      _client({
        'phase': 'done',
        'players': _players,
        'turnsEach': 3,
        'scores': {'p1': 39, 'p2': 39, 'p3': 13},
        'history': <Object?>[],
      }),
    );
    expect(tester.takeException(), isNull); // No overflow.
    expect(find.text('It\'s a tie!'), findsOneWidget);
    expect(find.text('Play again'), findsOneWidget);
    // Ana and Cal both show rank 1 in the list.
    expect(find.text('1'), findsWidgets);
  });

  testWidgets('a reveal fits a phone and ranks ties together', (tester) async {
    await _pumpAtPhoneSize(
      tester,
      _client({
        'phase': 'reveal',
        'players': _players,
        'turnsEach': 3,
        'round': 3,
        'drawer': 'p3',
        'drawCounts': {'p1': 1, 'p2': 1, 'p3': 2},
        'word': 'Bread',
        'result': 'correct',
        'winner': 'p1',
        'points': 7,
        'drawerPoints': 3,
        'scores': {'p1': 20, 'p2': 20, 'p3': 3},
        'strokes': <Object?>[],
        'history': <Object?>[],
      }),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('You got it!'), findsOneWidget);
    expect(find.text('Ana +7'), findsNothing); // It's "You +7" for Ana.
    expect(find.text('You +7'), findsOneWidget);
    // Tied on 20: both rows show the crown for first place.
    expect(find.text('👑'), findsNWidgets(2));
  });

  group('mid-game joiners', () {
    Map<String, Object?> drawing() => {
          'phase': 'drawing',
          'players': ['p1', 'p2', 'p3'],
          'turnsEach': 3,
          'round': 2,
          'drawer': 'p2',
          'drawCounts': {'p1': 1, 'p2': 1},
          'scores': {'p1': 10, 'p2': 3, 'p3': 0},
          'strokes': <Object?>[],
          'guesses': <Object?>[],
          'lateJoiners': ['p3'],
        };

    testWidgets('the host is offered a restart', (tester) async {
      final client = _client(drawing());
      await _pumpAtPhoneSize(tester, client);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Ben joined mid-game'), findsOneWidget);
      expect(find.text('Restart'), findsOneWidget);
      expect(find.text('Keep playing'), findsOneWidget);
    });

    testWidgets('other players are not', (tester) async {
      final client = _client(drawing())..playerId = 'p3';
      await _pumpAtPhoneSize(tester, client);
      expect(find.textContaining('joined mid-game'), findsNothing);
    });

    testWidgets('the host can open "Remove" on a player', (tester) async {
      final client = _client(drawing());
      await _pumpAtPhoneSize(tester, client);
      // Cal's chip in the score strip (p2, the drawer, shows a brush).
      // The timer ring never stops animating, so instead of waiting for
      // everything to settle, step through the menu's animations.
      Future<void> animate() async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await tester.tap(find.byTooltip('Cal: options'));
      await animate();
      expect(find.text('Remove Cal'), findsOneWidget);
      await tester.tap(find.text('Remove Cal'));
      await animate(); // The menu closes, then the dialog opens.
      expect(find.text('Remove Cal?'), findsOneWidget);
    });
  });
}
