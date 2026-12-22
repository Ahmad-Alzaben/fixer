import 'dart:typed_data';

import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/core/theme/app_theme.dart';
import 'package:fixer/core/widgets/money_input.dart';
import 'package:fixer/features/bill/application/bill_editor.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/scan/application/scan_import.dart';
import 'package:fixer/features/scan/domain/receipt_parser.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Check and correct the lines read from a receipt against its photo, choose
/// who had each one, then add them to the bill.
class ScanReviewScreen extends ConsumerStatefulWidget {
  const ScanReviewScreen({required this.receipt, this.photo, super.key});

  final ScannedReceipt receipt;

  /// The scanned photo (encoded image bytes).
  final Uint8List? photo;

  @override
  ConsumerState<ScanReviewScreen> createState() => _ScanReviewScreenState();
}

class _Line {
  _Line(this.key, {String? description, Money? price, this.quantity = 1})
    : description = TextEditingController(text: description),
      price = TextEditingController(text: price?.toDecimalString());

  final int key;
  final TextEditingController description;
  final TextEditingController price;
  final int quantity;
  final Set<String> people = {};
  String? priceError;
  bool missingPeople = false;

  void dispose() {
    description.dispose();
    price.dispose();
  }
}

class _ScanReviewScreenState extends ConsumerState<ScanReviewScreen> {
  var _nextKey = 0;
  late final List<_Line> _lines = [
    for (final l in widget.receipt.lines)
      _Line(
        _nextKey++,
        description: l.description,
        price: l.total,
        quantity: l.quantity,
      ),
  ];
  late bool _useServiceFee = widget.receipt.serviceFee != null;
  late bool _useDeliveryFee = widget.receipt.deliveryFee != null;
  late bool _useDiscount = widget.receipt.discount != null;

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  Money? _parse(_Line line, Bill bill) {
    try {
      return Money.parse(line.price.text, bill.currency);
    } on FormatException {
      return null;
    }
  }

  void _openPhoto(Uint8List photo) {
    // Over the whole app (no bottom navigation), so the photo gets the room.
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => _PhotoScreen(photo: photo),
      ),
    );
  }

  void _addToBill(Bill bill) {
    var valid = true;
    final assigned = <AssignedLine>[];
    for (final line in _lines) {
      final price = _parse(line, bill);
      line.priceError = price == null
          ? 'Not a valid price'
          : price.isZero
          ? 'Enter a price above 0'
          : null;
      line.missingPeople = line.people.isEmpty;
      if (line.priceError != null || line.missingPeople) {
        valid = false;
        continue;
      }
      final description = line.description.text.trim();
      assigned.add(
        AssignedLine(
          price: price!,
          people: line.people,
          description: description.isEmpty ? null : description,
        ),
      );
    }
    if (!valid) {
      setState(() {});
      return;
    }
    Money? use(bool on, Money? value) =>
        on && value != null ? Money(value.minorUnits, bill.currency) : null;
    final receipt = widget.receipt;
    addScannedLines(
      ref.read(billEditorProvider.notifier),
      assigned,
      serviceFee: use(_useServiceFee, receipt.serviceFee),
      deliveryFee: use(_useDeliveryFee, receipt.deliveryFee),
      discount: use(_useDiscount, receipt.discount),
    );
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Added ${assigned.length} '
          '${assigned.length == 1 ? 'line' : 'lines'} to the bill',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bill = ref.watch(billEditorProvider);
    final theme = Theme.of(context);
    final sum = _lines.fold<int>(
      0,
      (s, l) => s + (_parse(l, bill)?.minorUnits ?? 0),
    );
    final receipt = widget.receipt;
    final photo = widget.photo;
    int used(bool on, Money? value) => on ? value?.minorUnits ?? 0 : 0;
    // Lines + the fees and discount being used, to check against the total.
    final adjusted =
        sum +
        used(_useServiceFee, receipt.serviceFee) +
        used(_useDeliveryFee, receipt.deliveryFee) -
        used(_useDiscount, receipt.discount);
    final (compareLabel, compareTo, compareWith) = receipt.subtotal != null
        ? ('Receipt subtotal', receipt.subtotal, sum)
        : ('Receipt total', receipt.total, adjusted);
    final matches = compareTo == null || compareTo.minorUnits == compareWith;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Check receipt'),
        actions: [
          // Always in reach, also when the photo is scrolled away.
          if (photo != null)
            IconButton(
              tooltip: 'Open receipt photo',
              icon: const Icon(Icons.receipt_long_outlined),
              onPressed: () => _openPhoto(photo),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.xl),
        children: [
          if (photo != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Gap.m),
              child: _PhotoCard(photo: photo, onOpen: () => _openPhoto(photo)),
            ),
          Text(
            'Compare each line with the receipt, fix anything misread, '
            'then tap who had it. Several people split a line equally.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          for (final (index, line) in _lines.indexed)
            Padding(
              key: ValueKey('scan-line-${line.key}'),
              padding: const EdgeInsets.only(top: Gap.m),
              child: _LineCard(
                line: line,
                number: index + 1,
                people: bill.people,
                currency: bill.currency,
                onChanged: () => setState(() {}),
                onRemove: () => setState(() {
                  _lines.remove(line);
                  line.dispose();
                }),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('scan-add-line'),
              icon: const Icon(Icons.add),
              label: const Text('Add line'),
              onPressed: () => setState(() => _lines.add(_Line(_nextKey++))),
            ),
          ),
          if (receipt.deliveryFee != null)
            _AmountCheckbox(
              key: const ValueKey('scan-delivery-fee'),
              value: _useDeliveryFee,
              onChanged: (v) => setState(() => _useDeliveryFee = v),
              title:
                  'Use the delivery fee '
                  '${receipt.deliveryFee!.toDecimalString()} ${bill.currency.code}',
              subtitle: "Replaces the bill's delivery fee",
            ),
          if (receipt.discount != null)
            _AmountCheckbox(
              key: const ValueKey('scan-discount'),
              value: _useDiscount,
              onChanged: (v) => setState(() => _useDiscount = v),
              title:
                  'Use the discount '
                  '${receipt.discount!.toDecimalString()} ${bill.currency.code}',
              subtitle: "Replaces the bill's discount",
            ),
          if (receipt.serviceFee != null)
            CheckboxListTile(
              key: const ValueKey('scan-service-fee'),
              contentPadding: EdgeInsets.zero,
              value: _useServiceFee,
              onChanged: (v) => setState(() => _useServiceFee = v ?? false),
              title: Text(
                'Use the service fee '
                '${receipt.serviceFee!.toDecimalString()} ${bill.currency.code}',
              ),
              subtitle: const Text('Replaces the bill\'s service fee'),
            ),
        ],
      ),
      bottomNavigationBar: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.s),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Lines: ${Money(sum, bill.currency)}',
                        key: const ValueKey('scan-sum'),
                        style: theme.textTheme.titleSmall,
                      ),
                      if (receipt.subtotal == null && adjusted != sum)
                        Text(
                          'With fees & discount: '
                          '${Money(adjusted, bill.currency)}',
                          style: theme.textTheme.bodySmall,
                        ),
                      if (compareTo != null)
                        Text(
                          '$compareLabel: ${Money(compareTo.minorUnits, bill.currency)}'
                          '${matches ? '' : ' (check the lines)'}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: matches
                                ? theme.colorScheme.onSurfaceVariant
                                : theme.colorScheme.error,
                          ),
                        ),
                    ],
                  ),
                ),
                FilledButton(
                  key: const ValueKey('scan-add-to-bill'),
                  onPressed: _lines.isEmpty ? null : () => _addToBill(bill),
                  child: const Text('Add to bill'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The scanned photo at the top of the review; a tap opens it large.
class _PhotoCard extends StatelessWidget {
  const _PhotoCard({required this.photo, required this.onOpen});

  final Uint8List photo;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('scan-photo'),
        onTap: onOpen,
        child: Row(
          children: [
            SizedBox(
              width: 96,
              height: 96,
              child: Image.memory(
                photo,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
              ),
            ),
            const SizedBox(width: Gap.m),
            Expanded(
              child: Text(
                'Tap to open the photo and compare it with the lines',
                style: theme.textTheme.bodyMedium,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(Gap.m),
              child: Icon(Icons.zoom_in, color: theme.colorScheme.primary),
            ),
          ],
        ),
      ),
    );
  }
}

/// The whole photo on its own screen: pinch to zoom, drag to move.
class _PhotoScreen extends StatelessWidget {
  const _PhotoScreen({required this.photo});

  final Uint8List photo;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Receipt photo')),
    body: InteractiveViewer(
      maxScale: 8,
      child: SizedBox.expand(
        child: Image.memory(
          photo,
          fit: BoxFit.contain,
          semanticLabel: 'Receipt photo',
        ),
      ),
    ),
  );
}

class _AmountCheckbox extends StatelessWidget {
  const _AmountCheckbox({
    required this.value,
    required this.onChanged,
    required this.title,
    required this.subtitle,
    super.key,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => CheckboxListTile(
    contentPadding: EdgeInsets.zero,
    value: value,
    onChanged: (v) => onChanged(v ?? false),
    title: Text(title),
    subtitle: Text(subtitle),
  );
}

class _LineCard extends StatelessWidget {
  const _LineCard({
    required this.line,
    required this.number,
    required this.people,
    required this.currency,
    required this.onChanged,
    required this.onRemove,
  });

  final _Line line;
  final int number;
  final List<Person> people;
  final Currency currency;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final everyone = people.isNotEmpty && line.people.length == people.length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.m, Gap.xs, Gap.xs, Gap.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Line $number'
                    '${line.quantity > 1 ? ' · ${line.quantity} pieces' : ''}',
                    style: theme.textTheme.labelLarge,
                  ),
                ),
                IconButton(
                  key: ValueKey('scan-remove-${line.key}'),
                  tooltip: 'Remove line $number',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: onRemove,
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: Gap.s),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      key: ValueKey('scan-description-${line.key}'),
                      controller: line.description,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Name (optional)',
                      ),
                    ),
                  ),
                  const SizedBox(width: Gap.s),
                  SizedBox(
                    width: 130,
                    child: TextField(
                      key: ValueKey('scan-price-${line.key}'),
                      controller: line.price,
                      keyboardType: moneyKeyboard,
                      inputFormatters: moneyInputFormatters(currency),
                      onChanged: (_) {
                        line.priceError = null;
                        onChanged();
                      },
                      decoration: InputDecoration(
                        labelText: 'Price',
                        suffixText: currency.code,
                        errorText: line.priceError,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Gap.s),
            Wrap(
              spacing: Gap.s,
              runSpacing: Gap.xs,
              children: [
                FilterChip(
                  key: ValueKey('scan-everyone-${line.key}'),
                  label: const Text('Everyone'),
                  selected: everyone,
                  onSelected: (on) {
                    line.people
                      ..clear()
                      ..addAll(on ? people.map((p) => p.id) : const []);
                    line.missingPeople = false;
                    onChanged();
                  },
                ),
                for (final p in people)
                  FilterChip(
                    key: ValueKey('scan-person-${line.key}-${p.id}'),
                    label: Text(p.name),
                    selected: line.people.contains(p.id),
                    onSelected: (on) {
                      on ? line.people.add(p.id) : line.people.remove(p.id);
                      line.missingPeople = false;
                      onChanged();
                    },
                  ),
              ],
            ),
            if (line.missingPeople)
              Padding(
                padding: const EdgeInsets.only(top: Gap.xs),
                child: Text(
                  'Who had this?',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
