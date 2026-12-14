import 'package:fixer/features/bill/application/bill_editor.dart';
import 'package:fixer/features/scan/domain/receipt_parser.dart';
import 'package:fixer/features/scan/presentation/scan_review_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/app_harness.dart';

/// OCR output for a small restaurant receipt, one row per entry.
List<OcrLine> receiptRows(List<List<String>> rows) => [
  for (final (r, row) in rows.indexed)
    for (final (c, text) in row.indexed)
      OcrLine(
        text: text,
        left: 20.0 + c * 200,
        right: 170.0 + c * 200,
        top: 100.0 + r * 40,
        bottom: 130.0 + r * 40,
      ),
];

final chili = receiptRows([
  ['1', 'Combo #5', 'JOD 6.018'],
  ['1', 'Combo #9', 'JOD 6.018'],
  ['JOD 1.388'],
  ['Subtotal', 'JOD 13.424'],
  ['Service Fee', 'JOD 0.508'],
  ['Total', 'JOD 15.000'],
]);

void main() {
  setUp(() => WidgetController.hitTestWarningShouldBeFatal = true);
  tearDown(() => WidgetController.hitTestWarningShouldBeFatal = false);

  /// Scrolls the review list to [key] and taps it.
  Future<void> tapKey(WidgetTester tester, String key) async {
    final target = find.byKey(ValueKey(key));
    await tester.scrollUntilVisible(
      target,
      100,
      scrollable: find
          .descendant(
            of: find.byType(ScanReviewScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> scan(WidgetTester tester, {bool camera = true}) async {
    await tester.tap(find.byTooltip('Scan receipt'));
    await tester.pumpAndSettle();
    if (find.text('Take a photo').evaluate().isNotEmpty) {
      await tester.tap(
        find.text(camera ? 'Take a photo' : 'Choose from gallery'),
      );
      await tester.pumpAndSettle();
    }
  }

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

  testWidgets('scanning needs people on the bill first', (tester) async {
    final h = await pumpApp(tester);
    await scan(tester);
    expect(
      find.text('Add the people first, then scan the receipt'),
      findsOneWidget,
    );
    expect(h.scanner.sources, isEmpty);
  });

  testWidgets('scan, review, assign, add: items, shared line, service fee', (
    tester,
  ) async {
    final h = await pumpApp(tester);
    h.scanner.next = chili;
    await addPerson(tester, 'A');
    await addPerson(tester, 'B');
    await scan(tester, camera: false);
    expect(h.scanner.sources.single.name, 'gallery');

    expect(find.text('Check receipt'), findsOneWidget);
    expect(find.text('Lines: 13.424 JOD'), findsOneWidget);
    expect(find.text('Receipt subtotal: 13.424 JOD'), findsOneWidget);

    // Nothing assigned yet: every line asks who had it.
    await tester.tap(find.text('Add to bill'));
    await tester.pumpAndSettle();
    expect(find.text('Who had this?'), findsNWidgets(3));

    // Fix a misread price: the sum no longer matches the receipt.
    await tester.enterText(find.byKey(const ValueKey('scan-price-1')), '6.1');
    await tester.pumpAndSettle();
    expect(
      find.text('Receipt subtotal: 13.424 JOD (check the lines)'),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(const ValueKey('scan-price-1')), '6.018');
    await tester.enterText(
      find.byKey(const ValueKey('scan-description-2')),
      'Fries',
    );

    await tapKey(tester, 'scan-person-0-id1');
    await tapKey(tester, 'scan-person-1-id2');
    await tapKey(tester, 'scan-everyone-2');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to bill'));
    await tester.pumpAndSettle();

    expect(find.text('Added 3 lines to the bill'), findsOneWidget);
    final bill = containerOf(tester).read(billEditorProvider);
    expect(bill.people[0].items.single.description, 'Combo #5');
    expect(bill.people[1].items.single.description, 'Combo #9');
    expect(bill.sharedItems.single.description, 'Fries');
    expect(bill.sharedItems.single.shares, {'id1': 1, 'id2': 1});
    expect(bill.serviceFee.toDecimalString(), '0.508');
    final calc = containerOf(tester).read(billCalculationProvider);
    expect(calc.total.toDecimalString(), '13.932');
  });

  testWidgets('the scanned service fee can be left out; lines removed', (
    tester,
  ) async {
    final h = await pumpApp(tester);
    h.scanner.next = chili;
    await addPerson(tester, 'A');
    await scan(tester);

    await tapKey(tester, 'scan-remove-2');
    await tester.pumpAndSettle();
    await tapKey(tester, 'scan-everyone-0');
    await tapKey(tester, 'scan-everyone-1');
    await tapKey(tester, 'scan-service-fee');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to bill'));
    await tester.pumpAndSettle();

    final bill = containerOf(tester).read(billEditorProvider);
    // With one person on the bill, "Everyone" is just that person.
    expect(bill.people.single.items.length, 2);
    expect(bill.sharedItems, isEmpty);
    expect(bill.serviceFee.isZero, isTrue);
  });

  testWidgets('bug: a scanned service fee fills the open fee field and can '
      'be changed there', (tester) async {
    final h = await pumpApp(tester);
    h.scanner.next = chili;
    await addPerson(tester, 'A');
    // The fees card is open (and empty) before scanning.
    await setAdjustment(tester, 'Service fee', '');
    final field = find.widgetWithText(TextField, 'Service fee');
    expect(tester.widget<TextField>(field).controller!.text, '');

    await scan(tester);
    await tapKey(tester, 'scan-everyone-0');
    await tapKey(tester, 'scan-everyone-1');
    await tapKey(tester, 'scan-everyone-2');
    await tester.tap(find.text('Add to bill'));
    await tester.pumpAndSettle();

    await scrollTo(tester, field);
    expect(tester.widget<TextField>(field).controller!.text, '0.508');

    await tester.enterText(field, '.6');
    await tester.pumpAndSettle();
    final bill = containerOf(tester).read(billEditorProvider);
    expect(bill.serviceFee.toDecimalString(), '0.600');
    expect(tester.widget<TextField>(field).controller!.text, '.6');
  });

  testWidgets('a photo with no prices, a failure, or a cancel', (tester) async {
    final h = await pumpApp(tester);
    await addPerson(tester, 'A');

    h.scanner.next = receiptRows([
      ['Thank you'],
    ]);
    await scan(tester);
    expect(
      find.text('No prices found. Try a sharper, straighter photo.'),
      findsOneWidget,
    );

    h.scanner.fail = true;
    await scan(tester);
    expect(find.text("Couldn't read the photo. Try again."), findsOneWidget);

    h.scanner
      ..fail = false
      ..next = null;
    await scan(tester);
    expect(find.text('Check receipt'), findsNothing);
  });

  testWidgets('delivery app order: discount offered, total checked after '
      'fees and discount', (tester) async {
    final h = await pumpApp(tester);
    h.scanner.next = receiptRows([
      ['Calzone', 'JOD 3.00'],
      [],
      ['Eggs', 'JOD 4.10'],
      [],
      ['Service fee', 'JOD 0.70'],
      ['Promocode: X', '- JOD 2.13'],
      ['Delivery fee', 'FREE'],
      ['Total', 'JOD 5.67'],
    ]);
    await addPerson(tester, 'A');
    await scan(tester);

    expect(find.text('Lines: 7.100 JOD'), findsOneWidget);
    expect(find.text('With fees & discount: 5.670 JOD'), findsOneWidget);
    expect(find.text('Receipt total: 5.670 JOD'), findsOneWidget);
    expect(find.byKey(const ValueKey('scan-delivery-fee')), findsNothing);

    // Leaving the discount out no longer matches the receipt.
    await tapKey(tester, 'scan-discount');
    expect(
      find.text('Receipt total: 5.670 JOD (check the lines)'),
      findsOneWidget,
    );
    await tapKey(tester, 'scan-discount');

    await tapKey(tester, 'scan-everyone-0');
    await tapKey(tester, 'scan-everyone-1');
    await tester.tap(find.text('Add to bill'));
    await tester.pumpAndSettle();

    final bill = containerOf(tester).read(billEditorProvider);
    expect(bill.serviceFee.toDecimalString(), '0.700');
    expect(bill.discount.toDecimalString(), '2.130');
    expect(bill.deliveryFee.isZero, isTrue);
    expect(
      containerOf(tester).read(billCalculationProvider).total.toDecimalString(),
      '5.670',
    );
  });
}
