import 'dart:math';

import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';

/// One line of text the recogniser found, with its box in image pixels.
/// [slope] is the line's tilt (dy/dx), from its corner points.
class OcrLine {
  const OcrLine({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.slope = 0,
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;
  final double slope;

  double get centerX => (left + right) / 2;
  double get centerY => (top + bottom) / 2;
  double get height => bottom - top;
}

/// A priced line read from a receipt. [description] is null when no
/// readable (Latin) name was found.
class ScannedLine {
  const ScannedLine({required this.total, this.quantity = 1, this.description});

  final String? description;
  final int quantity;
  final Money total;
}

class ScannedReceipt {
  const ScannedReceipt({
    required this.lines,
    this.subtotal,
    this.serviceFee,
    this.deliveryFee,
    this.discount,
    this.total,
  });

  final List<ScannedLine> lines;
  final Money? subtotal;
  final Money? serviceFee;

  /// Null when there is none or it is free.
  final Money? deliveryFee;

  /// The discounts still to take off the item prices (a promotion already
  /// included in them is left out when the total shows it).
  final Money? discount;
  final Money? total;
}

/// Reads item lines, fees, discounts and the totals from recognised text.
///
/// Lines are grouped into rows by position (corrected for tilt). Before
/// the first summary row (Subtotal, Total, Service, Delivery, Discount,
/// VAT, Visa, ...) every row with an amount is an item: its line total is
/// the amount that equals quantity × unit price when the row shows both,
/// otherwise the largest. A row of just a count and one amount is read as
/// count + line total, unless the receipt's total says it is a unit price.
///
/// - An add-on row ("↳ 1 × UPGRADE 0.948"), indented under an item, is
///   added to that item's price.
/// - A faint decimal point read as a space ("5 991") still gives 5.991.
/// - A crossed-out original price (delivery apps print it just below the
///   real price, often with the rest of the item's name) is dropped and
///   its text added to the item's name.
/// - Rows of 0.00 (no discount, no tax, nothing left to pay) and the
///   phone's status bar on a screenshot (clock, "0.05 KB/s") are not items.
/// - Summary labels are only recognised in Latin script. Without one, the
///   last priced row that equals the sum of all rows above it (and sits
///   near the end) is taken as the total, and rows after it are dropped.
///   If a misread item breaks that sum, an amount printed three or more
///   times on rows of its own, above every item, is taken instead.
/// - When the total is known, only the discounts that make items + fees −
///   discounts equal it are kept (a promotion already in the prices is
///   listed too on some receipts).
///
/// The result is a starting point the user reviews, not a final answer.
ScannedReceipt parseReceipt(List<OcrLine> lines, Currency currency) {
  var items = <ScannedLine>[];
  Money? subtotal, serviceFee, deliveryFee, total;
  final discounts = <int>[];
  var deliveryFree = false;
  _Field? pending;
  var inItems = true;
  int itemSum() => items.fold(0, (s, l) => s + l.total.minorUnits);

  final (rows, lineHeight) = _rows(lines);

  // Priced rows of the item part: the line, whether the row showed a
  // quantity, its vertical position, and its total if its one amount is a
  // unit price (see [_item]).
  final priced = <(ScannedLine, bool, double, Money?)>[];
  // The amounts that are the only number on their row, with the number of
  // items above them.
  final alone = <(int, int)>[];
  // The unit-price totals of the kept items, until the totals decide.
  var asUnitPrices = <Money?>[];
  // Left edge of the row of the last item, while add-ons below it can still
  // be added to it (null once a row without a price comes between).
  double? itemLeft;
  void endItems() {
    if (!inItems) return;
    inItems = false;
    // The total is near the end: at most a few rows (paid, change, item
    // count) follow it. An earlier coincidence (1 + 1 = 2, then a 2.000
    // line) must not cut the list short.
    const maxAfterTotal = 5;
    int totalRow(bool unitPrices) {
      var sum = 0;
      var totalAt = -1;
      for (var k = 0; k < priced.length; k++) {
        final (line, hasQuantity, _, asUnit) = priced[k];
        if (k >= 2 &&
            !hasQuantity &&
            line.total.minorUnits == sum &&
            priced.length - k - 1 <= maxAfterTotal) {
          totalAt = k;
        }
        sum += ((unitPrices ? asUnit : null) ?? line.total).minorUnits;
      }
      return totalAt;
    }

    // Subtotal, total and paid all show the same amount, but an item was
    // missed or misread, so the sum doesn't find it.
    int repeatedTotalRow() {
      for (final (at, amount) in alone) {
        if (at >= 2 &&
            alone.where((a) => a.$2 == amount).length >= 3 &&
            priced.take(at).every((p) => p.$1.total.minorUnits < amount)) {
          return at;
        }
      }
      return -1;
    }

    var totalAt = totalRow(false);
    var unitPrices = false;
    if (totalAt < 0 && priced.any((p) => p.$4 != null)) {
      totalAt = totalRow(true);
      unitPrices = totalAt >= 0;
    }
    final bySum = totalAt >= 0;
    if (!bySum) totalAt = repeatedTotalRow();
    final kept = [
      for (final (i, p) in priced.indexed)
        if (totalAt < 0 || i < totalAt) p,
    ];
    items = [
      for (final (line, _, _, asUnit) in kept)
        unitPrices && asUnit != null
            ? ScannedLine(
                total: asUnit,
                quantity: line.quantity,
                description: line.description,
              )
            : line,
    ];
    // Decided by the sum row; otherwise by the labelled totals at the end.
    asUnitPrices = bySum ? [] : [for (final p in kept) p.$4];
    if (totalAt >= 0) total ??= priced[totalAt].$1.total;
  }

  void fill(_Field field, Money value) {
    switch (field) {
      case _Field.subtotal:
        subtotal ??= value;
      case _Field.service:
        serviceFee ??= value;
      case _Field.delivery:
        deliveryFee ??= value;
      case _Field.discount:
        discounts.add(value.minorUnits);
      case _Field.total:
        total ??= value;
    }
  }

  double gapToNextPrice(int index) {
    for (final (row, level, _) in rows.skip(index + 1)) {
      if (_Token.split(row, currency).any((t) => t.amount != null)) {
        return level - rows[index].$2;
      }
    }
    return double.infinity;
  }

  for (final (index, (row, level, left)) in rows.indexed) {
    final tokens = _Token.split(row, currency);
    // A row of bare numbers like "1000 1000" has lost its decimal points.
    if (tokens.every((t) => t.amount == null) &&
        !RegExp('[A-Za-z]').hasMatch(row)) {
      tokens.setAll(0, [
        for (final t in tokens) t.withImpliedDecimals(currency),
      ]);
    }
    // A faint decimal point read as a space: "5 991" is 5.991.
    if (tokens.every((t) => t.amount == null)) {
      final joined = _Token.joinSplitAmount(tokens, currency);
      if (joined != null) {
        tokens.replaceRange(tokens.length - 2, tokens.length, [joined]);
      }
    }
    final amounts = [
      for (final t in tokens)
        if (t.amount != null) t.amount!,
    ];
    final largest = amounts.isEmpty
        ? null
        : amounts.reduce((a, b) => a.minorUnits >= b.minorUnits ? a : b);
    final label = _label(row);

    if (label != null) {
      // Header text before the first item ("Cash Customer", "Tax no.")
      // is not a summary.
      if (inItems && priced.isEmpty) continue;
      endItems();
      if (label == _Label.other) {
        // e.g. "Visa 14.250": the amount paid is the total when it matches.
        if (largest != null && items.isNotEmpty) {
          if (largest.minorUnits == itemSum()) total ??= largest;
        }
        continue;
      }
      if (label == _Label.delivery && _free.hasMatch(row.toLowerCase())) {
        // "Delivery fee FREE" (a crossed-out fee may follow).
        deliveryFree = true;
        continue;
      }
      final field = switch (label) {
        _Label.subtotal => _Field.subtotal,
        _Label.service => _Field.service,
        _Label.delivery => _Field.delivery,
        _Label.discount => _Field.discount,
        _ => _Field.total,
      };
      if (largest != null) {
        fill(field, largest);
      } else {
        pending = field;
      }
      continue;
    }

    final addOn = _addOn.hasMatch(row);
    if (largest == null) {
      // An item whose price was not read: its add-ons must not go to the
      // item before it. Option rows ("• 1 × MEDIUM WELL") keep it open.
      if (!addOn && RegExp('[A-Za-z]').hasMatch(row)) itemLeft = null;
      continue;
    }
    if (pending != null) {
      fill(pending, largest);
      pending = null;
      continue;
    }
    if (!inItems) continue;
    // Never something to split: "Discount 0.00", "Tax 0.00" (Arabic labels).
    if (largest.minorUnits == 0) {
      if (!addOn) itemLeft = null;
      continue;
    }
    // The date and time at the top, or a phone's status bar.
    if (priced.isEmpty && _clock.hasMatch(row)) continue;

    final (line, asUnitPrice) = _item(tokens, amounts, largest, currency);
    final hasQuantity = tokens.any((t) => t.integer != null);
    final parentLeft = itemLeft;
    if (addOn && parentLeft != null && left > parentLeft + lineHeight) {
      // "↳ 2 × UPGRADE 1.897" under "2 BACON ASH 12.931": part of that item.
      final (item, itemHasQuantity, _, itemAsUnit) = priced.last;
      priced.last = (
        ScannedLine(
          total: item.total + line.total,
          quantity: item.quantity,
          description: item.description,
        ),
        itemHasQuantity,
        level,
        itemAsUnit == null
            ? null
            : itemAsUnit +
                  Money(line.total.minorUnits * item.quantity, currency),
      );
      continue;
    }
    if (priced.isNotEmpty) {
      final (previous, previousHasQuantity, previousLevel, previousAsUnit) =
          priced.last;
      // Delivery apps print the crossed-out original price right under the
      // real one: higher, close below a named item, no quantities, and
      // followed by a gap before the next item (each item is a block).
      // Evenly spaced rows are separate items, whatever their prices.
      final gapAbove = level - previousLevel;
      final gapBelow = index + 1 < rows.length
          ? rows[index + 1].$2 - level
          : double.infinity;
      // In a cart the item's note and count ("- 2 +") follow right below, so
      // there the next price has to be far away.
      final inCart =
          tokens.any((t) => t.isCurrency) &&
          rows.skip(index + 1).any((r) => _countOnly.hasMatch(r.$1)) &&
          gapAbove <= 2.5 * lineHeight &&
          gapToNextPrice(index) >= 3 * gapAbove;
      final crossedOut =
          previous.description != null &&
          !previousHasQuantity &&
          !hasQuantity &&
          largest.minorUnits > previous.total.minorUnits &&
          (gapAbove <= 2 * lineHeight && gapBelow >= 2 * gapAbove || inCart);
      if (crossedOut) {
        final more = line.description;
        priced.last = (
          more == null
              ? previous
              : ScannedLine(
                  total: previous.total,
                  quantity: previous.quantity,
                  description: '${previous.description} $more',
                ),
          previousHasQuantity,
          level,
          previousAsUnit,
        );
        continue;
      }
    }
    if (amounts.length == 1 && !hasQuantity) {
      alone.add((priced.length, largest.minorUnits));
    }
    priced.add((line, hasQuantity, level, asUnitPrice));
    itemLeft = left;
  }
  endItems();

  final fees =
      (serviceFee?.minorUnits ?? 0) +
      (deliveryFree ? 0 : deliveryFee?.minorUnits ?? 0);

  // A count and one amount: read the amount as a unit price only when that
  // brings the items closer to the subtotal (or the total less fees).
  final target =
      subtotal?.minorUnits ?? (total == null ? null : total!.minorUnits - fees);
  if (target != null && asUnitPrices.any((m) => m != null)) {
    final asUnit = [
      for (final (i, line) in items.indexed)
        asUnitPrices[i] == null
            ? line
            : ScannedLine(
                total: asUnitPrices[i]!,
                quantity: line.quantity,
                description: line.description,
              ),
    ];
    int off(List<ScannedLine> ls) =>
        (ls.fold(0, (s, l) => s + l.total.minorUnits) - target).abs();
    if (off(asUnit) < off(items)) items = asUnit;
  }
  final discount = _discountToApply(
    discounts,
    total == null ? null : total!.minorUnits - itemSum() - fees,
  );
  return ScannedReceipt(
    lines: items,
    subtotal: subtotal,
    serviceFee: serviceFee,
    deliveryFee: deliveryFree ? null : deliveryFee,
    discount: discount == 0 ? null : Money(discount, currency),
    total: total,
  );
}

/// The discounts to apply. When the receipt's total is known, [expected] is
/// the discount it implies (items + fees − total, negated); the subset of
/// [discounts] adding up to it is used. Otherwise all of them.
int _discountToApply(List<int> discounts, int? expected) {
  final all = discounts.fold(0, (a, b) => a + b);
  if (expected == null || discounts.length > 10) return all;
  final want = -expected;
  for (var mask = 0; mask < 1 << discounts.length; mask++) {
    var sum = 0;
    for (var i = 0; i < discounts.length; i++) {
      if (mask & (1 << i) != 0) sum += discounts[i];
    }
    if (sum == want) return sum;
  }
  return all;
}

enum _Field { subtotal, service, delivery, discount, total }

enum _Label { subtotal, service, delivery, discount, total, other }

final _subtotal = RegExp(r'sub\s*-?\s*total');
// Totals that are not the amount to pay (before discounts).
final _otherTotal = RegExp(r'(basket|items?)\s*total');
final _total = RegExp(r'\btotal\b');
final _service = RegExp(r'\bservice\b');
final _delivery = RegExp(r'\bdelivery\b');
final _discount = RegExp(r'\b(discount|promo\w*|coupon|voucher)\b');
final _clock = RegExp(r'\b\d{1,2}:\d{2}\b');
// A cart's count buttons, the icons read as anything: "- 2 +", "W 1 +", "1".
final _countOnly = RegExp(r'^(\D\s*)?\d{1,2}(\s*\D)?$');
final _free = RegExp(r'\bfree\b');
// "1 × UPGRADE", "2x CHEESE": an add-on or option printed under an item.
final _addOn = RegExp(r'\d\s*[xX×*]\s*[A-Za-z]');
final _other = RegExp(r'\b(vat|tax|visa|cash|paid|change|card|balance|tip)\b');

_Label? _label(String row) {
  final text = row.toLowerCase();
  if (_subtotal.hasMatch(text)) return _Label.subtotal;
  if (_service.hasMatch(text)) return _Label.service;
  if (_delivery.hasMatch(text)) return _Label.delivery;
  if (_discount.hasMatch(text)) return _Label.discount;
  if (_otherTotal.hasMatch(text)) return _Label.other;
  if (_other.hasMatch(text)) return _Label.other;
  if (_total.hasMatch(text)) return _Label.total;
  return null;
}

/// The row as an item, and for a row of just a count and one amount, the
/// line total if that amount is a unit price instead.
(ScannedLine, Money?) _item(
  List<_Token> tokens,
  List<Money> amounts,
  Money largest,
  Currency currency,
) {
  // Quantity candidates: whole numbers, and amounts like 1.00 / 3.000.
  final scale = _pow10(currency.minorDigits);
  final candidates = [
    for (final t in tokens)
      if (t.integer != null && t.integer! >= 1 && t.integer! <= 999)
        (t, t.integer!)
      else if (t.amount != null &&
          t.amount!.minorUnits > 0 &&
          t.amount!.minorUnits % scale == 0 &&
          t.amount!.minorUnits ~/ scale <= 999)
        (t, t.amount!.minorUnits ~/ scale),
  ];

  // quantity × unit = line total, all three on the row.
  (_Token, int, Money)? best;
  for (final (qToken, q) in candidates) {
    final others = [
      for (final t in tokens)
        if (t.amount != null && !identical(t, qToken)) t.amount!,
    ];
    for (final unit in others) {
      for (final line in others) {
        if (unit.minorUnits == 0) continue;
        // One amount as both unit and line total only with a plain count
        // ("1 1.990"); "1.000 0.200" is a line total and a unit price.
        if (identical(unit, line) &&
            (others.length > 1 || qToken.integer == null)) {
          continue;
        }
        if (unit.minorUnits * q != line.minorUnits) continue;
        if (best == null || line.minorUnits > best.$3.minorUnits) {
          best = (qToken, q, line);
        }
      }
    }
  }

  final used = <_Token>{};
  int quantity;
  Money lineTotal;
  Money? asUnitPrice;
  if (best != null) {
    used.add(best.$1);
    quantity = best.$2;
    lineTotal = best.$3;
  } else {
    final ints = [
      for (final (t, q) in candidates)
        if (t.integer != null && q <= 99) (t, q),
    ];
    if (amounts.length == 1 && ints.length == 1) {
      // A count and one amount: usually the line total ("4 Fries 13.79"),
      // sometimes a unit price (0.25 × 7). The totals decide later.
      used.add(ints.single.$1);
      quantity = ints.single.$2;
      lineTotal = amounts.single;
      if (quantity > 1) {
        asUnitPrice = Money(amounts.single.minorUnits * quantity, currency);
      }
    } else {
      quantity = 1;
      lineTotal = largest;
    }
  }

  final words = [
    for (final t in tokens)
      if (t.amount == null && t.integer == null && !used.contains(t))
        if (!t.isCurrency) t.text,
  ];
  final description = words.join(' ').trim();
  return (
    ScannedLine(
      total: lineTotal,
      quantity: quantity,
      description: RegExp('[A-Za-z]').hasMatch(description)
          ? description
          : null,
    ),
    asUnitPrice,
  );
}

int _pow10(int n) => n == 0 ? 1 : 10 * _pow10(n - 1);

/// Groups lines into rows: lines whose tilt-corrected centres are within
/// half a line height of each other, read left to right. Returns each row's
/// text, vertical position and left edge, and the median line height.
(List<(String, double, double)>, double) _rows(List<OcrLine> lines) {
  if (lines.isEmpty) return (const [], 0);
  final heights = [for (final l in lines) l.height]..sort();
  final lineHeight = heights[heights.length ~/ 2];
  final slope = _tilt(lines, lineHeight);
  double level(OcrLine l) => l.centerY - slope * l.centerX;
  double mean(List<OcrLine> row) =>
      row.fold<double>(0, (s, l) => s + level(l)) / row.length;

  final sorted = [...lines]..sort((a, b) => level(a).compareTo(level(b)));
  final rows = <List<OcrLine>>[];
  for (final line in sorted) {
    final current = rows.isEmpty ? null : rows.last;
    if (current != null &&
        (level(line) - mean(current)).abs() <= lineHeight / 2) {
      current.add(line);
      continue;
    }
    rows.add([line]);
  }
  return (
    [
      for (final row in rows)
        (
          ([...row]..sort((a, b) => a.left.compareTo(b.left)))
              .map((l) => l.text)
              .join(' '),
          mean(row),
          row.map((l) => l.left).reduce((a, b) => a < b ? a : b),
        ),
    ],
    lineHeight,
  );
}

/// The photo's tilt: of the slopes the lines report, the one at which the
/// text covers the least height, so that the columns of a row line up. (The
/// box of a short number often comes back level on a tilted photo, so a
/// median of the slopes can say 0.)
double _tilt(List<OcrLine> lines, double lineHeight) {
  double covered(double slope) {
    final levels = [for (final l in lines) l.centerY - slope * l.centerX]
      ..sort();
    var sum = 0.0;
    for (var i = 1; i < levels.length; i++) {
      sum += min(levels[i] - levels[i - 1], lineHeight);
    }
    return sum;
  }

  var best = 0.0;
  var least = covered(0);
  for (final slope in {for (final l in lines) l.slope}) {
    final height = covered(slope);
    if (height < least) (best, least) = (slope, height);
  }
  return best;
}

class _Token {
  _Token(this.text, this.amount, this.integer, this.isCurrency);

  final String text;
  final Money? amount;
  final int? integer;
  final bool isCurrency;

  static final _edges = RegExp(r'^[\s:;,*()=]+|[\s:;,*()=]+$');
  // Thermal prints often lose a stroke in the decimals: 1.00C, 1.0O0.
  static final _amount = RegExp(r'^(\d{1,7})[.,]([\dOoCcDIl|]{2,3})$');
  // ... or the decimal point itself, with a misread digit: 500C, L000.
  static final _noPoint = RegExp(r'^[\dOoCcDIlL|]+$');
  static final _integer = RegExp(r'^\d{1,6}$');
  static final _currencyWords = {
    for (final c in Currency.supported) c.code.toLowerCase(),
    'jd',
    r'$',
  };

  static List<_Token> split(String row, Currency currency) => [
    for (final raw in row.split(RegExp(r'\s+')))
      if (raw.isNotEmpty) _parse(raw, currency),
  ];

  static _Token _parse(String raw, Currency currency) {
    var text = raw.replaceAll(_edges, '');
    // A currency stuck to the amount: JOD6.018, $0.50.
    final prefix = RegExp(r'^(jod|jd|usd|\$)', caseSensitive: false);
    final bare = text.replaceFirst(prefix, '').replaceFirst(RegExp('^-'), '');
    final isCurrency = _currencyWords.contains(text.toLowerCase());
    final match = _amount.firstMatch(bare);
    Money? amount;
    if (match != null) {
      try {
        amount = Money.parse(
          '${_digits(match[1]!)}.${_digits(match[2]!)}',
          currency,
        );
      } on FormatException {
        amount = null; // e.g. 3 decimals for a 2-decimal currency
      }
    } else if (_looksLikeAmountWithoutPoint(bare, currency)) {
      amount = _withPoint(_digits(bare), currency);
    }
    if (text.isEmpty) text = raw;
    return _Token(
      text,
      amount,
      amount == null && _integer.hasMatch(bare) ? int.parse(bare) : null,
      isCurrency,
    );
  }

  /// The last two tokens as one amount when they are its whole part and
  /// exactly the currency's decimals ("5", "991" → 5.991 JOD).
  static _Token? joinSplitAmount(List<_Token> tokens, Currency currency) {
    if (currency.minorDigits == 0 || tokens.length < 2) return null;
    final whole = tokens[tokens.length - 2].text;
    final fraction = tokens.last.text;
    if (!RegExp(r'^\d{1,7}$').hasMatch(whole) ||
        !RegExp('^\\d{${currency.minorDigits}}\$').hasMatch(fraction)) {
      return null;
    }
    final text = '$whole.$fraction';
    return _Token(text, Money.parse(text, currency), null, false);
  }

  static String _digits(String s) =>
      s.replaceAll(RegExp('[OoCcD]'), '0').replaceAll(RegExp('[IlL|]'), '1');

  /// One more character than the currency's decimals, with a misread digit
  /// (a letter) in it: 500C → 5.000. Plain numbers like 2108 stay numbers.
  static bool _looksLikeAmountWithoutPoint(String s, Currency currency) =>
      currency.minorDigits > 0 &&
      s.length == currency.minorDigits + 1 &&
      _noPoint.hasMatch(s) &&
      RegExp(r'\d').hasMatch(s) &&
      RegExp('[A-Za-z|]').hasMatch(s);

  static Money? _withPoint(String digits, Currency currency) {
    final cut = digits.length - currency.minorDigits;
    try {
      return Money.parse(
        '${digits.substring(0, cut)}.${digits.substring(cut)}',
        currency,
      );
    } on FormatException {
      return null;
    }
  }

  /// This number read as an amount whose decimal point was lost (1000 →
  /// 1.000 JOD). Only numbers one digit longer than the currency's decimals.
  _Token withImpliedDecimals(Currency currency) {
    final n = integer;
    if (n == null ||
        currency.minorDigits == 0 ||
        text.length != currency.minorDigits + 1) {
      return this;
    }
    return _Token(text, _withPoint(text, currency), null, isCurrency);
  }
}
