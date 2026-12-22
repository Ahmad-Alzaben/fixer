import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/outing/domain/outing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/app_harness.dart';

// Phase 4: Flutter's built-in accessibility guidelines on every main screen,
// and very large text on a small phone.

Money jod(String s) => Money.parse(s, Currency.jod);

Harness seededHarness() {
  final h = Harness();
  h.bills.save(
    Bill(
      id: 'b1',
      title: 'Dinner at a restaurant with a rather long name',
      currency: Currency.jod,
      createdAt: DateTime(2026, 11, 20),
      tagIds: const {'tag-food'},
      serviceFee: jod('1.5'),
      people: [
        Person(
          id: 'p1',
          name: 'Ahmad',
          isMe: true,
          items: [BillItem(id: 'i1', price: jod('12.345'))],
        ),
        Person(
          id: 'p2',
          name: 'Bartholomew Maximilian Longname-Example',
          items: [BillItem(id: 'i2', price: jod('99999.999'))],
        ),
      ],
    ),
  );
  seedOuting(h);
  return h;
}

/// An outing with a payment to make, one made and a bill without a payer.
void seedOuting(Harness h) {
  const long = 'Bartholomew Maximilian Longname-Example';
  Bill bill(String id, String total, {String? paidBy, required int hour}) =>
      Bill(
        id: id,
        title: '$id with a rather long name as well',
        currency: Currency.jod,
        createdAt: DateTime(2026, 11, 21, hour),
        outingId: 'out',
        paidBy: paidBy,
        people: [
          Person(id: '$id-a', name: 'Ahmad', memberId: 'a', isMe: true),
          Person(id: '$id-b', name: long, memberId: 'b'),
          Person(id: '$id-c', name: 'Sara', memberId: 'c'),
        ],
        sharedItems: [
          SharedItem(
            id: '$id-i',
            price: jod(total),
            shares: {'$id-a': 1, '$id-b': 1, '$id-c': 1},
          ),
        ],
      );
  h.bills.save(bill('Lunch', '99999.999', paidBy: 'Lunch-b', hour: 13));
  h.bills.save(bill('Coffee', '12', hour: 15));
  h.outings.save(
    Outing(
      id: 'out',
      title: 'Weekend in Aqaba with everyone',
      createdAt: DateTime(2026, 11, 21),
    ),
  );
  h.outings.addPayment(
    'out',
    OutingPayment(
      id: 'pay',
      from: 'c',
      fromName: 'Sara',
      to: 'b',
      toName: long,
      amount: jod('33333.333'),
      paidAt: DateTime(2026, 11, 22),
    ),
  );
}

Future<void> openOuting(WidgetTester tester) async {
  await openTab(tester, 'History');
  await scrollTo(tester, find.text('Weekend in Aqaba with everyone'));
  await tester.tap(find.text('Weekend in Aqaba with everyone'));
  await tester.pumpAndSettle();
}

/// Puts a bill with people, prices and fees into the editor.
Future<void> fillEditor(WidgetTester tester) async {
  await addPerson(tester, 'Ahmad');
  await addPerson(tester, 'Bartholomew Maximilian Longname-Example');
  await addPrice(tester, 'id1', '12.345');
  await addPrice(tester, 'id2', '99999.999');
  await setAdjustment(tester, 'Service fee', '1.5');
  await setAdjustment(tester, 'Discount', '0.25');
}

Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  await tester.pumpAndSettle();
}

/// Each screen reachable in the app, opened from a fresh start.
final screens = <String, Future<void> Function(WidgetTester)>{
  'Split (filled)': (t) async {
    await fillEditor(t);
    // Back up to the first person card (we end near the fees, below it).
    await t.scrollUntilVisible(
      find.text('Ahmad'),
      -150,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
  },
  'Results': (t) async {
    await fillEditor(t);
    await t.tap(find.text('Results'));
    await t.pumpAndSettle();
  },
  'History': (t) => openTab(t, 'History'),
  'Outing (top)': openOuting,
  'Outing (bottom)': (t) async {
    await openOuting(t);
    await scrollTo(t, find.text('HOW IT ADDS UP'));
  },
  'Split (in an outing)': (t) async {
    await openOuting(t);
    await t.tap(find.textContaining('Who paid Coffee'));
    await t.pumpAndSettle();
  },
  'Reports': (t) => openTab(t, 'Reports'),
  'Settings': (t) => openTab(t, 'Settings'),
  'Templates': (t) async {
    await openTab(t, 'Settings');
    await scrollTo(t, find.text('Message templates'));
    await t.tap(find.text('Message templates'));
    await t.pumpAndSettle();
  },
};

void main() {
  for (final MapEntry(key: name, value: open) in screens.entries) {
    group(name, () {
      testWidgets('meets tap-target, label and contrast guidelines', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await pumpApp(tester, harness: seededHarness());
        await open(tester);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        semantics.dispose();
      });

      testWidgets('200% text on a 320dp phone does not overflow', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpApp(
          tester,
          size: const Size(320, 640),
          harness: seededHarness(),
        );
        await open(tester);
        expect(tester.takeException(), isNull);
      });
    });
  }
}
