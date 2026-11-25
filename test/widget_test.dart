import 'package:flutter_test/flutter_test.dart';
import 'package:tarumt_portal_1/main.dart';

void main() {
  testWidgets('Portal initial login screen smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const TarumtPortalApp());
    await tester.pumpAndSettle();

    // Verify login screen elements render
    expect(find.text('TARUMT'), findsOneWidget);
    expect(find.text('STUDENT & STAFF PORTAL'), findsOneWidget);
    expect(find.text('Student'), findsOneWidget);
    expect(find.text('Staff'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
  });
}
