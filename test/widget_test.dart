
import 'package:flutter_test/flutter_test.dart';
import 'package:veygo_ride/main.dart';

void main() {
  testWidgets('Veygo Ride app launches successfully',
      (WidgetTester tester) async {
    await tester.pumpWidget(const VeygoApp());

    expect(find.byType(VeygoApp), findsOneWidget);
  });
}
