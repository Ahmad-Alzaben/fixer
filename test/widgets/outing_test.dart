import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/outing/domain/outing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/app_harness.dart';

Money jod(String s) => Money.parse(s, Currency.jod);

Bill bill(
  String id,
  String total,
  String? payer, {
  String? outing = 'out',
  int hour = 12,
}) => Bill(
  id: id,
  title: id,
  currency: Currency.jod,
  createdAt: DateTime(2026, 11, 27, hour),
  outingId: outing,
  paidBy: payer == null ? null : '$id-$payer',
  people: [
    for (final n in ['Ahmad', 'Omar', 'Sara'])
      Person(
        id: '$id-$n',
        name: n,
        memberId: n,
        isMe: n == 'Ahmad',
        phone: n == 'Omar' ? '0791234567' : null,
      ),
  ],
  sharedItems: [
    SharedItem(
      id: '$id-i',
      price: jod(total),
      shares: {'$id-Ahmad': 1, '$id-Omar': 1, '$id-Sara': 1},
    ),
  ],
);

Future<Harness> friday(List<Bill> bills) async {
  final h = Harness();
  await h.outings.save(
    Outing(id: 'out', title: 'Friday', createdAt: DateTime(2026, 11, 27)),
  );
  for (final b in bills) {
    await h.bills.save(b);
  }
  return h;
}

Future<void> openHistory(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('History'),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder payer(String name) => find.widgetWithText(ChoiceChip, name);

void main() {
  testWidgets('dinner and coffee, from the first bill to all settled', (
    tester,
  ) async {
    final h = await pumpApp(tester);

    // Dinner: 10.000 each, paid by Ahmad.
    for (final n in ['Ahmad', 'Omar', 'Sara']) {
      await addPerson(tester, n); // id1, id2, id3
    }
    for (final id in ['id1', 'id2', 'id3']) {
      await addPrice(tester, id, '10');
    }
    await scrollTo(tester, find.text('Add to outing'));
    await tapOn(tester, find.text('Add to outing'));
    await tester.enterText(
      find.widgetWithText(TextField, 'New outing'),
      'Friday',
    );
    await tapOn(tester, find.text('Start new outing'));
    expect(find.text('Friday'), findsOneWidget);
    await tapOn(tester, payer('Ahmad'));

    // Coffee: the same people are there; 4.000 each, paid by Omar.
    await tapOn(tester, find.text('Open outing'));
    expect(find.text('Omar pays Ahmad'), findsOneWidget);
    await tapOn(tester, find.text('Add bill'));
    expect(find.text('FIXER'), findsOneWidget);
    expect(find.text('30.000 JOD'), findsNothing);
    final coffee = [
      for (final f in tester.widgetList<ChoiceChip>(find.byType(ChoiceChip)))
        (f.label as Text).data,
    ];
    expect(coffee, ['Ahmad', 'Omar', 'Sara']);
    await tapOn(tester, payer('Omar'));
    final fields = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Add price',
      skipOffstage: false,
    );
    final keys = [
      for (final w in tester.widgetList(fields)) (w.key! as ValueKey).value,
    ];
    for (final key in keys) {
      await addPrice(tester, '$key'.replaceFirst('price-', ''), '4');
    }
    expect(h.bills.saved, hasLength(2));

    // Settle up: 2 payments, not 4.
    await scrollTo(tester, find.text('Open outing'));
    await tapOn(tester, find.text('Open outing'));
    expect(find.text('Omar pays Ahmad'), findsOneWidget);
    expect(find.text('2.000 JOD'), findsOneWidget);
    expect(find.text('Sara pays Ahmad'), findsOneWidget);
    expect(find.text('14.000 JOD'), findsOneWidget);

    await tapOn(tester, find.text('Mark as paid').first);
    expect(find.text('Omar pays Ahmad'), findsNothing);
    expect(find.text('Omar paid Ahmad'), findsOneWidget);
    expect(find.text('Sara pays Ahmad'), findsOneWidget);
    await tapOn(tester, find.text('Mark as paid'));
    expect(find.text('All settled'), findsOneWidget);

    // Marked by mistake: take it back.
    await tapOn(tester, find.byTooltip('Sara has not paid Ahmad yet'));
    expect(find.text('Sara pays Ahmad'), findsOneWidget);
  });

  testWidgets('History shows one row for the outing, not its bills', (
    tester,
  ) async {
    final h = await friday([
      bill('Dinner', '30', 'Ahmad'),
      bill('Coffee', '12', 'Omar', hour: 15),
      bill('Lunch', '3', null, outing: null),
    ]);
    await pumpApp(tester, harness: h);
    await openHistory(tester);
    expect(find.text('Friday'), findsOneWidget);
    expect(find.text('27 Nov · 2 bills · 2 payments left'), findsOneWidget);
    expect(find.text('42.000 JOD'), findsOneWidget);
    expect(find.text('Dinner'), findsNothing);
    expect(find.text('Lunch'), findsOneWidget);

    // Searching for one of its bills finds the outing.
    await tester.enterText(find.widgetWithText(TextField, 'Search'), 'coff');
    await tester.pumpAndSettle();
    expect(find.text('Friday'), findsOneWidget);
    expect(find.text('Lunch'), findsNothing);
  });

  testWidgets('removing an outing keeps its bills; Undo brings it back', (
    tester,
  ) async {
    final h = await friday([bill('Dinner', '30', 'Ahmad')]);
    await pumpApp(tester, harness: h);
    await openHistory(tester);
    await tapOn(tester, find.text('Friday'));
    await tapOn(tester, find.byTooltip('Options for Friday'));
    await tapOn(tester, find.text('Remove outing, keep bills'));
    expect(find.text('Friday'), findsNothing);
    expect(find.text('Dinner'), findsOneWidget);

    await tapOn(tester, find.text('Undo'));
    expect(find.text('Friday'), findsOneWidget);
    expect(find.text('Dinner'), findsNothing);
  });

  testWidgets('a bill without a payer is asked for, then counted', (
    tester,
  ) async {
    final h = await friday([
      bill('Dinner', '30', 'Ahmad'),
      bill('Coffee', '12', null, hour: 15),
    ]);
    await pumpApp(tester, harness: h);
    await openHistory(tester);
    expect(find.textContaining('1 bill has no payer'), findsOneWidget);
    await tapOn(tester, find.text('Friday'));
    expect(find.text('10.000 JOD'), findsNWidgets(2));

    await tapOn(tester, find.text('Who paid Coffee?'));
    await tapOn(tester, payer('Omar'));
    await tapOn(tester, find.text('Open outing'));
    expect(find.text('Who paid Coffee?'), findsNothing);
    expect(find.text('2.000 JOD'), findsOneWidget);
  });

  testWidgets('message one friend on WhatsApp; share the whole result', (
    tester,
  ) async {
    final h = await friday([
      bill('Dinner', '30', 'Ahmad'),
      bill('Coffee', '12', 'Omar', hour: 15),
    ]);
    await pumpApp(tester, harness: h);
    await openHistory(tester);
    await tapOn(tester, find.text('Friday'));
    await tapOn(tester, find.text('Message Omar'));
    await tapOn(tester, find.text('WhatsApp'));
    expect(h.launcher.opened.single.path, '/962791234567');
    expect(
      h.launcher.opened.single.queryParameters['text'],
      startsWith('Hi Omar, please pay me 2.000 JOD for Friday.'),
    );

    await tapOn(tester, find.text('Copy'));
    expect(h.share.copied.single, contains('Sara pays Ahmad 14.000 JOD'));
  });

  testWidgets('take a bill out of an outing: no payer row any more', (
    tester,
  ) async {
    final h = await friday([bill('Dinner', '30', 'Ahmad')]);
    await pumpApp(tester, harness: h);
    await openHistory(tester);
    await tapOn(tester, find.text('Friday'));
    await tapOn(tester, find.text('Dinner'));
    await tapOn(tester, find.byTooltip('Take bill out of Friday'));
    expect(find.text('PAID BY'), findsNothing);
    expect(find.text('Add to outing'), findsOneWidget);
    expect(h.bills.saved['Dinner']!.outingId, isNull);
  });

  testWidgets('a bill joins a recent outing with its friends recognised', (
    tester,
  ) async {
    final h = await friday([bill('Dinner', '30', 'Ahmad')]);
    await pumpApp(tester, harness: h);
    await addPerson(tester, 'omar'); // id1
    await addPrice(tester, 'id1', '5');
    await tapOn(tester, find.text('Add to outing'));
    await tapOn(tester, find.text('Friday'));
    expect(h.bills.saved['id0']!.people.single.memberKey, 'Omar');
  });

  testWidgets('the outing screen fits a small phone with large text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final h = await friday([
      bill('Dinner', '99999.999', 'Ahmad'),
      bill('Coffee', '12', null, hour: 15),
    ]);
    await pumpApp(tester, harness: h, size: const Size(320, 640));
    await openHistory(tester);
    await tapOn(tester, find.text('Friday'));
    await scrollTo(tester, find.text('How it adds up'.toUpperCase()));
    await scrollTo(tester, find.text('Omar pays Ahmad'));
    await tapOn(tester, find.text('Mark as paid').first);
    await scrollTo(tester, find.text('Who paid Coffee?'));
    await tapOn(tester, find.text('Who paid Coffee?'));
    expect(payer('Omar'), findsOneWidget);
    // Any overflow would have failed the test by now.
  });
}
