import 'package:fixer/core/money/allocation.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/core/theme/app_theme.dart';
import 'package:fixer/core/widgets/money_input.dart';
import 'package:fixer/features/bill/application/bill_editor.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Add a shared item ([item] null) or edit one: price, description, who
/// shares it and, with "Uneven parts" on, how many parts each person takes.
Future<void> showSharedItemDialog(
  BuildContext context,
  WidgetRef ref, {
  SharedItem? item,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _SharedItemDialog(ref: ref, item: item),
  );
}

class _SharedItemDialog extends StatefulWidget {
  const _SharedItemDialog({required this.ref, this.item});

  final WidgetRef ref;
  final SharedItem? item;

  @override
  State<_SharedItemDialog> createState() => _SharedItemDialogState();
}

class _SharedItemDialogState extends State<_SharedItemDialog> {
  late final Bill _bill = widget.ref.read(billEditorProvider);
  late final _description = TextEditingController(
    text: widget.item?.description,
  );
  late final _price = TextEditingController(
    text: widget.item?.price.toDecimalString(),
  );

  /// Person id → parts, for the people ticked. New items: everyone, 1 each.
  late final Map<String, int> _parts = widget.item != null
      ? {...widget.item!.shares}
      : {for (final p in _bill.people) p.id: 1};
  late bool _uneven = _parts.values.any((p) => p != 1);
  String? _priceError;
  String? _peopleError;

  @override
  void dispose() {
    _description.dispose();
    _price.dispose();
    super.dispose();
  }

  BillEditor get _editor => widget.ref.read(billEditorProvider.notifier);

  Money? get _parsedPrice {
    try {
      return Money.parse(_price.text, _bill.currency);
    } on FormatException {
      return null;
    }
  }

  void _save() {
    final price = _parsedPrice;
    setState(() {
      _priceError = price == null
          ? 'Not a valid price'
          : price.isZero
          ? 'Enter a price above 0'
          : null;
      _peopleError = _parts.isEmpty ? 'Pick at least one person' : null;
    });
    if (_priceError != null || _peopleError != null) return;
    final item = widget.item;
    if (item == null) {
      _editor.addSharedItem(price!, _parts, description: _description.text);
    } else {
      _editor.updateSharedItem(
        item.id,
        price: price,
        shares: _parts,
        description: _description.text,
      );
    }
    Navigator.pop(context);
  }

  /// Each ticked person's amount for the price typed so far, split the same
  /// way the bill does (largest remainder, ties to the person listed first).
  Map<String, Money> _preview() {
    final price = _parsedPrice;
    if (price == null || _parts.isEmpty) return const {};
    final ids = [
      for (final p in _bill.people)
        if (_parts.containsKey(p.id)) p.id,
    ];
    final amounts = const ProportionalAllocation().allocate(price.minorUnits, [
      for (final id in ids) _parts[id]!,
    ]);
    return {
      for (var i = 0; i < ids.length; i++)
        ids[i]: Money(amounts[i], _bill.currency),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currency = _bill.currency;
    final preview = _preview();
    return AlertDialog(
      title: Text(widget.item == null ? 'Add shared item' : 'Edit shared item'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('shared-description'),
            controller: _description,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Description (optional)',
            ),
          ),
          const SizedBox(height: Gap.m),
          TextField(
            key: const ValueKey('shared-price'),
            controller: _price,
            autofocus: widget.item == null,
            keyboardType: moneyKeyboard,
            inputFormatters: moneyInputFormatters(currency),
            onChanged: (_) => setState(() => _priceError = null),
            decoration: InputDecoration(
              labelText: 'Price',
              hintText: moneyHint(currency),
              suffixText: currency.code,
              errorText: _priceError,
            ),
          ),
          const SizedBox(height: Gap.m),
          SwitchListTile(
            key: const ValueKey('shared-uneven'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Uneven parts'),
            subtitle: const Text('e.g. 4 of 7 pieces for one person'),
            value: _uneven,
            onChanged: (on) => setState(() {
              _uneven = on;
              if (!on) _parts.updateAll((_, _) => 1);
            }),
          ),
          Text('Shared by', style: theme.textTheme.labelLarge),
          if (_peopleError != null)
            Text(
              _peopleError!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          for (final person in _bill.people)
            _SharerRow(
              person: person,
              parts: _parts[person.id],
              uneven: _uneven,
              amount: preview[person.id],
              onTicked: (ticked) => setState(() {
                if (ticked) {
                  _parts[person.id] = 1;
                  _peopleError = null;
                } else {
                  _parts.remove(person.id);
                }
              }),
              onStep: (step) => setState(() {
                // Applied to the current count, so quick taps all count.
                final parts = (_parts[person.id] ?? 1) + step;
                if (parts >= 1 && parts <= 99) _parts[person.id] = parts;
              }),
            ),
        ],
      ),
      actions: [
        if (widget.item != null)
          TextButton(
            onPressed: () {
              _editor.removeSharedItem(widget.item!.id);
              Navigator.pop(context);
            },
            child: Text(
              'Delete',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

class _SharerRow extends StatelessWidget {
  const _SharerRow({
    required this.person,
    required this.parts,
    required this.uneven,
    required this.amount,
    required this.onTicked,
    required this.onStep,
  });

  final Person person;

  /// Null when the person doesn't share the item.
  final int? parts;
  final bool uneven;
  final Money? amount;
  final ValueChanged<bool> onTicked;

  /// +1 or -1 parts.
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final parts = this.parts;
    return Row(
      children: [
        Expanded(
          child: CheckboxListTile(
            key: ValueKey('sharer-${person.id}'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: parts != null,
            onChanged: (v) => onTicked(v ?? false),
            title: Text(person.name, overflow: TextOverflow.ellipsis),
            subtitle: amount == null
                ? null
                : Text(
                    amount!.toDecimalString(),
                    style: theme.textTheme.bodySmall,
                  ),
          ),
        ),
        if (uneven && parts != null) ...[
          IconButton(
            key: ValueKey('fewer-${person.id}'),
            tooltip: 'Fewer parts for ${person.name}',
            icon: const Icon(Icons.remove),
            onPressed: parts > 1 ? () => onStep(-1) : null,
          ),
          Text('$parts', style: theme.textTheme.titleMedium),
          IconButton(
            key: ValueKey('more-${person.id}'),
            tooltip: 'More parts for ${person.name}',
            icon: const Icon(Icons.add),
            onPressed: parts < 99 ? () => onStep(1) : null,
          ),
        ],
      ],
    );
  }
}
