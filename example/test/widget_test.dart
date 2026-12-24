import 'package:example/main.dart';
import 'package:flavor_guard/flavor_guard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the server', (tester) async {
    FlavorGuard.setForTesting(
      baseUrl: 'https://test.example.com',
      images: {'logo': 'assets/staging.png'},
      colors: {'primary': '#C77700'},
      values: {'ANALYTICS_ID': 'test'},
    );
    await tester.pumpWidget(const MyApp());
    expect(find.text('https://test.example.com'), findsOneWidget);
  });
}
