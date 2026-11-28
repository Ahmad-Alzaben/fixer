import 'package:fixer/core/ids.dart';
import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/features/bill/application/bill_editor.dart';
import 'package:fixer/features/scan/application/scan_import.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Money jod(String s) => Money.parse(s, Currency.jod);

void main() {
  late ProviderContainer container;
  late BillEditor editor;

  setUp(() {
    var next = 0;
    container = ProviderContainer(
      overrides: [idGeneratorProvider.overrideWithValue(() => 'id${next++}')],
    );
    editor = container.read(billEditorProvider.notifier);
  });

  tearDown(() => container.dispose());

  test('one person gets an item; several people get a shared item', () {
    final a = editor.addPerson('A');
    final b = editor.addPerson('B');
    addScannedLines(editor, [
      AssignedLine(price: jod('6.018'), description: 'Combo #5', people: {a}),
      AssignedLine(price: jod('1.388'), people: {a, b}),
      AssignedLine(price: jod('5.52'), description: 'Combo #4', people: {b}),
    ]);

    final bill = container.read(billEditorProvider);
    expect(bill.people[0].items.map((i) => (i.description, i.price)), [
      ('Combo #5', jod('6.018')),
    ]);
    expect(bill.people[1].items.map((i) => i.price), [jod('5.52')]);
    final shared = bill.sharedItems.single;
    expect(shared.price, jod('1.388'));
    expect(shared.description, isNull);
    expect(shared.shares, {a: 1, b: 1});
    expect(container.read(billCalculationProvider).subtotal, jod('12.926'));
  });

  test('a scanned service fee replaces the bill service fee', () {
    final a = editor.addPerson('A');
    editor.setServiceFee(jod('1'));
    addScannedLines(editor, [
      AssignedLine(price: jod('2'), people: {a}),
    ], serviceFee: jod('0.508'));
    expect(container.read(billEditorProvider).serviceFee, jod('0.508'));
  });

  test('without a scanned service fee the bill keeps its own', () {
    final a = editor.addPerson('A');
    editor.setServiceFee(jod('1'));
    addScannedLines(editor, [
      AssignedLine(price: jod('2'), people: {a}),
    ]);
    expect(container.read(billEditorProvider).serviceFee, jod('1'));
  });

  test('a line must be assigned to someone', () {
    expect(
      () => AssignedLine(price: jod('1'), people: const {}),
      throwsArgumentError,
    );
  });

  test('a scanned discount and delivery fee replace the bill ones', () {
    final a = editor.addPerson('A');
    editor.setDiscount(jod('1'));
    addScannedLines(
      editor,
      [
        AssignedLine(price: jod('7.1'), people: {a}),
      ],
      serviceFee: jod('0.7'),
      deliveryFee: jod('0.5'),
      discount: jod('2.13'),
    );
    final bill = container.read(billEditorProvider);
    expect(bill.discount, jod('2.13'));
    expect(bill.deliveryFee, jod('0.5'));
    expect(container.read(billCalculationProvider).total, jod('6.17'));
  });
}
