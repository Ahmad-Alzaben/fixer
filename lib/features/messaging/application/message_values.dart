import 'package:fixer/core/money/money.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/bill/domain/bill_calculation.dart';
import 'package:fixer/features/bill/domain/shared_item_split.dart';
import 'package:intl/intl.dart';

/// Values for a person's message placeholders (see `MessageTemplate`).
Map<String, String> messageValues({
  required Bill bill,
  required BillCalculation calculation,
  required Person person,
  required DateTime date,
}) {
  final share = calculation.shareOf(person.id);
  return {
    'name': person.name,
    'amount': share?.total.toString() ?? '',
    'billTotal': calculation.total.toString(),
    'title': bill.title ?? 'the bill',
    'date': DateFormat('d MMM yyyy', 'en_US').format(date),
    'items': share == null ? '' : _receipt(bill, person, share, calculation),
  };
}

String _receipt(
  Bill bill,
  Person person,
  PersonShare share,
  BillCalculation calc,
) {
  String amount(Money m) => m.toDecimalString();
  return [
    for (final (i, item) in person.items.indexed)
      '- ${item.description ?? 'Item ${i + 1}'}: ${amount(item.price)}',
    for (final (i, item) in bill.sharedItems.indexed)
      if (item.shares.containsKey(person.id))
        '- ${item.description ?? 'Shared item ${i + 1}'}'
            '${item.shares.length > 1 ? ' (shared by ${item.shares.length})' : ''}'
            ': ${amount(splitSharedItem(bill, item)[person.id]!)}',
    if (!share.serviceFee.isZero) 'Service: ${amount(share.serviceFee)}',
    if (!share.deliveryFee.isZero) 'Delivery: ${amount(share.deliveryFee)}',
    if (!share.discount.isZero) 'Discount: -${amount(share.discount)}',
    if (calc.taxMode == TaxMode.added && !share.tax.isZero)
      'Tax: ${amount(share.tax)}',
    if (calc.taxMode == TaxMode.included && !share.tax.isZero)
      'Includes tax: ${amount(share.tax)}',
  ].join('\n');
}
