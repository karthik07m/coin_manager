import 'package:coin_manager/widgets/calculator_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'a physical keyboard drives the keypad, but not from a text field',
      (tester) async {
    final typed = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          const TextField(),
          KeypadKeyboard(
            onKey: typed.add,
            onBackspace: () => typed.add('back'),
            onEnter: () => typed.add('enter'),
            child: const SizedBox(),
          ),
        ]),
      ),
    ));

    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(typed, ['4', '÷', 'back', 'enter']);

    // Typing "50" in a note must not change the amount.
    typed.clear();
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(typed, isEmpty);
  });
}
