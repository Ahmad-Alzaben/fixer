import 'dart:math';

import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/bill/domain/bill_calculation.dart';
import 'package:fixer/features/bill/domain/bill_calculator.dart';
import 'package:fixer/features/bill/domain/shared_item_split.dart';
import 'package:flutter_test/flutter_test.dart';

Money jod(String s) => Money.parse(s, Currency.jod);

Person person(String id, [List<String> prices = const []]) => Person(
  id: id,
  name: id,
  items: [
    for (final (i, p) in prices.indexed) BillItem(id: '$id$i', price: jod(p)),
  ],
);

SharedItem shared(String price, Map<String, int> shares, {String id = 's'}) =>
    SharedItem(id: id, price: jod(price), shares: shares);

Bill bill(
  List<Person> people,
  List<SharedItem> sharedItems, {
  SplitMode mode = SplitMode.equal,
  String service = '0',
  String delivery = '0',
  String discount = '0',
  TaxMode taxMode = TaxMode.none,
  int taxRate = 0,
}) => Bill(
  id: 'b',
  currency: Currency.jod,
  people: people,
  sharedItems: sharedItems,
  splitMode: mode,
  serviceFee: jod(service),
  deliveryFee: jod(delivery),
  discount: jod(discount),
  taxMode: taxMode,
  taxRate: taxRate,
);

void main() {
  const calc = BillCalculator();

  group('SharedItem validation', () {
    test('needs at least one sharer', () {
      expect(() => shared('1', {}), throwsArgumentError);
    });

    test('parts must be at least 1', () {
      expect(() => shared('1', {'a': 0}), throwsArgumentError);
      expect(() => shared('1', {'a': -1}), throwsArgumentError);
    });

    test('price must not be negative', () {
      expect(
        () => SharedItem(
          id: 's',
          price: const Money(-1000, Currency.jod),
          shares: const {'a': 1},
        ),
        throwsArgumentError,
      );
    });

    test('a bill rejects a sharer who is not on the bill', () {
      expect(
        () => bill(
          [person('a')],
          [
            shared('1', {'a': 1, 'ghost': 1}),
          ],
        ),
        throwsArgumentError,
      );
    });

    test('a bill rejects a shared item in another currency', () {
      expect(
        () => Bill(
          id: 'b',
          currency: Currency.jod,
          people: [person('a')],
          sharedItems: [
            SharedItem(
              id: 's',
              price: Money(
                100,
                Currency.supported.firstWhere(
                  (c) => c.code != Currency.jod.code,
                ),
              ),
              shares: const {'a': 1},
            ),
          ],
        ),
        throwsArgumentError,
      );
    });
  });

  group('splitSharedItem', () {
    test('equal parts: leftover fils go to the person listed first', () {
      final b = bill(
        [person('a'), person('b'), person('c')],
        [
          shared('1', {'a': 1, 'b': 1, 'c': 1}),
        ],
      );
      expect(splitSharedItem(b, b.sharedItems.single), {
        'a': jod('0.334'),
        'b': jod('0.333'),
        'c': jod('0.333'),
      });
    });

    test('tie-break follows the bill order, not the order of the shares', () {
      final b = bill(
        [person('a'), person('b'), person('c')],
        [
          shared('1', {'c': 1, 'b': 1, 'a': 1}),
        ],
      );
      expect(splitSharedItem(b, b.sharedItems.single)['a'], jod('0.334'));
    });

    test('uneven parts: 7 pastries at 1.750, A takes 4 and B 3', () {
      final b = bill(
        [person('a'), person('b')],
        [
          shared('1.75', {'a': 4, 'b': 3}),
        ],
      );
      expect(splitSharedItem(b, b.sharedItems.single), {
        'a': jod('1.000'),
        'b': jod('0.750'),
      });
    });

    test('only the sharers get a part', () {
      final b = bill(
        [person('a'), person('b'), person('c')],
        [
          shared('2', {'a': 1, 'c': 1}),
        ],
      );
      expect(splitSharedItem(b, b.sharedItems.single), {
        'a': jod('1'),
        'c': jod('1'),
      });
    });

    test('largest remainder with uneven parts: 0.100 split 2:1', () {
      final b = bill(
        [person('a'), person('b')],
        [
          shared('0.1', {'a': 2, 'b': 1}),
        ],
      );
      // Exact 0.0666… / 0.0333… → 66 / 33 floors, the leftover fil goes to
      // the larger remainder (a: 0.6… vs b: 0.3…).
      expect(splitSharedItem(b, b.sharedItems.single), {
        'a': jod('0.067'),
        'b': jod('0.033'),
      });
    });
  });

  group('calculation with shared items', () {
    test("a person's subtotal includes their parts of shared items", () {
      final c = calc.calculate(
        bill(
          [
            person('a', ['2']),
            person('b'),
            person('c', ['1']),
          ],
          [
            shared('1', {'a': 1, 'b': 1, 'c': 1}),
          ],
        ),
      );
      expect(c.shares.map((s) => s.subtotal), [
        jod('2.334'),
        jod('0.333'),
        jod('1.333'),
      ]);
      expect(c.subtotal, jod('4'));
      expect(c.total, jod('4'));
    });

    test('someone with only shared items gets fees by order too', () {
      final c = calc.calculate(
        bill(
          [
            person('a', ['3']),
            person('b'),
          ],
          [
            shared('2', {'a': 1, 'b': 1}),
          ],
          mode: SplitMode.proportional,
          service: '1',
        ),
      );
      // Subtotals 4 / 1 → service 0.800 / 0.200.
      expect(c.shares.map((s) => s.serviceFee), [jod('0.8'), jod('0.2')]);
      expect(c.shares.map((s) => s.total), [jod('4.8'), jod('1.2')]);
    });

    test('equal mode: fees equal, discount capped, tax still exact', () {
      final c = calc.calculate(
        bill(
          [
            person('a', ['10']),
            person('b'),
            person('c'),
          ],
          [
            shared('0.3', {'b': 1, 'c': 2}),
          ],
          service: '0.9',
          discount: '2',
          taxMode: TaxMode.added,
          taxRate: 1600,
        ),
      );
      // b: 0.100 + 0.300 service = 0.400, so b's discount is capped at 0.400.
      expect(c.shares[1].discount, jod('0.4'));
      expect(c.shares[1].total.isNegative, isFalse);
      expect(
        c.shares.fold<int>(0, (s, p) => s + p.total.minorUnits),
        c.total.minorUnits,
      );
    });

    test('a bill with only shared items has items and amounts', () {
      final b = bill(
        [person('a'), person('b')],
        [
          shared('1', {'a': 1, 'b': 1}),
        ],
      );
      expect(b.hasItems, isTrue);
      expect(b.hasNoAmounts, isFalse);
    });

    test('random bills: every row and column adds up exactly', () {
      final rnd = Random(7);
      for (var run = 0; run < 2000; run++) {
        final n = 1 + rnd.nextInt(5);
        final people = [
          for (var i = 0; i < n; i++)
            Person(
              id: 'p$i',
              name: 'p$i',
              items: [
                for (var k = 0; k < rnd.nextInt(3); k++)
                  BillItem(
                    id: 'p$i-$k',
                    price: Money(rnd.nextInt(5000), Currency.jod),
                  ),
              ],
            ),
        ];
        final sharedItems = [
          for (var k = 0; k < rnd.nextInt(4); k++)
            SharedItem(
              id: 's$k',
              price: Money(rnd.nextInt(5000), Currency.jod),
              shares: {
                for (var i = 0; i < n; i++)
                  if (i == 0 || rnd.nextBool()) 'p$i': 1 + rnd.nextInt(4),
              },
            ),
        ];
        final b = Bill(
          id: 'b',
          currency: Currency.jod,
          people: people,
          sharedItems: sharedItems,
          splitMode: rnd.nextBool() ? SplitMode.equal : SplitMode.proportional,
          serviceFee: Money(rnd.nextInt(2000), Currency.jod),
          deliveryFee: Money(rnd.nextInt(2000), Currency.jod),
          discount: Money(rnd.nextInt(6000), Currency.jod),
          taxMode: TaxMode.values[rnd.nextInt(3)],
          taxRate: 1600,
        );
        final c = calc.calculate(b);
        int sum(Money Function(PersonShare) f) =>
            c.shares.fold<int>(0, (s, p) => s + f(p).minorUnits);

        final itemTotal =
            people.fold<int>(
              0,
              (s, p) =>
                  s + p.items.fold<int>(0, (t, i) => t + i.price.minorUnits),
            ) +
            sharedItems.fold<int>(0, (s, i) => s + i.price.minorUnits);
        expect(c.subtotal.minorUnits, itemTotal);
        expect(sum((p) => p.subtotal), itemTotal);
        expect(sum((p) => p.serviceFee), b.serviceFee.minorUnits);
        expect(sum((p) => p.deliveryFee), b.deliveryFee.minorUnits);
        expect(sum((p) => p.discount), c.discount.minorUnits);
        expect(sum((p) => p.tax), c.tax.minorUnits);
        expect(sum((p) => p.total), c.total.minorUnits);
        for (final s in c.shares) {
          expect(s.total.isNegative, isFalse);
        }
        for (final item in sharedItems) {
          final parts = splitSharedItem(b, item);
          expect(
            parts.values.fold<int>(0, (s, m) => s + m.minorUnits),
            item.price.minorUnits,
          );
        }
      }
    });
  });
}
