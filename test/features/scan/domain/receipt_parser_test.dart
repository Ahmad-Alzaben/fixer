import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/features/scan/domain/receipt_parser.dart';
import 'package:flutter_test/flutter_test.dart';

Money jod(String s) => Money.parse(s, Currency.jod);

/// Builds OCR lines for a receipt photographed straight on: each row is a
/// list of column texts, laid out left to right, 40 px apart vertically.
/// [slope] tilts the photo (dy/dx), as a hand-held shot would.
List<OcrLine> rows(List<List<String>> rows, {double slope = 0}) => [
  for (final (r, row) in rows.indexed)
    for (final (c, text) in row.indexed)
      OcrLine(
        text: text,
        left: 20.0 + c * 200,
        right: 20.0 + c * 200 + 150,
        top: 100.0 + r * 40 + slope * (20 + c * 200),
        bottom: 130.0 + r * 40 + slope * (20 + c * 200),
        slope: slope,
      ),
];

List<(String?, int, String)> summary(ScannedReceipt r) => [
  for (final l in r.lines)
    (l.description, l.quantity, l.total.toDecimalString()),
];

void main() {
  test('restaurant receipt: items, service fee, subtotal and total', () {
    final r = parseReceipt(
      rows([
        ['Order# 38'],
        ['Printed At: 2026/02/12 11:46:28 PM'],
        ['Qty', 'Item', 'Price'],
        ['1', 'Combo #5', 'JOD 6.018'],
        ['1', 'Combo #9', 'JOD 6.018'],
        ['JOD 1.388'],
        ['1', 'Combo #4', 'JOD 5.520'],
        ['JOD 1.388'],
        ['Subtotal', 'JOD 20.333'],
        ['Service Fee', 'JOD 0.508'],
        ['VAT 8(8.0%)', 'JOD 1.445'],
        ['Total', 'JOD 22.300'],
        ['Products Count 3'],
      ]),
      Currency.jod,
    );
    expect(summary(r), [
      ('Combo #5', 1, '6.018'),
      ('Combo #9', 1, '6.018'),
      (null, 1, '1.388'),
      ('Combo #4', 1, '5.520'),
      (null, 1, '1.388'),
    ]);
    expect(r.subtotal, jod('20.333'));
    expect(r.serviceFee, jod('0.508'));
    expect(r.total, jod('22.300'));
  });

  test('RTL table (total, unit, qty 1.00, code): total = sum of lines', () {
    final r = parseReceipt(
      rows([
        ['01/02/2025', '16:35'],
        ['21304', '40115828'],
        ['5.25', '5.25', '1.00', '2108'],
        ['5.25', '5.25', '1.00', '2001'],
        ['3.75', '3.75', '1.00', '2002'],
        ['Visa', '14.250', '0.000'],
        ['12.284'],
        ['0'],
        ['1.966'],
        ['14.250'],
      ]),
      Currency.jod,
    );
    expect(r.lines.map((l) => l.total), [
      jod('5.25'),
      jod('5.25'),
      jod('3.75'),
    ]);
    expect(r.lines.map((l) => l.quantity), [1, 1, 1]);
    expect(r.total, jod('14.25'));
    expect(r.serviceFee, isNull);
  });

  test('a unit price below 1 is not mistaken for the qty 1.00 column', () {
    final r = parseReceipt(
      rows([
        ['0.50', '0.50', '1.00'],
        ['0.75', '0.25', '3.00'],
      ]),
      Currency.jod,
    );
    expect(summary(r), [(null, 1, '0.500'), (null, 3, '0.750')]);
  });

  test(
    'supermarket: thermal misreads, qty x unit, Arabic-only total label',
    () {
      final r = parseReceipt(
        rows([
          ['(01)'],
          ['1.00C', '1', '1.000'],
          ['(04)'],
          ['1.002', '3', '0.334'],
          ['1.00C', '5', '0.200'],
          ['3.00C', '2', '1.500'],
          ['16 :'],
          ['6.002 :'],
          ['6.002'],
        ]),
        Currency.jod,
      );
      expect(summary(r), [
        (null, 1, '1.000'),
        (null, 3, '1.002'),
        (null, 5, '1.000'),
        (null, 2, '3.000'),
      ]);
      expect(r.total, jod('6.002'));
    },
  );

  test('two equal items in a row are both kept, not read as a total', () {
    final r = parseReceipt(
      rows([
        ['1', 'Tea', '1.600'],
        ['1', 'Tea', '1.600'],
        ['3.200'],
      ]),
      Currency.jod,
    );
    expect(r.lines.length, 2);
    expect(r.total, jod('3.2'));
  });

  test('price label: unit price x count, total on the row below its label', () {
    final r = parseReceipt(
      rows([
        ['213', 'Price\$/pcs', 'Countpcs'],
        ['0.25', '7'],
        ['2026.11.27', 'Total \$'],
        ['1.75'],
        ['Production Date', 'Expiry Date'],
        ['2026.11.27', '2026.11.30'],
      ]),
      Currency.jod,
    );
    expect(summary(r), [(null, 7, '1.750')]);
    expect(r.total, jod('1.75'));
  });

  test('a tilted photo still groups each row', () {
    // 3° tilt: the right column sits ~10 px lower than the left, a quarter
    // of the row spacing, so naive grouping by y would mix rows up.
    final r = parseReceipt(
      rows([
        ['1', 'Combo #5', 'JOD 6.018'],
        ['1', 'Combo #9', 'JOD 5.000'],
        ['Total', 'JOD 11.018'],
      ], slope: 0.05),
      Currency.jod,
    );
    expect(summary(r), [('Combo #5', 1, '6.018'), ('Combo #9', 1, '5.000')]);
    expect(r.total, jod('11.018'));
  });

  test('amounts with more decimals than the currency are ignored', () {
    final r = parseReceipt(
      rows([
        ['Coffee', '3.50'],
        ['Cake', '1.234'],
      ]),
      Currency.usd,
    );
    expect(r.lines.map((l) => l.total), [Money.parse('3.50', Currency.usd)]);
  });

  test('nothing priced gives an empty receipt', () {
    final r = parseReceipt(
      rows([
        ['Thank you'],
        ['20/10/2026'],
      ]),
      Currency.jod,
    );
    expect(r.lines, isEmpty);
    expect(r.total, isNull);
  });

  test('real ML Kit output: supermarket receipt with thermal misreads', () {
    // Recorded on the emulator from one of the owner's sample photos (16
    // lines, Arabic names, blue pen marks over most quantities). Store and
    // invoice identifiers removed. (left, top, right, bottom, slope, text)
    const recorded = [
      (226, 362, 283, 392, 0.000, 'L000'),
      (225, 427, 285, 449, 0.000, '1000'),
      (222, 494, 282, 510, 0.000, 'D000'),
      (218, 533, 278, 547, 0.000, '1.002'),
      (224, 590, 277, 610, 0.000, '1.00C'),
      (220, 655, 280, 678, 0.000, '500C'),
      (231, 718, 287, 736, 0.000, '3.00C'),
      (231, 771, 283, 794, -0.078, '1.50C'),
      (234, 835, 292, 853, 0.000, '3.50C'),
      (243, 896, 297, 918, 0.000, '3.250'),
      (246, 959, 296, 977, 0.000, '0.25C'),
      (244, 1018, 295, 1040, -0.059, '0.25C'),
      (251, 1085, 295, 1107, 0.000, '0.50C'),
      (240, 1150, 293, 1168, 0.000, '1.990'),
      (241, 1208, 300, 1231, 0.000, '6990'),
      (241, 1266, 297, 1286, 0.000, '2.00C'),
      (367, 177, 576, 210, -0.029, 'Cash Customer /0'),
      (381, 531, 389, 546, 0.000, '3'),
      (439, 421, 498, 441, 0.000, '1000'),
      (373, 439, 751, 476, -0.032, '16 yli Äij is ) (03'),
      (437, 486, 498, 500, 0.000, '2.000'),
      (392, 499, 752, 525, -0.014, 'ElaisglaGis (04'),
      (446, 528, 502, 543, 0.000, '0.334'),
      (438, 585, 502, 605, -0.016, '0.200'),
      (337, 604, 768, 645, -0.026, '•ajasi Jisie sils (06'),
      (382, 647, 504, 680, -0.016, '1 5,000'),
      (444, 711, 500, 732, -0.071, '1.500'),
      (450, 772, 502, 789, 0.000, '0.750'),
      (441, 824, 501, 848, -0.068, '3.500'),
      (398, 883, 502, 915, -0.038, '1 3.250'),
      (388, 945, 501, 981, -0.081, '1 0.250'),
      (328, 972, 744, 1010, -0.024, '3Jlia ye yala (12'),
      (446, 1011, 503, 1035, -0.053, '0.250'),
      (447, 1076, 506, 1101, -0.086, '0.250'),
      (386, 1094, 745, 1140, -0.050, '240 Aayslly a js j (14'),
      (402, 1137, 512, 1173, -0.074, '1 1990'),
      (646, 548, 760, 576, -0.026, 'isy (05'),
      (454, 1203, 507, 1223, -0.077, '6.990'),
      (449, 1264, 508, 1283, 0.000, '2.000'),
      (562, 1159, 742, 1192, -0.028, 'JylwS (15'),
      (590, 1319, 709, 1348, -0.025, '16: yall'),
      (538, 1357, 629, 1380, 0.000, '34.232 :'),
      (541, 1391, 631, 1414, 0.000, '34.232 :'),
      (557, 1491, 646, 1525, 0.011, '34232:'),
    ];
    final r = parseReceipt([
      for (final (l, t, rt, b, s, text) in recorded)
        OcrLine(
          text: text,
          left: l.toDouble(),
          top: t.toDouble(),
          right: rt.toDouble(),
          bottom: b.toDouble(),
          slope: s,
        ),
    ], Currency.jod);
    expect(r.lines.map((l) => l.total.toDecimalString()), [
      '1.000',
      '1.000',
      '2.000',
      '1.002',
      '1.000',
      '5.000',
      '3.000',
      '1.500',
      '3.500',
      '3.250',
      '0.250',
      '0.250',
      '0.500',
      '1.990',
      '6.990',
      '2.000',
    ]);
    expect(r.lines[3].quantity, 3);
    expect(r.total, jod('34.232'));
  });

  test('a header line like "Cash Customer" does not end the items', () {
    final r = parseReceipt(
      rows([
        ['Cash Customer /0'],
        ['1', 'Tea', '1.600'],
      ]),
      Currency.jod,
    );
    expect(r.lines.single.total, jod('1.6'));
  });

  test('a lost decimal point: L000, 500C and an all-number row 1000 1000', () {
    final r = parseReceipt(
      rows([
        ['L000'],
        ['1000', '1000'],
        ['500C', '1 5,000'],
      ]),
      Currency.jod,
    );
    expect(r.lines.map((l) => l.total.toDecimalString()), [
      '1.000',
      '1.000',
      '5.000',
    ]);
  });
}
