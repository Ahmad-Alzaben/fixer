import 'package:fixer/features/bill/domain/bill_calculator.dart';
import 'package:fixer/features/outing/domain/settle_up.dart';

/// Plain-text summary used by "Copy" and "Share" on an outing.
String buildOutingText(
  OutingSummary summary, {
  BillCalculator calculator = const BillCalculator(),
}) {
  String name(String id) => summary.member(id)?.name ?? '';
  return [
    summary.outing.title,
    for (final bill in summary.bills)
      '${bill.title ?? 'Bill'}: ${calculator.calculate(bill).total}, '
          '${bill.payer == null ? 'payer not set' : 'paid by ${bill.payer!.name}'}',
    '',
    for (final p in summary.outing.payments)
      '${name(p.from)} paid ${name(p.to)} ${p.amount}',
    for (final t in summary.toPay)
      '${name(t.from)} pays ${name(t.to)} ${t.amount}',
    if (summary.isSettled) 'All settled.',
  ].join('\n');
}

/// Who to write to about [transfer]: whoever has to pay, unless that is me.
String messageRecipient(OutingSummary summary, Transfer transfer) =>
    summary.member(transfer.from)?.isMe ?? false ? transfer.to : transfer.from;

/// The WhatsApp/SMS message about one payment, written by the app's owner.
/// The bills are listed when they alone explain the amount.
String buildTransferMessage(
  OutingSummary summary,
  Transfer transfer, {
  BillCalculator calculator = const BillCalculator(),
}) {
  final from = summary.member(transfer.from)!;
  final to = summary.member(transfer.to)!;
  final title = summary.outing.title;
  if (from.isMe) {
    return 'Hi ${to.name}, I owe you ${transfer.amount} for $title.';
  }

  final lines = <String>[];
  var explained = 0;
  for (final bill in summary.bills) {
    if (bill.paidBy == null) continue;
    if (bill.currency.code != transfer.amount.currency.code) continue;
    for (final person in bill.people) {
      if (person.memberKey != from.id) continue;
      final calculation = calculator.calculate(bill);
      final share = calculation.shareOf(person.id)!.total;
      final paid = bill.paidBy == person.id;
      explained += share.minorUnits;
      if (paid) explained -= calculation.total.minorUnits;
      lines.add(
        '- ${bill.title ?? 'Bill'}: your share ${share.toDecimalString()}'
        '${paid ? ', you paid ${calculation.total.toDecimalString()}' : ''}',
      );
    }
  }
  return [
    'Hi ${from.name}, please pay ${to.isMe ? 'me' : to.name} '
        '${transfer.amount} for $title.',
    if (explained == transfer.amount.minorUnits) ...lines,
  ].join('\n');
}
