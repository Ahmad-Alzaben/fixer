import 'package:fixer/core/money/allocation.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/features/bill/domain/bill.dart';

/// Each sharer's part of [item], by their parts, largest remainder.
/// Leftover minor units go to the larger remainder, ties to the person
/// listed first on [bill]. The parts always add up to the item's price.
/// Keys are in bill order.
Map<String, Money> splitSharedItem(
  Bill bill,
  SharedItem item, {
  AllocationStrategy allocation = const ProportionalAllocation(),
}) {
  final sharers = [
    for (final p in bill.people)
      if (item.shares.containsKey(p.id)) p.id,
  ];
  final amounts = allocation.allocate(item.price.minorUnits, [
    for (final id in sharers) item.shares[id]!,
  ]);
  return {
    for (var i = 0; i < sharers.length; i++)
      sharers[i]: Money(amounts[i], item.price.currency),
  };
}
