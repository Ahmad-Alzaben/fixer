import 'package:fixer/core/clock.dart';
import 'package:fixer/core/ids.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/core/theme/app_theme.dart';
import 'package:fixer/core/widgets/fit_amount.dart';
import 'package:fixer/core/widgets/section_label.dart';
import 'package:fixer/core/widgets/share_actions.dart';
import 'package:fixer/features/bill/application/bill_editor.dart';
import 'package:fixer/features/bill/application/providers.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/history/presentation/bill_tile.dart';
import 'package:fixer/features/messaging/presentation/send_sheet.dart';
import 'package:fixer/features/outing/application/outing_providers.dart';
import 'package:fixer/features/outing/application/outing_text.dart';
import 'package:fixer/features/outing/domain/outing.dart';
import 'package:fixer/features/outing/domain/settle_up.dart';
import 'package:fixer/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// One outing: who pays whom, everyone's balance and the bills.
class OutingScreen extends ConsumerStatefulWidget {
  const OutingScreen({required this.outingId, super.key});

  final String outingId;

  @override
  ConsumerState<OutingScreen> createState() => _OutingScreenState();
}

class _OutingScreenState extends ConsumerState<OutingScreen> {
  /// Kept so the screen doesn't go blank while it closes after the outing
  /// was removed.
  OutingSummary? _last;

  @override
  Widget build(BuildContext context) {
    final summary = _last =
        ref.watch(outingSummariesProvider)[widget.outingId] ?? _last;
    if (summary == null) {
      return Scaffold(appBar: AppBar(title: const Text('OUTING')));
    }
    final tags = ref.watch(tagsProvider).value ?? const <Tag>[];
    final tagNames = {for (final t in tags) t.id: t.name};
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(summary.outing.title),
        actions: [_OutingMenu(outing: summary.outing)],
      ),
      body: ListView(
        padding: const EdgeInsets.all(Gap.l),
        children: [
          if (summary.bills.isEmpty && summary.outing.payments.isEmpty)
            const Text(
              'Add the first bill. The next one starts with the same people.',
            )
          else ...[
            const SectionLabel('Settle up'),
            const SizedBox(height: Gap.s),
            for (final bill in summary.withoutPayer) _MissingPayer(bill: bill),
            if (summary.isSettled) const _Settled(),
            for (final transfer in summary.toPay)
              _TransferCard(summary: summary, transfer: transfer),
            for (final payment in summary.outing.payments)
              _PaymentRow(summary: summary, payment: payment),
            const SizedBox(height: Gap.s),
            ShareActions(
              text: buildOutingText(
                summary,
                calculator: ref.read(billCalculatorProvider),
              ),
              subject: summary.outing.title,
            ),
            const SizedBox(height: Gap.xl),
            const SectionLabel('Bills'),
            const SizedBox(height: Gap.s),
            for (final bill in summary.bills)
              Padding(
                key: ValueKey(bill.id),
                padding: const EdgeInsets.only(bottom: Gap.s),
                child: BillTile(
                  bill: bill,
                  tagNames: tagNames,
                  showPayer: true,
                ),
              ),
            const SizedBox(height: Gap.l),
            if (summary.balances.isNotEmpty) ...[
              const SectionLabel('How it adds up'),
              const SizedBox(height: Gap.s),
              for (final balance in summary.balances)
                _BalanceRow(balance: balance),
            ],
          ],
        ],
      ),
      bottomNavigationBar: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Gap.l,
              vertical: Gap.s,
            ),
            child: FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Add bill'),
              onPressed: () => _addBill(summary),
            ),
          ),
        ),
      ),
    );
  }

  void _addBill(OutingSummary summary) {
    final current = ref.read(billEditorProvider);
    // A bill just started here and still empty is the one to continue.
    if (current.outingId != widget.outingId || current.hasItems) {
      ref
          .read(billEditorProvider.notifier)
          .startInOuting(widget.outingId, summary.bills);
    }
    context.go(Routes.split);
  }
}

enum _OutingAction { rename, remove }

class _OutingMenu extends ConsumerWidget {
  const _OutingMenu({required this.outing});

  final Outing outing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<_OutingAction>(
      tooltip: 'Options for ${outing.title}',
      onSelected: (action) => _onAction(context, ref, action),
      itemBuilder: (_) => const [
        PopupMenuItem(value: _OutingAction.rename, child: Text('Rename')),
        PopupMenuItem(
          value: _OutingAction.remove,
          child: Text('Remove outing, keep bills'),
        ),
      ],
    );
  }

  Future<void> _onAction(
    BuildContext context,
    WidgetRef ref,
    _OutingAction action,
  ) async {
    final repo = ref.read(outingRepositoryProvider);
    switch (action) {
      case _OutingAction.rename:
        final title = await _askTitle(context);
        if (title == null || title.trim().isEmpty) return;
        await repo.save(outing.copyWith(title: title.trim()));
      case _OutingAction.remove:
        final messenger = ScaffoldMessenger.of(context);
        context.go(Routes.history);
        await repo.delete(outing.id);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('${outing.title} removed, its bills are kept'),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => repo.restore(outing.id),
              ),
            ),
          );
    }
  }

  Future<String?> _askTitle(BuildContext context) {
    final controller = TextEditingController(text: outing.title);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename outing'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }
}

class _Settled extends StatelessWidget {
  const _Settled();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.s),
      child: Row(
        children: [
          Icon(Icons.check_circle_outline, color: theme.colorScheme.primary),
          const SizedBox(width: Gap.s),
          Text('All settled', style: theme.textTheme.titleMedium),
        ],
      ),
    );
  }
}

/// A bill that can't be counted yet; tap to open it and choose who paid.
class _MissingPayer extends ConsumerWidget {
  const _MissingPayer({required this.bill});

  final Bill bill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.s),
      child: Material(
        color: scheme.error.withValues(alpha: 0.12),
        shape: Border(left: BorderSide(color: scheme.error, width: 3)),
        child: ListTile(
          leading: Icon(Icons.warning_amber_rounded, color: scheme.error),
          title: Text('Who paid ${bill.title ?? 'the untitled bill'}?'),
          subtitle: const Text('It is not counted until you choose.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            ref.read(billEditorProvider.notifier).open(bill);
            context.go(Routes.split);
          },
        ),
      ),
    );
  }
}

/// A payment still to make, with "send a message" and "mark as paid".
class _TransferCard extends ConsumerWidget {
  const _TransferCard({required this.summary, required this.transfer});

  final OutingSummary summary;
  final Transfer transfer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final from = summary.member(transfer.from)!;
    final to = summary.member(transfer.to)!;
    final recipient = summary.member(messageRecipient(summary, transfer))!;
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.s),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.s, Gap.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: Gap.s),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${from.name} pays ${to.name}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    const SizedBox(width: Gap.s),
                    FitAmount(
                      transfer.amount.toString(),
                      style: theme.textTheme.amountLarge.copyWith(
                        fontSize: 20,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.send_outlined, size: 18),
                    label: Text('Message ${recipient.name}'),
                    onPressed: () => showSendTextSheet(
                      context,
                      name: recipient.name,
                      phone: recipient.phone,
                      text: buildTransferMessage(
                        summary,
                        transfer,
                        calculator: ref.read(billCalculatorProvider),
                      ),
                    ),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('Mark as paid'),
                    onPressed: () => ref
                        .read(outingRepositoryProvider)
                        .addPayment(
                          summary.outing.id,
                          OutingPayment(
                            id: ref.read(idGeneratorProvider)(),
                            from: from.id,
                            fromName: from.name,
                            to: to.id,
                            toName: to.name,
                            amount: transfer.amount,
                            paidAt: ref.read(clockProvider)(),
                          ),
                        ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A payment marked as paid; it can be taken back.
class _PaymentRow extends ConsumerWidget {
  const _PaymentRow({required this.summary, required this.payment});

  final OutingSummary summary;
  final OutingPayment payment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final from = summary.member(payment.from)!.name;
    final to = summary.member(payment.to)!.name;
    return Row(
      children: [
        Icon(Icons.check, size: 18, color: theme.colorScheme.primary),
        const SizedBox(width: Gap.s),
        Expanded(
          child: Text(
            '$from paid $to',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
          ),
        ),
        const SizedBox(width: Gap.s),
        FitAmount(
          payment.amount.toString(),
          style: theme.textTheme.amount.copyWith(color: muted),
        ),
        IconButton(
          tooltip: '$from has not paid $to yet',
          icon: const Icon(Icons.undo),
          onPressed: () =>
              ref.read(outingRepositoryProvider).removePayment(payment.id),
        ),
      ],
    );
  }
}

/// What the bills say: "Omar, paid 12.000, share 14.000, −2.000 JOD".
class _BalanceRow extends StatelessWidget {
  const _BalanceRow({required this.balance});

  final MemberBalance balance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final net = balance.paid - balance.share;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Gap.xs),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(balance.member.name, overflow: TextOverflow.ellipsis),
                Text(
                  'Paid ${balance.paid.toDecimalString()}, '
                  'share ${balance.share.toDecimalString()}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: Gap.s),
          FitAmount(
            '${net.isZero
                ? ''
                : net.isNegative
                ? '−'
                : '+'}'
            '${Money(net.minorUnits.abs(), net.currency)}',
            style: theme.textTheme.amount,
          ),
        ],
      ),
    );
  }
}
