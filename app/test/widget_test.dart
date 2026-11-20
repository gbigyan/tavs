import 'package:flutter_test/flutter_test.dart';
import 'package:tavs/main.dart';

void main() {
  testWidgets('home screen shows join controls', (tester) async {
    await tester.pumpWidget(const TavsApp());
    expect(find.text('Tavs'), findsOneWidget);
    expect(find.text('Join room'), findsOneWidget);
  });
}
