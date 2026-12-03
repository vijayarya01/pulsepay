import 'package:flutter_test/flutter_test.dart';
import 'package:my_pulse/main.dart';

void main() {
  testWidgets('MyPulse renders privacy consent gate on launch',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MyPulseApp());
    await tester.pumpAndSettle();

    expect(find.text('MyPulse'), findsOneWidget);
    expect(find.text('Accept & Continue'), findsOneWidget);
  });
}
