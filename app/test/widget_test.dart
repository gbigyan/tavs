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

    await tester.pumpAndSettle();
    expect(find.text('Tavs'), findsOneWidget);
    expect(find.text('Who Is It?'), findsOneWidget);
    expect(find.text('Join room'), findsOneWidget);
  });
}
