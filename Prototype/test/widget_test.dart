import 'package:flutter_test/flutter_test.dart';
import 'package:van_vgreen/main.dart';

void main() {
  testWidgets('offline build shows demo sign-in and reset button', (
    tester,
  ) async {
    await tester.pumpWidget(const VGreenApp());
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('VAN-VGreen'), findsOneWidget);
    expect(find.text('Reset demo data'), findsOneWidget);
  });
}
