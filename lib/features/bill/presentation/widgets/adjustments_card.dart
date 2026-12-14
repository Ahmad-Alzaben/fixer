import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/core/theme/app_theme.dart';
import 'package:fixer/core/widgets/money_input.dart';
import 'package:fixer/features/bill/application/bill_editor.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/bill/domain/bill_calculation.dart';
import 'package:fixer/features/bill/domain/tax.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Service fee, delivery fee, discount and tax, collapsed until needed.
class AdjustmentsCard extends ConsumerWidget {
  const AdjustmentsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bill = ref.watch(billEditorProvider);
    final editor = ref.read(billEditorProvider.notifier);
    final discountTooBig = ref.watch(
      billCalculationProvider.select(
        (c) => c.warnings.contains(CalculationWarning.discountExceedsTotal),
      ),
    );
    final equal = bill.splitMode == SplitMode.equal;
    final parts = [
      if (!bill.serviceFee.isZero)
        'Service ${bill.serviceFee.toDecimalString()}',
      if (!bill.deliveryFee.isZero)
        'Delivery ${bill.deliveryFee.toDecimalString()}',
      if (!bill.discount.isZero) 'Discount ${bill.discount.toDecimalString()}',
      if (bill.taxMode == TaxMode.added)
        'Tax ${formatTaxPercent(bill.taxRate)}% added',
      if (bill.taxMode == TaxMode.included)
        'Tax ${formatTaxPercent(bill.taxRate)}% included',
    ];
    final anySet = parts.isNotEmpty;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: anySet,
        shape: const Border(),
        collapsedShape: const Border(),
        leading: const Icon(Icons.percent),
        title: const Text('Fees, discount & tax'),
        subtitle: Text(
          [
            equal ? 'Split equally' : 'Split by order',
            if (anySet) ...parts,
          ].join(' · '),
        ),
        // Top padding leaves room for the first field's floating label, which
        // sits above the field's border and was clipped with 0 here.
        childrenPadding: const EdgeInsets.fromLTRB(Gap.m, Gap.m, Gap.m, Gap.m),
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              'Share fees & discount',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: Gap.xs),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<SplitMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: SplitMode.equal,
                  icon: Icon(Icons.people_outline),
                  label: Text('Equally'),
                ),
                ButtonSegment(
                  value: SplitMode.proportional,
                  icon: Icon(Icons.receipt_long_outlined),
                  label: Text('By order'),
                ),
              ],
              selected: {bill.splitMode},
              onSelectionChanged: (s) => editor.setSplitMode(s.single),
            ),
          ),
          const SizedBox(height: Gap.l),
          _MoneyField(
            label: 'Service fee',
            initial: bill.serviceFee,
            currency: bill.currency,
            onChanged: editor.setServiceFee,
          ),
          const SizedBox(height: Gap.m),
          _MoneyField(
            label: 'Delivery fee',
            initial: bill.deliveryFee,
            currency: bill.currency,
            onChanged: editor.setDeliveryFee,
          ),
          const SizedBox(height: Gap.m),
          _MoneyField(
            label: 'Discount',
            initial: bill.discount,
            currency: bill.currency,
            onChanged: editor.setDiscount,
            warning: discountTooBig
                ? 'Discount is larger than the bill. The total is capped at 0.'
                : null,
          ),
          const SizedBox(height: Gap.l),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              'Tax ${formatTaxPercent(bill.taxRate)}%',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: Gap.xs),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<TaxMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: TaxMode.none, label: Text('No tax')),
                ButtonSegment(value: TaxMode.included, label: Text('Included')),
                ButtonSegment(value: TaxMode.added, label: Text('Added')),
              ],
              selected: {bill.taxMode},
              onSelectionChanged: (s) => editor.setTaxMode(s.single),
            ),
          ),
          const SizedBox(height: Gap.xs),
          Text(
            switch (bill.taxMode) {
              TaxMode.none => 'Rate is set in Settings.',
              TaxMode.included => 'Prices already include tax.',
              TaxMode.added => 'Added on items + service, after the discount.',
            },
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _MoneyField extends StatefulWidget {
  const _MoneyField({
    required this.label,
    required this.initial,
    required this.currency,
    required this.onChanged,
    this.warning,
  });

  final String label;
  final Money initial;
  final Currency currency;
  final ValueChanged<Money> onChanged;
  final String? warning;

  @override
  State<_MoneyField> createState() => _MoneyFieldState();
}

class _MoneyFieldState extends State<_MoneyField> {
  late final _controller = TextEditingController(
    text: _textFor(widget.initial),
  );

  static String _textFor(Money value) =>
      value.isZero ? '' : value.toDecimalString();

  /// What the field currently holds, or null while it is half typed ("1.").
  Money? _typed() {
    final text = _controller.text;
    if (text.trim().isEmpty) return Money.zero(widget.currency);
    try {
      return Money.parse(text, widget.currency);
    } on FormatException {
      return null;
    }
  }

  @override
  void didUpdateWidget(_MoneyField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A value set somewhere else (a scanned receipt) shows up in the field.
    // The user's own typing already matches the bill, so it is left alone.
    if (widget.initial != oldWidget.initial && widget.initial != _typed()) {
      _controller.text = _textFor(widget.initial);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _changed(String text) {
    if (text.trim().isEmpty) {
      widget.onChanged(Money.zero(widget.currency));
      return;
    }
    try {
      widget.onChanged(Money.parse(text, widget.currency));
    } on FormatException {
      // e.g. a lone "." while typing; the formatter blocks anything worse.
    }
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      keyboardType: moneyKeyboard,
      inputFormatters: moneyInputFormatters(widget.currency),
      textInputAction: TextInputAction.next,
      onChanged: _changed,
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: moneyHint(widget.currency),
        suffixText: widget.currency.code,
        errorText: widget.warning,
        errorMaxLines: 2,
      ),
    );
  }
}
