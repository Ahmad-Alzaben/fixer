import 'package:fixer/features/bill/application/bill_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/app_harness.dart';

void main() {
  Future<void> openAddSharedItem(WidgetTester tester) async {
    final button = find.byKey(const ValueKey('add-shared-item'));
    await scrollTo(tester, button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('a shared item is split equally between everyone by default', (
    tester,
  ) async {
    await pumpApp(tester);
    await addPerson(tester, 'A');
    await addPerson(tester, 'B');
    await addPerson(tester, 'C');
    await openAddSharedItem(tester);

    await tester.enterText(
      find.byKey(const ValueKey('shared-description')),
      'Mezze',
    );
    await tester.enterText(find.byKey(const ValueKey('shared-price')), '1');
    await tester.pumpAndSettle();
    // Live preview: leftover fil to the person listed first.
    expect(find.text('0.334'), findsOneWidget);
    expect(find.text('0.333'), findsNWidgets(2));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
    final calc = container.read(billCalculationProvider);
    expect(calc.shares.map((s) => s.subtotal.toDecimalString()), [
      '0.334',
      '0.333',
      '0.333',
    ]);
    expect(find.text('1.000 JOD'), findsWidgets); // card total + total bar
    expect(find.text('Mezze (shared by 3)'), findsNWidgets(3));
  });

  testWidgets('uneven parts and unticked people', (tester) async {
    await pumpApp(tester);
    await addPerson(tester, 'A');
    await addPerson(tester, 'B');
    await addPerson(tester, 'C');
    await openAddSharedItem(tester);

    await tester.enterText(find.byKey(const ValueKey('shared-price')), '1.75');
    await tester.tap(find.byKey(const ValueKey('sharer-id3'))); // untick C
    await tester.tap(find.byKey(const ValueKey('shared-uneven')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const ValueKey('more-id1')));
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
    final bill = container.read(billEditorProvider);
    expect(bill.sharedItems.single.shares, {'id1': 4, 'id2': 1});
    final calc = container.read(billCalculationProvider);
    expect(calc.shares.map((s) => s.subtotal.toDecimalString()), [
      '1.400',
      '0.350',
      '0.000',
    ]);
    expect(find.text('A ×4, B ×1'), findsOneWidget);
  });

  testWidgets('saving needs a price and at least one person', (tester) async {
    await pumpApp(tester);
    await addPerson(tester, 'A');
    await openAddSharedItem(tester);
    await tester.tap(find.byKey(const ValueKey('sharer-id1')));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Not a valid price'), findsOneWidget);
    expect(find.text('Pick at least one person'), findsOneWidget);
  });

  testWidgets('tapping a shared item edits it; Delete removes it', (
    tester,
  ) async {
    await pumpApp(tester);
    await addPerson(tester, 'A');
    await addPerson(tester, 'B');
    await openAddSharedItem(tester);
    await tester.enterText(find.byKey(const ValueKey('shared-price')), '2');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final row = find.text('A, B');
    await scrollTo(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Edit shared item'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('shared-price')), '3');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('3.000 JOD'), findsWidgets);

    await scrollTo(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('A, B'), findsNothing);
  });
}
