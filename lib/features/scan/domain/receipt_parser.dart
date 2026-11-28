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
    this.total,
  });

  final List<ScannedLine> lines;
  final Money? subtotal;
  final Money? serviceFee;
  final Money? total;
}

/// Reads item lines, the service fee and the totals from recognised text.
///
/// Lines are grouped into rows by position (corrected for tilt). Before
/// the first summary row (Subtotal, Total, Service, VAT, Visa, ...) every
/// row with an amount is an item: its line total is the amount that equals
/// quantity × unit price when the row shows both, otherwise the largest.
/// Summary labels are only recognised in Latin script. Without one, the
/// last priced row that equals the sum of all rows above it (and sits near
/// the end) is taken as the total, and rows after it (paid, change) are
/// dropped.
/// The result is a starting point the user reviews, not a final answer.
ScannedReceipt parseReceipt(List<OcrLine> lines, Currency currency) {
  var items = <ScannedLine>[];
  Money? subtotal, serviceFee, total;
  _Field? pending;
  var inItems = true;
  int itemSum() => items.fold(0, (s, l) => s + l.total.minorUnits);

  // Priced rows of the item part, and whether each showed a quantity.
  final priced = <(ScannedLine, bool)>[];
  void endItems() {
    if (!inItems) return;
    inItems = false;
    // The total is near the end: at most a few rows (paid, change, item
    // count) follow it. An earlier coincidence (1 + 1 = 2, then a 2.000
    // line) must not cut the list short.
    const maxAfterTotal = 5;
    var sum = 0;
    var totalAt = -1;
    for (var k = 0; k < priced.length; k++) {
      final (line, hasQuantity) = priced[k];
      if (k >= 2 &&
          !hasQuantity &&
          line.total.minorUnits == sum &&
          priced.length - k - 1 <= maxAfterTotal) {
        totalAt = k;
      }
      sum += line.total.minorUnits;
    }
    items = [
      for (final (i, (line, _)) in priced.indexed)
        if (totalAt < 0 || i < totalAt) line,
    ];
    if (totalAt >= 0) total ??= priced[totalAt].$1.total;
  }

  void fill(_Field field, Money value) {
    switch (field) {
      case _Field.subtotal:
        subtotal ??= value;
      case _Field.service:
        serviceFee ??= value;
      case _Field.total:
        total ??= value;
    }
  }

  for (final row in _rows(lines)) {
    final tokens = _Token.split(row, currency);
    // A row of bare numbers like "1000 1000" has lost its decimal points.
    if (tokens.every((t) => t.amount == null) &&
        !RegExp('[A-Za-z]').hasMatch(row)) {
      tokens.setAll(0, [
        for (final t in tokens) t.withImpliedDecimals(currency),
      ]);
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
      final field = switch (label) {
        _Label.subtotal => _Field.subtotal,
        _Label.service => _Field.service,
        _ => _Field.total,
      };
      if (largest != null) {
        fill(field, largest);
      } else {
        pending = field;
      }
      continue;
    }

    if (largest == null) continue;
    if (pending != null) {
      fill(pending, largest);
      pending = null;
      continue;
    }
    if (!inItems) continue;

    priced.add((
      _item(tokens, amounts, largest, currency),
      tokens.any((t) => t.integer != null),
    ));
  }
  endItems();

  return ScannedReceipt(
    lines: items,
    subtotal: subtotal,
    serviceFee: serviceFee,
    total: total,
  );
}

enum _Field { subtotal, service, total }

enum _Label { subtotal, service, total, other }

final _subtotal = RegExp(r'sub\s*-?\s*total');
final _total = RegExp(r'\btotal\b');
final _service = RegExp(r'\bservice\b');
final _other = RegExp(
  r'\b(vat|tax|discount|visa|cash|paid|change|card|balance|tip)\b',
);

_Label? _label(String row) {
  final text = row.toLowerCase();
  if (_subtotal.hasMatch(text)) return _Label.subtotal;
  if (_service.hasMatch(text)) return _Label.service;
  if (_other.hasMatch(text)) return _Label.other;
  if (_total.hasMatch(text)) return _Label.total;
  return null;
}

ScannedLine _item(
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
      // A unit price and a count: 0.25 × 7.
      used.add(ints.single.$1);
      quantity = ints.single.$2;
      lineTotal = Money(amounts.single.minorUnits * quantity, currency);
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
  return ScannedLine(
    total: lineTotal,
    quantity: quantity,
    description: RegExp('[A-Za-z]').hasMatch(description) ? description : null,
  );
}

int _pow10(int n) => n == 0 ? 1 : 10 * _pow10(n - 1);

/// Groups lines into rows: lines whose tilt-corrected centres are within
/// half a line height of each other, read left to right.
List<String> _rows(List<OcrLine> lines) {
  if (lines.isEmpty) return const [];
  final slopes = [for (final l in lines) l.slope]..sort();
  final slope = slopes[slopes.length ~/ 2];
  final heights = [for (final l in lines) l.height]..sort();
  final tolerance = heights[heights.length ~/ 2] / 2;
  double level(OcrLine l) => l.centerY - slope * l.centerX;

  final sorted = [...lines]..sort((a, b) => level(a).compareTo(level(b)));
  final rows = <List<OcrLine>>[];
  for (final line in sorted) {
    final current = rows.isEmpty ? null : rows.last;
    if (current != null) {
      final mean =
          current.fold<double>(0, (s, l) => s + level(l)) / current.length;
      if ((level(line) - mean).abs() <= tolerance) {
        current.add(line);
        continue;
      }
    }
    rows.add([line]);
  }
  return [
    for (final row in rows)
      ([
        ...row,
      ]..sort((a, b) => a.left.compareTo(b.left))).map((l) => l.text).join(' '),
  ];
}

class _Token {
  _Token(this.text, this.amount, this.integer, this.isCurrency);

  final String text;
  final Money? amount;
  final int? integer;
  final bool isCurrency;

  static final _edges = RegExp(r'^[\s:;,*()=]+|[\s:;,*()=]+$');
  // Thermal prints often lose a stroke: 1.00C, 1.0O0, l.250.
  static final _amount = RegExp(r'^([\dOoIl]{0,6}\d)[.,]([\dOoCcDIl|]{2,3})$');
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
    final bare = text.replaceFirst(prefix, '');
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
