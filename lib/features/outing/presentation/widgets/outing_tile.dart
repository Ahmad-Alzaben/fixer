import 'package:fixer/core/theme/app_theme.dart';
import 'package:fixer/core/widgets/fit_amount.dart';
import 'package:fixer/features/outing/domain/settle_up.dart';
import 'package:fixer/router.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

/// "2 payments left", "All settled", or what is missing.
String outingStatus(OutingSummary summary) {
  final missing = summary.withoutPayer.length;
  final left = summary.toPay.length;
  if (summary.bills.isEmpty && left == 0) return 'No bills yet';
  if (missing > 0) {
    return missing == 1
        ? '1 bill has no payer'
        : '$missing bills have no payer';
  }
  if (left == 0) return 'All settled';
  return left == 1 ? '1 payment left' : '$left payments left';
}

/// An outing in History; tap to open it.
class OutingTile extends StatelessWidget {
  const OutingTile({required this.summary, super.key});

  final OutingSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final outing = summary.outing;
    final bills = summary.bills.length;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go(Routes.outing(outing.id)),
        child: Padding(
          padding: const EdgeInsets.all(Gap.l),
          child: Row(
            children: [
              Icon(Icons.groups_outlined, color: theme.colorScheme.primary),
              const SizedBox(width: Gap.m),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      outing.title,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        DateFormat('d MMM', 'en_US').format(outing.createdAt),
                        if (bills > 0) bills == 1 ? '1 bill' : '$bills bills',
                        outingStatus(summary),
                      ].join(' · '),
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
              if (summary.totals.isNotEmpty)
                FitAmount(
                  summary.totals.join('\n'),
                  maxLines: summary.totals.length,
                  style: theme.textTheme.amount,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
