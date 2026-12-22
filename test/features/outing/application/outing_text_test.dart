import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/outing/application/outing_text.dart';
import 'package:fixer/features/outing/domain/outing.dart';
import 'package:fixer/features/outing/domain/settle_up.dart';
import 'package:flutter_test/flutter_test.dart';

Money jod(String s) => Money.parse(s, Currency.jod);

Bill bill(String title, String total, String? payer, int hour) => Bill(
  id: title,
  title: title,
  currency: Currency.jod,
  createdAt: DateTime(2026, 12, 22, hour),
  outingId: 'out',
  paidBy: payer == null ? null : '$title-$payer',
  people: [
    for (final n in ['Ahmad', 'Omar', 'Sara'])
      Person(id: '$title-$n', name: n, memberId: n, isMe: n == 'Ahmad'),
  ],
  sharedItems: [
    SharedItem(
      id: '$title-i',
      price: jod(total),
      shares: {'$title-Ahmad': 1, '$title-Omar': 1, '$title-Sara': 1},
    ),
  ],
);

OutingSummary summary(
  List<Bill> bills, [
  List<OutingPayment> payments = const [],
]) => OutingSummary.of(
  Outing(
    id: 'out',
    title: 'Friday',
    createdAt: DateTime(2026, 12, 22),
    payments: payments,
  ),
  bills,
);

void main() {
  final day = [
    bill('Dinner', '30', 'Ahmad', 19),
    bill('Coffee', '12', 'Omar', 21),
  ];
  final saraPaid = OutingPayment(
    id: 'p',
    from: 'Sara',
    fromName: 'Sara',
    to: 'Ahmad',
    toName: 'Ahmad',
    amount: jod('14'),
    paidAt: DateTime(2026, 12, 23),
  );

  test('the summary lists bills, payments made and payments left', () {
    expect(
      buildOutingText(summary(day, [saraPaid])),
      'Friday\n'
      'Dinner: 30.000 JOD, paid by Ahmad\n'
      'Coffee: 12.000 JOD, paid by Omar\n'
      '\n'
      'Sara paid Ahmad 14.000 JOD\n'
      'Omar pays Ahmad 2.000 JOD',
    );
  });

  test('a friend who owes me is told which bills it comes from', () {
    final s = summary(day);
    expect(messageRecipient(s, s.toPay.first), 'Omar');
    expect(
      buildTransferMessage(s, s.toPay.first),
      'Hi Omar, please pay me 2.000 JOD for Friday.\n'
      '- Dinner: your share 10.000\n'
      '- Coffee: your share 4.000, you paid 12.000',
    );
  });

  test('between two friends the message names who to pay', () {
    final s = summary([bill('Taxi', '6', 'Omar', 12)]);
    final toOmar = s.toPay.firstWhere((t) => t.from == 'Sara');
    expect(
      buildTransferMessage(s, toOmar),
      'Hi Sara, please pay Omar 2.000 JOD for Friday.\n'
      '- Taxi: your share 2.000',
    );
  });

  test('when I owe, the message goes to the friend I pay', () {
    final s = summary([bill('Taxi', '6', 'Omar', 12)]);
    final mine = s.toPay.firstWhere((t) => t.from == 'Ahmad');
    expect(messageRecipient(s, mine), 'Omar');
    expect(
      buildTransferMessage(s, mine),
      'Hi Omar, I owe you 2.000 JOD for Friday.',
    );
  });

  test('bills are left out when they do not explain the amount', () {
    // Sara paid her 14, then a dessert added 2 more.
    final s = summary([...day, bill('Dessert', '6', 'Ahmad', 22)], [saraPaid]);
    final sara = s.toPay.firstWhere((t) => t.from == 'Sara');
    expect(
      buildTransferMessage(s, sara),
      'Hi Sara, please pay me 2.000 JOD for Friday.',
    );
  });
}
