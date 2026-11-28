import 'package:fixer/core/ids.dart';
import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/features/bill/application/bill_editor.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Money jod(String s) => Money.parse(s, Currency.jod);

void main() {
  late ProviderContainer container;
  late BillEditor editor;
  Bill bill() => container.read(billEditorProvider);

  setUp(() {
    var next = 0;
    container = ProviderContainer(
      overrides: [idGeneratorProvider.overrideWithValue(() => 'id${next++}')],
    );
    editor = container.read(billEditorProvider.notifier);
  });

  tearDown(() => container.dispose());

  test('adds, edits and removes a shared item', () {
    final a = editor.addPerson('A');
    final b = editor.addPerson('B');
    final id = editor.addSharedItem(jod('3'), {
      a: 1,
      b: 1,
    }, description: '  Mezze ');
    expect(bill().sharedItems.single.description, 'Mezze');
    expect(bill().sharedItems.single.shares, {a: 1, b: 1});

    editor.updateSharedItem(id, price: jod('4'), shares: {a: 2, b: 1});
    expect(bill().sharedItems.single.price, jod('4'));
    expect(bill().sharedItems.single.shares, {a: 2, b: 1});
    expect(bill().sharedItems.single.description, 'Mezze');

    editor.updateSharedItem(id, description: '');
    expect(bill().sharedItems.single.description, isNull);

    editor.removeSharedItem(id);
    expect(bill().sharedItems, isEmpty);
  });

  test('removing a person drops them from shared items; undo restores', () {
    final a = editor.addPerson('A');
    final b = editor.addPerson('B');
    final both = editor.addSharedItem(jod('2'), {a: 1, b: 3});
    final onlyB = editor.addSharedItem(jod('1'), {b: 1});

    final undo = editor.removePerson(b);
    expect(bill().sharedItems.map((i) => i.id), [both]);
    expect(bill().sharedItems.single.shares, {a: 1});

    undo();
    expect(bill().people.map((p) => p.id), [a, b]);
    expect(bill().sharedItems.map((i) => i.id), [both, onlyB]);
    expect(bill().sharedItems.first.shares, {a: 1, b: 3});
    expect(bill().sharedItems.last.shares, {b: 1});
  });

  test('duplicating a bill keeps shared items with the new person ids', () {
    final a = editor.addPerson('A');
    final b = editor.addPerson('B');
    editor.addSharedItem(jod('2'), {a: 1, b: 2});
    final original = bill();

    editor.duplicate(original);
    final copy = bill();
    expect(copy.id, isNot(original.id));
    final newIds = copy.people.map((p) => p.id).toList();
    expect(newIds, isNot(contains(a)));
    final item = copy.sharedItems.single;
    expect(item.id, isNot(original.sharedItems.single.id));
    expect(item.shares, {newIds[0]: 1, newIds[1]: 2});
  });

  test('currency cannot change once a shared item has a price', () {
    final a = editor.addPerson('A');
    editor.addSharedItem(jod('1'), {a: 1});
    expect(editor.canChangeCurrency, isFalse);
  });

  test('a zero-price shared item follows the currency change', () {
    final a = editor.addPerson('A');
    editor.addSharedItem(const Money.zero(Currency.jod), {a: 1});
    editor.setCurrency(Currency.usd);
    expect(bill().sharedItems.single.price.currency, Currency.usd);
  });
}
