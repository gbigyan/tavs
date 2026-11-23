import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tavs/main.dart';

void main() {
  testWidgets(
      'home screen shows the game picker once there is no game to '
      'rejoin', (tester) async {
    SharedPreferences.setMockInitialValues({}); // No saved seat.
    await tester.pumpWidget(const TavsApp());
    // The form stays hidden while checking for a game to rejoin.
    expect(find.text('Rejoining your game…'), findsOneWidget);

    // The backdrop never stops drifting, so wait a set time.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull); // Nothing overflows.
    expect(find.text('Tavs'), findsOneWidget);
    expect(find.text('Who Is It?'), findsOneWidget);
    expect(find.text('Join'), findsOneWidget);
    expect(find.text('Got a room code?'), findsOneWidget);
    expect(find.text('Sketch It'), findsOneWidget);
  });
}
