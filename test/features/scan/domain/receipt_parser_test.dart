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

/// OCR lines at given left edges, one row per entry, 70 px apart, like a
/// photo where some rows are indented (add-ons under their item).
List<OcrLine> indented(List<List<(double, String)>> rows) => [
  for (final (r, row) in rows.indexed)
    for (final (left, text) in row)
      OcrLine(
        text: text,
        left: left,
        right: left + 20.0 * text.length,
        top: 100.0 + r * 70,
        bottom: 140.0 + r * 70,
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

  test('qty + line total (not unit price): subtotal decides, tax after', () {
    final r = parseReceipt(
      rows([
        ['7th Circle'],
        ['Invoice #:108138'],
        ['Number of Prints # 1'],
        ['01-12-2026 08:00 PM'],
        ['TakeAway # 11'],
        ['QTY', 'Items', 'Price'],
        ['32', 'TACO BIRRIA.', '48.28'],
        ['4', 'ASADA FRIES', '13.79'],
        ['4', 'WATER', '1.72'],
        ['2', 'JOY COLA', '1.29'],
        ['Sub Total', '65.09'],
        ['TAX16%', '10.41'],
        ['Total : 75.50 JD'],
        ['Visa Card 75.50'],
        ['Number of guests: 1'],
        ['Total Items # 42'],
      ]),
      Currency.jod,
    );
    expect(summary(r), [
      ('TACO BIRRIA.', 32, '48.280'),
      ('ASADA FRIES', 4, '13.790'),
      ('WATER', 4, '1.720'),
      ('JOY COLA', 2, '1.290'),
    ]);
    expect(r.subtotal, jod('65.09'));
    expect(r.total, jod('75.5'));
  });

  test('RTL (line total, qty, Arabic name): unlabelled total = sum', () {
    final r = parseReceipt(
      rows([
        ['49'],
        ['10:10:06', '01/12/2026'],
        ['MASTER USER'],
        ['4.500', '9', '600'],
        ['5.000', '1'],
        ['2.250', '1'],
        ['7.500', '5'],
        ['4.000', '2'],
        ['23.250'],
        ['0.000', '0.000'],
      ]),
      Currency.jod,
    );
    expect(summary(r), [
      (null, 9, '4.500'),
      (null, 1, '5.000'),
      (null, 1, '2.250'),
      (null, 5, '7.500'),
      (null, 2, '4.000'),
    ]);
    expect(r.total, jod('23.25'));
  });

  test(
    'a count and one amount with no total: the amount is the line total',
    () {
      final r = parseReceipt(
        rows([
          ['2', 'Tea', '3.000'],
          ['1', 'Cake', '2.500'],
        ]),
        Currency.jod,
      );
      expect(summary(r), [('Tea', 2, '3.000'), ('Cake', 1, '2.500')]);
    },
  );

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

  test('add-ons indented under an item are merged into it; faint decimal '
      'points read as spaces (5 991) still give the price', () {
    // HASH receipt: "↳ 1 × UPGRADE PEPPARO" rows belong to the burger above
    // them. ML Kit misreads the arrow as a digit ("4 1x", "62x").
    final r = parseReceipt(
      indented([
        [(430, '17-12-2026 08:22')],
        [(540, 'Table # 5')],
        [(120, 'QTY'), (280, 'Items'), (1010, 'Price')],
        [(180, '1'), (280, 'HASH 200 M.'), (1000, '5 991')],
        [(285, '• 1 × MEDIUM WELL')],
        [(285, '4 1x UPGRADE PEPPARO'), (1030, '0.948')],
        [(180, '2'), (285, 'PHILLY STEAK SAND'), (980, '12.069')],
        [(180, '2'), (285, 'BACON ASH 200 M.'), (980, '12.931')],
        [(290, '• 2 × MEDIUM WELL')],
        [(290, '62x UPGRADE PEPPARO'), (1040, '1.897')],
        [(195, '1'), (290, 'CHICKEN BITES'), (1030, '2.37')],
        [(195, '2'), (295, 'GARLIC TRUFFLE SA'), (1030, '0.69')],
        [(200, '1'), (295, 'THE MUSH 200 M.'), (1000, '6 466')],
        [(300, '• 1 × MEDIUM WELL')],
        [(300, '4 1x UPGRADE PEPPARO'), (1030, '0.948')],
        [(205, '1'), (300, 'SOFT DRINK'), (1000, '0.517')],
        [(300, 'Sub Total'), (965, '44.827')],
        [(300, 'TAX 16%'), (990, '7.172')],
        [(345, 'Total : 51.999 JD')],
        [(430, 'Cash JD 51.999')],
        [(385, 'Served by: Mahmoud')],
        [(490, 'Guests #: 1')],
        [(495, 'Items #: 10')],
      ]),
      Currency.jod,
    );
    expect(summary(r), [
      ('HASH M.', 1, '6.939'),
      ('PHILLY STEAK SAND', 2, '12.069'),
      ('BACON ASH M.', 2, '14.828'),
      ('CHICKEN BITES', 1, '2.370'),
      ('GARLIC TRUFFLE SA', 2, '0.690'),
      ('THE MUSH M.', 1, '7.414'),
      ('SOFT DRINK', 1, '0.517'),
    ]);
    expect(r.subtotal, jod('44.827'));
    expect(r.total, jod('51.999'));
    expect(r.serviceFee, isNull);
    expect(r.discount, isNull);
  });

  test('"2x Burger" items that are not indented stay separate lines', () {
    final r = parseReceipt(
      rows([
        ['2x Burger', '5.000'],
        ['1x Fries', '1.500'],
        ['Total', '6.500'],
      ]),
      Currency.jod,
    );
    expect(summary(r), [('2x Burger', 1, '5.000'), ('1x Fries', 1, '1.500')]);
  });

  test('an add-on whose item lost its price is not merged into the item '
      'before that', () {
    final r = parseReceipt(
      indented([
        [(180, '1'), (280, 'CHICKEN BITES'), (1000, '2.370')],
        [(180, '1'), (280, 'THE MUSH'), (1000, 'G.4G6')],
        [(285, '1x UPGRADE PEPPARO'), (1030, '0.948')],
        [(300, 'Sub Total'), (965, '9.784')],
      ]),
      Currency.jod,
    );
    expect(summary(r), [
      ('CHICKEN BITES', 1, '2.370'),
      ('1x UPGRADE PEPPARO', 1, '0.948'),
    ]);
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

  group('delivery app screenshot (recorded ML Kit output)', () {
    // A food delivery order: each item shows its price with the crossed-out
    // original price below it (misread as 6.09 and 4.95), then a merchant
    // promotion already included in those prices, a service fee, a promo
    // code, free delivery, a basket total of the original prices and the
    // total. Includes the phone's status bar. Promo code replaced.
    // (left, top, right, bottom, slope, text)
    const recorded = [
      (40, 32, 121, 51, 0.000, '5:52 H'),
      (160, 247, 405, 271, 0.000, 'Alfredo Calzone'),
      (162, 401, 414, 436, -0.016, 'Eggs with Yellow'),
      (160, 453, 275, 479, 0.018, 'Cheese'),
      (160, 562, 314, 598, 0.033, 'Plain Eggs'),
      (160, 605, 239, 629, 0.013, 'Salami'),
      (161, 773, 275, 800, 0.027, 'Cheese'),
      (35, 986, 385, 1023, 0.000, 'Payment summary'),
      (33, 1069, 327, 1103, 0.010, 'Merchant promotion'),
      (33, 1509, 103, 1536, -0.029, 'Total'),
      (44, 1134, 198, 1165, 0.000, 'Service fee'),
      (34, 1201, 370, 1225, 0.000, 'Promocode: CODE1234'),
      (34, 1299, 270, 1331, 0.000, 'Delivery fee +'),
      (162, 726, 686, 751, 0.000, 'Fluka Muhammara with JOD 1.00'),
      (32, 1345, 413, 1371, 0.000, 'Always free with Careem Plus'),
      (34, 1438, 205, 1461, 0.000, 'Basket total'),
      (423, 27, 676, 54, 0.016, 'O8.00l 52%'),
      (447, 44, 475, 54, 0.000, 'KB/S'),
      (545, 243, 683, 272, -0.022, 'JOD 3.00'),
      (570, 284, 683, 310, -0.018, 'JOD-6.09'),
      (554, 402, 684, 433, -0.023, 'JOD 1.65'),
      (579, 442, 687, 472, -0.019, 'JOD 3.30'),
      (553, 567, 686, 591, 0.000, 'JOD 1.45'),
      (580, 602, 683, 632, -0.019, 'JOD 2.80'),
      (589, 762, 688, 791, -0.020, 'JOD 4.95'),
      (537, 1073, 687, 1097, 0.000, '- JOD 6.95'),
      (558, 1134, 684, 1162, -0.016, 'JOD 0.70'),
      (544, 1198, 685, 1225, -0.014, '- JOD 2.13'),
      (618, 1302, 684, 1328, -0.015, 'FREE'),
      (576, 1332, 685, 1361, -0.018, 'JOD 2.00'),
      (545, 1437, 686, 1461, 0.000, 'JOD 14.05'),
      (517, 1510, 687, 1539, 0.000, 'JOD 5.67'),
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

    test('items at their real prices; crossed-out prices dropped', () {
      expect(summary(r), [
        ('Alfredo Calzone', 1, '3.000'),
        ('Eggs with Yellow Cheese', 1, '1.650'),
        ('Plain Eggs Salami', 1, '1.450'),
        ('Fluka Muhammara with Cheese', 1, '1.000'),
      ]);
    });

    test('service fee, the promo code discount, free delivery, total', () {
      expect(r.serviceFee, jod('0.7'));
      // The merchant promotion (6.95) is already in the item prices:
      // 7.10 + 0.70 - 2.13 = 5.67, the total.
      expect(r.discount, jod('2.13'));
      expect(r.deliveryFee, isNull);
      expect(r.total, jod('5.67'));
      expect(r.subtotal, isNull);
    });
  });

  // Boxes measured on the owner's photos, not recorded from ML Kit: the texts
  // are what a Latin-only recogniser can be expected to see.
  // (left, top, right, bottom, slope, text)
  List<OcrLine> boxes(List<(int, int, int, int, double, String)> lines) => [
    for (final (l, t, rt, b, s, text) in lines)
      OcrLine(
        text: text,
        left: l.toDouble(),
        top: t.toDouble(),
        right: rt.toDouble(),
        bottom: b.toDouble(),
        slope: s,
      ),
  ];

  group('Arabic receipt, crumpled and tilted (total, price, quantity)', () {
    // Right side about 4° higher. As in the recorded supermarket receipt,
    // many short numbers come back level (slope 0).
    List<OcrLine> receipt({String secondTotal = '3.25'}) => boxes([
      (654, 232, 1002, 316, 0.000, '1-1-10001'),
      (659, 345, 725, 393, 0.000, '21'),
      (457, 592, 1185, 728, -0.090, '12:30:00 2026/01/01'),
      (705, 720, 770, 772, 0.000, '27'),
      (1104, 836, 1152, 879, 0.000, '27'),
      (258, 1140, 374, 1194, 0.000, '0.50'),
      (594, 1114, 718, 1168, -0.076, '0.50'),
      (985, 1096, 1012, 1144, 0.000, '1'),
      (260, 1242, 368, 1294, 0.000, secondTotal),
      (602, 1218, 723, 1270, 0.000, '3.25'),
      (988, 1194, 1014, 1246, 0.000, '1'),
      (266, 1344, 376, 1396, -0.074, '7.00'),
      (612, 1322, 727, 1376, 0.000, '1.75'),
      (985, 1290, 1016, 1340, 0.000, '4'),
      (275, 1558, 390, 1610, 0.000, '2.00'),
      (624, 1526, 741, 1580, -0.080, '0.50'),
      (1000, 1486, 1032, 1538, 0.000, '4'),
      (668, 1626, 850, 1704, 0.000, '12.75'),
      (716, 1748, 861, 1812, 0.000, '0.00'),
      (726, 1876, 872, 1944, -0.055, '0.00'),
      (628, 2020, 886, 2120, -0.070, '12.75'),
      (712, 2188, 892, 2258, 0.000, '12.75'),
      (760, 2320, 904, 2386, 0.000, '0.00'),
      (730, 2452, 916, 2528, -0.065, '12.75'),
    ]);

    test('the four items only; repeated totals and zeros are not items', () {
      final r = parseReceipt(receipt(), Currency.jod);
      expect(summary(r), [
        (null, 1, '0.500'),
        (null, 1, '3.250'),
        (null, 4, '7.000'),
        (null, 4, '2.000'),
      ]);
      expect(r.total, jod('12.75'));
    });

    test('with a misread item the repeated total is still not an item', () {
      final r = parseReceipt(receipt(secondTotal: '3.26'), Currency.jod);
      expect(r.lines.length, 4);
      expect(r.total, jod('12.75'));
    });
  });

  test('delivery app cart: prices once each, no status bar, crossed-out '
      'prices or counts', () {
    // Each item has a count stepper below its crossed-out price, one also a
    // note in Arabic. Address and shop left out.
    final r = parseReceipt(
      boxes([
        (63, 42, 150, 80, 0.000, '10:24'),
        (706, 40, 768, 66, 0.000, '0.05'),
        (714, 62, 760, 82, 0.000, 'KB/S'),
        (779, 42, 811, 82, 0.000, 'Vo'),
        (944, 44, 1020, 80, 0.000, '50%'),
        (46, 346, 316, 398, 0.000, 'Your cart'),
        (694, 392, 1020, 432, 0.000, 'Add more items'),
        (48, 443, 190, 482, 0.000, '4 items'),
        (241, 612, 566, 656, 0.000, 'mohamra with'),
        (826, 612, 1031, 656, 0.000, '1.40 JOD'),
        (241, 684, 435, 728, 0.000, 'kashkval'),
        (854, 688, 1033, 728, 0.000, '2.80 JOD'),
        (876, 794, 988, 836, 0.000, '1 +'),
        (241, 986, 474, 1040, 0.000, 'Plain Eggs'),
        (826, 987, 1031, 1031, 0.000, '1.43 JOD'),
        (239, 1076, 404, 1110, 0.000, '1x Salami'),
        (857, 1063, 1033, 1103, 0.000, '2.78 JOD'),
        (240, 1150, 672, 1200, 0.000, 'aguul Jala9 a.as alo'),
        (878, 1168, 988, 1210, 0.000, '1 +'),
        (313, 1253, 392, 1293, 0.000, 'Edit'),
        (241, 1447, 627, 1490, 0.000, 'Eggs with Yellow'),
        (816, 1446, 1031, 1490, 0.000, '3.64 JOD'),
        (241, 1518, 415, 1562, 0.000, 'Cheese'),
        (866, 1522, 1035, 1564, 0.000, '7.14 JOD'),
        (780, 1627, 988, 1669, 0.000, '- 2 +'),
        (166, 1819, 730, 1859, 0.000, 'Add a note to the restaurant'),
        (353, 2283, 726, 2336, 0.000, 'Cancel order (3)'),
      ]),
      Currency.jod,
    );
    expect(summary(r), [
      ('mohamra with kashkval', 1, '1.400'),
      ('Plain Eggs 1x Salami', 1, '1.430'),
      ('Eggs with Yellow Cheese', 1, '3.640'),
    ]);
    expect(r.total, isNull);
  });

  test('discounts that do not add up to the total are all kept', () {
    final r = parseReceipt(
      rows([
        ['Burger', 'JOD 5.000'],
        ['Fries', 'JOD 2.000'],
        ['Discount', '- JOD 1.000'],
        ['Coupon', '- JOD 0.500'],
      ]),
      Currency.jod,
    );
    expect(r.lines.length, 2);
    expect(r.discount, jod('1.5'));
  });

  test('a paid delivery fee is read', () {
    final r = parseReceipt(
      rows([
        ['Burger', 'JOD 5.000'],
        ['Fries', 'JOD 2.000'],
        ['Delivery fee', 'JOD 1.000'],
        ['Total', 'JOD 8.000'],
      ]),
      Currency.jod,
    );
    expect(r.deliveryFee, jod('1'));
    expect(r.total, jod('8'));
  });

  test('a dearer named item on the next row is a new item, not a crossed-out '
      'price, when the rows are not close together', () {
    final r = parseReceipt(
      rows([
        ['Tea', 'JOD 1.000'],
        [],
        ['Burger', 'JOD 5.000'],
      ]),
      Currency.jod,
    );
    expect(r.lines.map((l) => l.description), ['Tea', 'Burger']);
  });

  test('a dearer item with notes printed below it is not a crossed-out '
      'price', () {
    final r = parseReceipt(
      rows([
        ['Tea', 'JOD 1.000'],
        ['Burger', 'JOD 5.000'],
        ['no onion'],
        ['well done'],
        ['Cake', 'JOD 2.000'],
        ['Total', 'JOD 8.000'],
      ]),
      Currency.jod,
    );
    expect(r.lines.map((l) => l.description), ['Tea', 'Burger', 'Cake']);
  });

  test('evenly spaced named items with rising prices all stay items', () {
    final r = parseReceipt(
      rows([
        ['Tea', 'JOD 1.000'],
        ['Burger', 'JOD 5.000'],
        ['Cake', 'JOD 2.000'],
        ['Total', 'JOD 8.000'],
      ]),
      Currency.jod,
    );
    expect(r.lines.map((l) => l.description), ['Tea', 'Burger', 'Cake']);
    expect(r.total, jod('8'));
  });
}
