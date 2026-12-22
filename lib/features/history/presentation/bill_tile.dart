import 'package:fixer/core/theme/app_theme.dart';
import 'package:fixer/core/widgets/fit_amount.dart';
import 'package:fixer/features/bill/application/bill_editor.dart';
import 'package:fixer/features/bill/application/providers.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

enum _BillAction { duplicate, delete }

/// A saved bill: tap to open it on the Split tab.
class BillTile extends ConsumerWidget {
  const BillTile({
    required this.bill,
    required this.tagNames,
    this.showPayer = false,
    super.key,
  });

  final Bill bill;
  final Map<String, String> tagNames;

  /// Say who paid (bills in an outing).
  final bool showPayer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final total = ref.read(billCalculatorProvider).calculate(bill).total;
    final title = bill.title ?? 'Untitled bill';
    final details = [
      DateFormat('d MMM', 'en_US').format(bill.createdAt!),
      '${bill.people.length} ${bill.people.length == 1 ? 'person' : 'people'}',
      for (final id in bill.tagIds)
        if (tagNames[id] != null) tagNames[id]!,
      if (showPayer)
        bill.payer == null ? 'payer not set' : 'paid by ${bill.payer!.name}',
    ].join(' · ');

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          ref.read(billEditorProvider.notifier).open(bill);
          context.go(Routes.split);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.xs, Gap.m),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: bill.title == null
                            ? theme.colorScheme.onSurfaceVariant
                            : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      details,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Gap.s),
              FitAmount(total.toString(), style: theme.textTheme.amount),
              PopupMenuButton<_BillAction>(
                tooltip: 'Options for $title',
                onSelected: (action) => _onAction(context, ref, action),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: _BillAction.duplicate,
                    child: Text('Duplicate'),
                  ),
                  PopupMenuItem(
                    value: _BillAction.delete,
                    child: Text('Delete'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _onAction(
    BuildContext context,
    WidgetRef ref,
    _BillAction action,
  ) async {
    final editor = ref.read(billEditorProvider.notifier);
    switch (action) {
      case _BillAction.duplicate:
        editor.duplicate(bill);
        context.go(Routes.split);
      case _BillAction.delete:
        final repo = ref.read(billRepositoryProvider);
        // Don't let auto-save bring back the bill being edited.
        if (ref.read(billEditorProvider).id == bill.id) editor.reset();
        final messenger = ScaffoldMessenger.of(context);
        await repo.delete(bill.id);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('${bill.title ?? 'Bill'} deleted'),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => repo.restore(bill.id),
              ),
            ),
          );
    }
  }
}
