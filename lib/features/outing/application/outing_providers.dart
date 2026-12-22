import 'package:fixer/features/bill/application/bill_editor.dart';
import 'package:fixer/features/bill/application/providers.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/outing/application/outing_repository.dart';
import 'package:fixer/features/outing/domain/outing.dart';
import 'package:fixer/features/outing/domain/settle_up.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Overridden in `main()` with the Drift implementation.
final outingRepositoryProvider = Provider<OutingRepository>(
  (ref) => throw UnimplementedError('outingRepositoryProvider not set'),
);

/// All outings, newest first.
final outingsProvider = StreamProvider<List<Outing>>(
  (ref) => ref.watch(outingRepositoryProvider).watchAll(),
);

/// Bills, balances and payments of every outing, by outing id.
final outingSummariesProvider = Provider<Map<String, OutingSummary>>((ref) {
  final outings = ref.watch(outingsProvider).value ?? const <Outing>[];
  final bills = ref.watch(savedBillsProvider).value ?? const <Bill>[];
  final calculator = ref.watch(billCalculatorProvider);
  return {
    for (final o in outings)
      o.id: OutingSummary.of(
        o,
        bills.where((b) => b.outingId == o.id),
        calculator: calculator,
      ),
  };
});
