import 'dart:math';

import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/outing/domain/outing.dart';
import 'package:fixer/features/outing/domain/settle_up.dart';
import 'package:flutter_test/flutter_test.dart';

Money jod(String s) => Money.parse(s, Currency.jod);

/// A bill with one amount split equally between [names]. A person's id is
/// `<bill>-<name>`; the same name is the same outing member.
Bill equalBill(
  String id,
  String total,
  List<String> names, {
  String? paidBy,
  int hour = 12,
  Currency currency = Currency.jod,
}) => Bill(
  id: id,
  title: id,
  currency: currency,
  createdAt: DateTime(2026, 12, 22, hour),
  outingId: 'out',
  paidBy: paidBy == null ? null : '$id-$paidBy',
  people: [for (final n in names) Person(id: '$id-$n', name: n, memberId: n)],
  sharedItems: [
    SharedItem(
      id: '$id-s',
      price: Money.parse(total, currency),
      shares: {for (final n in names) '$id-$n': 1},
    ),
  ],
);

Outing outing([List<OutingPayment> payments = const []]) => Outing(
  id: 'out',
  title: 'Friday',
  createdAt: DateTime(2026, 12, 22),
  payments: payments,
);

OutingPayment pay(Transfer t, int n) => OutingPayment(
  id: 'p$n',
  from: t.from,
  fromName: t.from,
  to: t.to,
  toName: t.to,
  amount: t.amount,
  paidAt: DateTime(2026, 12, 23, 0, n),
);

List<String> texts(Iterable<Transfer> transfers) => [
  for (final t in transfers) '${t.from}>${t.to} ${t.amount}',
];

/// What is still owed once [transfers] are made: must be all zero.
Map<String, int> after(
  Map<String, int> balances,
  Iterable<Transfer> transfers,
) {
  final left = {...balances};
  for (final t in transfers) {
    left[t.from] = left[t.from]! + t.amount.minorUnits;
    left[t.to] = left[t.to]! - t.amount.minorUnits;
  }
  return left;
}

void main() {
  const all = ['Ahmad', 'Omar', 'Sara'];

  group('planTransfers', () {
    List<String> plan(Map<String, int> balances) =>
        texts(planTransfers(balances, Currency.jod));

    test('nothing owed, nothing to pay', () {
      expect(plan({}), isEmpty);
      expect(plan({'a': 0, 'b': 0}), isEmpty);
    });

    test('exact matches are paired, so fewer payments are needed', () {
      // Going down the list would need 3 payments; 2 are enough.
      expect(plan({'a': 5000, 'b': 3000, 'c': -3000, 'd': -5000}), [
        'c>b 3.000 JOD',
        'd>a 5.000 JOD',
      ]);
    });

    test('balances that do not add up to zero are refused', () {
      expect(() => plan({'a': 1}), throwsArgumentError);
    });

    test('random balances: settled exactly, at most n - 1 payments', () {
      final random = Random(7);
      for (var run = 0; run < 1500; run++) {
        final n = 2 + random.nextInt(run % 50 == 0 ? 18 : 7);
        final values = [
          for (var i = 0; i < n - 1; i++) random.nextInt(20001) - 10000,
        ];
        values.add(-values.fold(0, (a, b) => a + b));
        final balances = {for (final (i, v) in values.indexed) 'm$i': v};
        final transfers = planTransfers(balances, Currency.jod);
        expect(after(balances, transfers).values, everyElement(0));
        expect(transfers.length, lessThan(n));
        expect(transfers.every((t) => t.amount.minorUnits > 0), isTrue);
        expect(transfers.every((t) => t.from != t.to), isTrue);
      }
    });

    test('never more payments than the best grouping allows', () {
      // Brute force on small groups: n - (most zero-sum groups).
      int mostGroups(List<int> v) {
        if (v.isEmpty) return 0;
        var best = 0;
        for (var mask = 1; mask < 1 << v.length; mask += 2) {
          // Groups holding the first person.
          final inside = [
            for (var i = 0; i < v.length; i++)
              if (mask >> i & 1 == 1) v[i],
          ];
          if (inside.fold(0, (a, b) => a + b) != 0) continue;
          final outside = [
            for (var i = 0; i < v.length; i++)
              if (mask >> i & 1 == 0) v[i],
          ];
          best = max(best, 1 + mostGroups(outside));
        }
        return best;
      }

      final random = Random(11);
      for (var run = 0; run < 400; run++) {
        final v = [for (var i = 0; i < 6; i++) random.nextInt(9) - 4];
        v.add(-v.fold(0, (a, b) => a + b));
        final owing = v.where((x) => x != 0).toList();
        final transfers = planTransfers({
          for (final (i, x) in v.indexed) 'm$i': x,
        }, Currency.jod);
        expect(
          transfers.length,
          owing.length - mostGroups(owing),
          reason: '$v',
        );
      }
    });
  });

  group('OutingSummary', () {
    test('dinner 30 by Ahmad, coffee 12 by Omar, three people', () {
      final summary = OutingSummary.of(outing(), [
        equalBill('dinner', '30', all, paidBy: 'Ahmad'),
        equalBill('coffee', '12', all, paidBy: 'Omar', hour: 15),
      ]);
      expect(texts(summary.toPay), [
        'Omar>Ahmad 2.000 JOD',
        'Sara>Ahmad 14.000 JOD',
      ]);
      expect(summary.totals, [jod('42')]);
      expect(summary.balances.map((b) => (b.member.name, b.paid, b.share)), [
        ('Ahmad', jod('30'), jod('14')),
        ('Omar', jod('12'), jod('14')),
        ('Sara', jod('0'), jod('14')),
      ]);
      expect(summary.isSettled, isFalse);
    });

    test('uneven fils still settle exactly', () {
      final summary = OutingSummary.of(outing(), [
        equalBill('a', '10', all, paidBy: 'Ahmad'),
        equalBill('b', '0.1', all, paidBy: 'Sara', hour: 15),
      ]);
      final owed = {
        for (final b in summary.balances)
          b.member.id: b.paid.minorUnits - b.share.minorUnits,
      };
      expect(owed.values.fold(0, (a, b) => a + b), 0);
      expect(after(owed, summary.toPay).values, everyElement(0));
    });

    test('a bill with fees and tax is owed by its final shares', () {
      final bill = equalBill('a', '9', all, paidBy: 'Omar').copyWith(
        serviceFee: jod('1'),
        splitMode: SplitMode.equal,
        taxMode: TaxMode.added,
        taxRate: 1600,
      );
      final summary = OutingSummary.of(outing(), [bill]);
      // 10.000 + 16% = 11.600, a third each: 3.867 / 3.867 / 3.866.
      expect(summary.totals, [jod('11.6')]);
      expect(
        summary.toPay.fold(0, (sum, t) => sum + t.amount.minorUnits),
        11600 - summary.balances[1].share.minorUnits,
      );
    });

    test('a bill without a payer is left out and reported', () {
      final summary = OutingSummary.of(outing(), [
        equalBill('dinner', '30', all, paidBy: 'Ahmad'),
        equalBill('coffee', '12', all, hour: 15),
      ]);
      expect(summary.withoutPayer.map((b) => b.id), ['coffee']);
      expect(texts(summary.toPay), [
        'Omar>Ahmad 10.000 JOD',
        'Sara>Ahmad 10.000 JOD',
      ]);
      expect(summary.isSettled, isFalse);
    });

    test('someone who missed a bill owes nothing for it', () {
      final summary = OutingSummary.of(outing(), [
        equalBill('dinner', '30', all, paidBy: 'Ahmad'),
        equalBill('coffee', '12', ['Ahmad', 'Omar'], paidBy: 'Omar', hour: 15),
      ]);
      expect(texts(summary.toPay), [
        'Omar>Ahmad 4.000 JOD',
        'Sara>Ahmad 10.000 JOD',
      ]);
    });

    test('each currency is settled on its own', () {
      final summary = OutingSummary.of(outing(), [
        equalBill('dinner', '30', all, paidBy: 'Ahmad'),
        equalBill(
          'taxi',
          '9',
          all,
          paidBy: 'Omar',
          hour: 15,
          currency: Currency.usd,
        ),
      ]);
      expect(texts(summary.toPay), [
        'Omar>Ahmad 10.000 JOD',
        'Sara>Ahmad 10.000 JOD',
        'Ahmad>Omar 3.00 USD',
        'Sara>Omar 3.00 USD',
      ]);
      expect(summary.totals, [jod('30'), Money.parse('9', Currency.usd)]);
    });

    test('an outing with no bills has nothing to settle', () {
      final summary = OutingSummary.of(outing(), []);
      expect(summary.toPay, isEmpty);
      expect(summary.isSettled, isFalse);
    });
  });

  group('payments marked as paid', () {
    final bills = [
      equalBill('dinner', '30', all, paidBy: 'Ahmad'),
      equalBill('coffee', '12', all, paidBy: 'Omar', hour: 15),
    ];

    test('are taken off what is left; all paid = settled', () {
      final plan = OutingSummary.of(outing(), bills).toPay;
      final one = OutingSummary.of(outing([pay(plan[1], 1)]), bills);
      expect(texts(one.toPay), ['Omar>Ahmad 2.000 JOD']);
      final both = OutingSummary.of(
        outing([pay(plan[1], 1), pay(plan[0], 2)]),
        bills,
      );
      expect(both.toPay, isEmpty);
      expect(both.isSettled, isTrue);
    });

    test('a bill added after a payment only asks for the difference', () {
      final plan = OutingSummary.of(outing(), bills).toPay;
      final summary = OutingSummary.of(
        outing([pay(plan[1], 1)]), // Sara has paid her 14
        [...bills, equalBill('dessert', '6', all, paidBy: 'Sara', hour: 18)],
      );
      // Sara: paid 6 + 14, share 16 -> gets 4 back. Omar: paid 12, share 16.
      expect(texts(summary.toPay), ['Omar>Sara 4.000 JOD']);
    });

    test('paid too much is paid back, also to someone no longer listed', () {
      final plan = OutingSummary.of(outing(), bills).toPay;
      final summary = OutingSummary.of(outing([pay(plan[1], 1)]), [
        equalBill('dinner', '30', ['Ahmad', 'Omar'], paidBy: 'Ahmad'),
      ]);
      expect(texts(summary.toPay), [
        'Omar>Ahmad 1.000 JOD',
        'Omar>Sara 14.000 JOD',
      ]);
      expect(summary.member('Sara')?.name, 'Sara');
    });

    test('marking one never changes the others (messages may be out)', () {
      final random = Random(3);
      const names = ['a', 'b', 'c', 'd', 'e', 'f'];
      for (var run = 0; run < 150; run++) {
        final list = [
          for (var i = 0; i < 4; i++)
            equalBill(
              'b$i',
              '${1 + random.nextInt(30)}',
              names,
              paidBy: names[random.nextInt(names.length)],
              hour: i,
            ),
        ];
        // Something paid before the last bill came in.
        final early = OutingSummary.of(outing(), list.take(2).toList()).toPay;
        final paid = <OutingPayment>[
          if (early.isNotEmpty) pay(early[random.nextInt(early.length)], 0),
        ];
        var left = OutingSummary.of(outing(paid), list).toPay;
        while (left.isNotEmpty) {
          final next = left[random.nextInt(left.length)];
          paid.add(pay(next, paid.length));
          final now = OutingSummary.of(outing(paid), list).toPay;
          expect(texts(now), texts([...left]..remove(next)));
          left = now;
        }
      }
    });
  });
}
