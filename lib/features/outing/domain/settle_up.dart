import 'dart:math';

import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/bill/domain/bill_calculator.dart';
import 'package:fixer/features/outing/domain/outing.dart';
import 'package:fixer/features/outing/domain/outing_people.dart';

/// A payment still to make: [from] gives [to] the [amount] (member keys).
class Transfer {
  const Transfer({required this.from, required this.to, required this.amount});

  final String from;
  final String to;
  final Money amount;

  @override
  bool operator ==(Object other) =>
      other is Transfer &&
      other.from == from &&
      other.to == to &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(from, to, amount);
}

/// What one member paid and what their share was, in one currency.
class MemberBalance {
  const MemberBalance({
    required this.member,
    required this.paid,
    required this.share,
  });

  final OutingMember member;
  final Money paid;
  final Money share;
}

/// Everything derived from an outing's bills and its marked payments.
/// Currencies are never mixed: each one is settled on its own.
class OutingSummary {
  OutingSummary._({
    required this.outing,
    required this.bills,
    required this.members,
    required this.totals,
    required this.balances,
    required this.toPay,
    required this.withoutPayer,
  });

  factory OutingSummary.of(
    Outing outing,
    Iterable<Bill> bills, {
    BillCalculator calculator = const BillCalculator(),
  }) {
    final sorted = oldestFirst(bills);
    final members = {for (final m in outingMembers(sorted)) m.id: m};
    for (final p in outing.payments) {
      members.putIfAbsent(
        p.from,
        () => OutingMember(id: p.from, name: p.fromName),
      );
      members.putIfAbsent(p.to, () => OutingMember(id: p.to, name: p.toName));
    }

    final currencies = <String, Currency>{
      for (final b in sorted) b.currency.code: b.currency,
      for (final p in outing.payments)
        p.amount.currency.code: p.amount.currency,
    };
    final totals = <Money>[];
    final balances = <MemberBalance>[];
    final toPay = <Transfer>[];
    for (final currency in currencies.values) {
      final paid = <String, int>{}, share = <String, int>{};
      void add(Map<String, int> column, String key, Money amount) =>
          column[key] = (column[key] ?? 0) + amount.minorUnits;

      var total = Money.zero(currency);
      for (final bill in sorted) {
        if (bill.currency.code != currency.code) continue;
        final calculation = calculator.calculate(bill);
        total += calculation.total;
        if (bill.paidBy == null) continue;
        for (final person in bill.people) {
          if (person.id == bill.paidBy) {
            add(paid, person.memberKey, calculation.total);
          }
          add(share, person.memberKey, calculation.shareOf(person.id)!.total);
        }
      }
      totals.add(total);
      balances.addAll([
        for (final m in members.values)
          if (share.containsKey(m.id))
            MemberBalance(
              member: m,
              paid: Money(paid[m.id] ?? 0, currency),
              share: Money(share[m.id]!, currency),
            ),
      ]);
      toPay.addAll(
        _stillToPay(
          {
            for (final key in members.keys)
              key: (paid[key] ?? 0) - (share[key] ?? 0),
          },
          [
            for (final p in outing.payments)
              if (p.amount.currency.code == currency.code)
                Transfer(from: p.from, to: p.to, amount: p.amount),
          ],
          currency,
        ),
      );
    }
    return OutingSummary._(
      outing: outing,
      bills: sorted,
      members: members.values.toList(),
      totals: totals,
      balances: balances,
      toPay: toPay,
      withoutPayer: [
        for (final b in sorted)
          if (b.paidBy == null) b,
      ],
    );
  }

  final Outing outing;

  /// Oldest first.
  final List<Bill> bills;
  final List<OutingMember> members;

  /// Total of all bills, one amount per currency used.
  final List<Money> totals;

  /// Paid and share per member (and currency), from bills with a payer.
  final List<MemberBalance> balances;

  /// The payments left, after those already marked as paid.
  final List<Transfer> toPay;

  /// Bills nobody is marked as having paid; left out of [balances] and
  /// [toPay].
  final List<Bill> withoutPayer;

  bool get isSettled =>
      bills.isNotEmpty && toPay.isEmpty && withoutPayer.isEmpty;

  OutingMember? member(String id) {
    for (final m in members) {
      if (m.id == id) return m;
    }
    return null;
  }
}

/// The plan for [balances] minus the payments already made, keeping the
/// other payments as they were: friends may have been told their amount.
///
/// A payment that is not in the plan was made before a bill changed. It is
/// counted first, and the plan made again for what remains.
List<Transfer> _stillToPay(
  Map<String, int> balances,
  List<Transfer> paid,
  Currency currency,
) {
  final current = {...balances};
  for (var counted = 0; ; counted++) {
    final left = planTransfers(current, currency);
    if (paid.skip(counted).every(left.remove)) return left;
    final Transfer(:from, :to, :amount) = paid[counted];
    current[from] = current[from]! + amount.minorUnits;
    current[to] = current[to]! - amount.minorUnits;
  }
}

/// Above this many people the smallest number of payments takes too long to
/// search for; they are settled as one group (at most people - 1 payments).
const _maxGroupedPeople = 15;

/// The fewest payments that bring every balance to zero. A balance is what
/// someone paid minus their share, in minor units: positive = gets money
/// back. The result depends only on the balances and the order of the keys.
///
/// People whose balances cancel out among themselves form a group, and a
/// group of n needs n - 1 payments, so the fewest payments come from the
/// most groups. Inside a group, debts are paid down the list in order.
List<Transfer> planTransfers(Map<String, int> balances, Currency currency) {
  if (balances.values.fold(0, (a, b) => a + b) != 0) {
    throw ArgumentError.value(balances, 'balances', 'must add up to zero');
  }
  final keys = [
    for (final e in balances.entries)
      if (e.value != 0) e.key,
  ];
  final amounts = [for (final k in keys) balances[k]!];

  final transfers = <(int, int, Transfer)>[];
  for (final group in _zeroSumGroups(amounts)) {
    final owes = group.where((i) => amounts[i] < 0).toList();
    final gets = group.where((i) => amounts[i] > 0).toList();
    final left = [for (final a in amounts) a.abs()];
    var o = 0, g = 0;
    while (o < owes.length && g < gets.length) {
      final from = owes[o], to = gets[g];
      final amount = min(left[from], left[to]);
      transfers.add((
        from,
        to,
        Transfer(
          from: keys[from],
          to: keys[to],
          amount: Money(amount, currency),
        ),
      ));
      left[from] -= amount;
      left[to] -= amount;
      if (left[from] == 0) o++;
      if (left[to] == 0) g++;
    }
  }
  transfers.sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  return [for (final t in transfers) t.$3];
}

/// Splits [amounts] (none zero, adding up to zero) into the most groups that
/// each add up to zero. Groups hold indexes, lowest first.
List<List<int>> _zeroSumGroups(List<int> amounts) {
  final n = amounts.length;
  if (n > _maxGroupedPeople) return [List.generate(n, (i) => i)];

  // For each set of people (bit i = person i): the sum of their balances,
  // and the most zero-sum groups met while adding them one at a time.
  final sums = List.filled(1 << n, 0);
  final groups = List.filled(1 << n, 0);
  for (var set = 1; set < 1 << n; set++) {
    final lowest = (set & -set).bitLength - 1;
    sums[set] = sums[set & (set - 1)] + amounts[lowest];
    var best = 0;
    for (var i = 0; i < n; i++) {
      if (set >> i & 1 == 1) best = max(best, groups[set ^ 1 << i]);
    }
    groups[set] = best + (sums[set] == 0 ? 1 : 0);
  }

  // Walk back from everyone, starting a new group at each zero sum.
  final result = <List<int>>[];
  var set = (1 << n) - 1;
  while (set != 0) {
    final group = <int>[];
    do {
      final target = groups[set] - (sums[set] == 0 ? 1 : 0);
      var i = 0;
      while (set >> i & 1 == 0 || groups[set ^ 1 << i] != target) {
        i++;
      }
      group.add(i);
      set ^= 1 << i;
    } while (sums[set] != 0);
    result.add(group..sort());
  }
  return result;
}
