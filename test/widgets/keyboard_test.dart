import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/app_harness.dart';

// Closing the keyboard: tap outside a field (all platforms) and the "Done"
// bar above the keyboard (iOS only).

Future<void> _focusAddPerson(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(TextField, 'Add person'));
  tester.view.viewInsets = const FakeViewPadding(bottom: 300);
  addTearDown(tester.view.resetViewInsets);
  await tester.pumpAndSettle();
  expect(tester.testTextInput.isVisible, isTrue);
}

void main() {
  testWidgets('tapping outside a text field closes the keyboard', (
    tester,
  ) async {
    await pumpApp(tester);
    await _focusAddPerson(tester);

    await tester.tap(find.byType(AppBar));
    await tester.pumpAndSettle();

    expect(tester.testTextInput.isVisible, isFalse);
    expect(
      FocusManager.instance.primaryFocus?.context?.widget,
      isNot(isA<EditableText>()),
    );
  });

  testWidgets('tapping a button with the keyboard open still works', (
    tester,
  ) async {
    await pumpApp(tester);
    await addPerson(tester, 'A');
    await addPrice(tester, 'id1', '1');
    await _focusAddPerson(tester);

    await tester.tap(find.text('Results'));
    await tester.pumpAndSettle();

    // Switched to the Results tab (the editor's field is gone).
    expect(find.widgetWithText(TextField, 'Add person'), findsNothing);
  });

  testWidgets('no Done bar on Android', (tester) async {
    await pumpApp(tester);
    await _focusAddPerson(tester);
    expect(find.widgetWithText(TextButton, 'Done'), findsNothing);
  });

  testWidgets('iOS shows a Done bar above the keyboard that closes it', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await pumpApp(tester);
      await _focusAddPerson(tester);

      final done = find.widgetWithText(TextButton, 'Done');
      expect(done, findsOneWidget);
      // Sits right on top of the keyboard.
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(
        tester
            .getRect(
              find.ancestor(of: done, matching: find.byType(Material)).first,
            )
            .bottom,
        screen.height - 300,
      );

      await tester.tap(done);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
      expect(done, findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
