import 'package:fixer/core/money/money.dart';
import 'package:fixer/core/theme/app_theme.dart';
import 'package:fixer/core/widgets/fit_amount.dart';
import 'package:fixer/features/bill/application/bill_editor.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/bill/presentation/widgets/shared_item_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Items split between several people. Shown once the bill has people.
class SharedItemsCard extends ConsumerWidget {
  const SharedItemsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bill = ref.watch(billEditorProvider);
    final theme = Theme.of(context);
    final total = bill.sharedItems.fold(
      Money.zero(bill.currency),
      (sum, i) => sum + i.price,
    );
    final names = {for (final p in bill.people) p.id: p.name};

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.m, Gap.s, Gap.m, Gap.s),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Shared items',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (bill.sharedItems.isNotEmpty)
                  FitAmount(total.toString(), style: theme.textTheme.amount),
              ],
            ),
            for (final (index, item) in bill.sharedItems.indexed)
              _SharedItemRow(item: item, number: index + 1, names: names),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('add-shared-item'),
                icon: const Icon(Icons.group_add_outlined),
                label: const Text('Add shared item'),
                onPressed: () => showSharedItemDialog(context, ref),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SharedItemRow extends ConsumerWidget {
  const _SharedItemRow({
    required this.item,
    required this.number,
    required this.names,
  });

  final SharedItem item;
  final int number;
  final Map<String, String> names;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final uneven = item.shares.values.any((p) => p != 1);
    final sharers = [
      for (final MapEntry(:key, :value) in item.shares.entries)
        uneven ? '${names[key]} ×$value' : names[key],
    ].join(', ');
    return Dismissible(
      key: ValueKey(item.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: Gap.l),
        color: theme.colorScheme.error.withValues(alpha: 0.2),
        child: Icon(Icons.delete_outline, color: theme.colorScheme.error),
      ),
      onDismissed: (_) =>
          ref.read(billEditorProvider.notifier).removeSharedItem(item.id),
      child: InkWell(
        onTap: () => showSharedItemDialog(context, ref, item: item),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Gap.xs),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.description ?? 'Shared item $number',
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: item.description == null
                              ? theme.colorScheme.onSurfaceVariant
                              : null,
                        ),
                      ),
                      Text(
                        sharers,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                FitAmount(
                  item.price.toDecimalString(),
                  style: theme.textTheme.amount,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
