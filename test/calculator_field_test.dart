import 'package:coin_manager/widgets/calculator_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Computer, the reported browser window, phone, small phone.
  for (final size in const [
    Size(1440, 900),
    Size(1000, 780),
    Size(1024, 640),
    Size(390, 844),
    Size(320, 568),
  ]) {
    testWidgets('Done is on screen and works at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final amount = TextEditingController();
      addTearDown(amount.dispose);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: CalculatorTextFormField(controller: amount))));
      await tester.tap(find.byType(CalculatorTextFormField));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5'));
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.byType(ElevatedButton)).bottom,
          lessThanOrEqualTo(size.height));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(amount.text, '5');
    });
  }

  testWidgets('a very short window scrolls to Done', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final amount = TextEditingController();
    addTearDown(amount.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: CalculatorTextFormField(controller: amount))));
    await tester.tap(find.byType(CalculatorTextFormField));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Done'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Enter Amount'), findsNothing);
  });
}
