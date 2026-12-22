import 'package:fixer/core/money/money.dart';

/// Several bills shared by the same friends (dinner, then coffee), settled
/// together. The bills point to it with `Bill.outingId`; what everyone owes
/// is derived by `OutingSummary`, never stored here.
class Outing {
  Outing({
    required this.id,
    required this.title,
    required this.createdAt,
    List<OutingPayment> payments = const [],
  }) : payments = List.unmodifiable(payments);

  final String id;
  final String title;
  final DateTime createdAt;

  /// Payments between friends that were marked as paid, oldest first.
  final List<OutingPayment> payments;

  Outing copyWith({String? title}) => Outing(
    id: id,
    title: title ?? this.title,
    createdAt: createdAt,
    payments: payments,
  );
}

/// Money one friend gave another to settle up. [from] and [to] are member
/// keys (`Person.memberKey`). The names are kept too, so the payment still
/// reads right if someone is taken off every bill later.
class OutingPayment {
  const OutingPayment({
    required this.id,
    required this.from,
    required this.fromName,
    required this.to,
    required this.toName,
    required this.amount,
    required this.paidAt,
  });

  final String id;
  final String from;
  final String fromName;
  final String to;
  final String toName;
  final Money amount;
  final DateTime paidAt;
}
