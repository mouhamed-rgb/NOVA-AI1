import 'package:flutter_test/flutter_test.dart';
import 'package:nova_ai/main.dart';

void main() {
  testWidgets('NOVA AI home screen renders', (tester) async {
    await tester.pumpWidget(const NovaApp());
    expect(find.text('NOVA AI'), findsOneWidget);
    expect(find.text('مرحباً بك في NOVA AI'), findsOneWidget);
  });
}
