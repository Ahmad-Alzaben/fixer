import 'package:fixer/core/clock.dart';
import 'package:fixer/core/ids.dart';
import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/features/bill/application/bill_editor.dart';
import 'package:fixer/features/bill/application/providers.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fakes.dart';

Money jod(String s) => Money.parse(s, Currency.jod);

void main() {
  late ProviderContainer container;
  late BillEditor editor;

  final dinner = Bill(
    id: 'dinner',
    currency: Currency.usd,
    createdAt: DateTime(2026, 12, 22, 19),
    outingId: 'out',
    paidBy: 'd-a',
    people: [
      Person(id: 'd-a', name: 'Ahmad', isMe: true),
      Person(
        id: 'd-o',
        name: 'Omar',
        phone: '0791',
        items: [BillItem(id: 'i', price: Money.parse('4', Currency.usd))],
      ),
      Person(id: 'd-s', name: 'Sara'),
    ],
  );

  setUp(() async {
    var next = 0;
    final repo = FakeBillRepository();
    await repo.save(dinner);
    await repo.save(
      Bill(
        id: 'other',
        currency: Currency.jod,
        createdAt: DateTime(2026, 12, 23),
        people: [Person(id: 'x-l', name: 'Lina')],
      ),
    );
    container = ProviderContainer(
      overrides: [
        idGeneratorProvider.overrideWithValue(() => 'id${next++}'),
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 22, 21)),
        billRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    container.listen(savedBillsProvider, (_, _) {}); // as the Split screen
    await container.read(savedBillsProvider.future);
    editor = container.read(billEditorProvider.notifier);
  });

  Bill bill() => container.read(billEditorProvider);
  List<String> keys() => [for (final p in bill().people) p.memberKey];

  test('the next bill has the same people, currency, no payer', () {
    editor.startInOuting('out', [dinner]);
    expect(bill().outingId, 'out');
    expect(bill().currency, Currency.usd);
    expect(bill().paidBy, isNull);
    expect(bill().hasItems, isFalse);
    expect(bill().people.map((p) => p.name), ['Ahmad', 'Omar', 'Sara']);
    expect(bill().me?.name, 'Ahmad');
    expect(bill().people[1].phone, '0791');
    expect(keys(), ['d-a', 'd-o', 'd-s']);
    expect(bill().people.map((p) => p.id), isNot(contains('d-a')));
    expect(bill().id, isNot('dinner'));
  });

  test('the first bill of an outing starts empty', () {
    editor.startInOuting('new', []);
    expect(bill().people, isEmpty);
    expect(bill().outingId, 'new');
  });

  test('an existing bill joins an outing: friends are recognised', () {
    editor
      ..addPerson('sara')
      ..addPerson('Lina');
    editor.setOuting('out');
    expect(keys().first, 'd-s');
    expect(keys().last, bill().people.last.id); // Lina is new to it
  });

  test('taking a bill out forgets the payer; back in, friends match', () {
    editor.startInOuting('out', [dinner]);
    editor.togglePaidBy(bill().people.first.id);
    editor.setOuting(null);
    expect(bill().outingId, isNull);
    expect(bill().paidBy, isNull);
    editor.setOuting('out');
    expect(keys(), ['d-a', 'd-o', 'd-s']);
  });

  test('someone added later is recognised by name', () {
    editor.startInOuting('out', [dinner]);
    editor.removePerson(bill().people.last.id);
    editor.addPerson('Sara');
    expect(keys(), ['d-a', 'd-o', 'd-s']);
    editor.addPerson('Sara'); // another Sara
    expect(keys().toSet(), hasLength(4));
  });

  test('renaming to a friend from another bill means that friend', () {
    editor.setOuting('out');
    final id = editor.addPerson('S');
    editor.renamePerson(id, 'Sara');
    expect(keys(), ['d-s']);
    // A corrected spelling stays the same friend.
    editor.renamePerson(id, 'Sarah');
    expect(keys(), ['d-s']);
    expect(editor.isOnOtherBills(bill().people.single), isTrue);
    // Another friend's name is that friend, even for someone linked.
    editor.renamePerson(id, 'Omar');
    expect(keys(), ['d-o']);
  });

  test('choose who paid, choose again to clear', () {
    final a = editor.addPerson('A');
    final b = editor.addPerson('B');
    editor.togglePaidBy(a);
    editor.togglePaidBy(b);
    expect(bill().paidBy, b);
    editor.togglePaidBy(b);
    expect(bill().paidBy, isNull);
  });

  test('removing who paid clears it, and undo brings it back', () {
    editor.setOuting('out');
    final omar = editor.addPerson('Omar');
    editor.addPerson('Sara');
    editor.togglePaidBy(omar);
    final undo = editor.removePerson(omar);
    expect(bill().paidBy, isNull);
    undo();
    expect(bill().paidBy, omar);
    expect(keys(), ['d-o', 'd-s']);
  });

  test('undo after adding the same friend again keeps two people apart', () {
    editor.setOuting('out');
    final undo = editor.removePerson(editor.addPerson('Omar'));
    editor.addPerson('Omar');
    undo();
    expect(keys().toSet(), hasLength(2));
  });

  test('a duplicate stays in the outing and asks who paid', () {
    editor.duplicate(dinner);
    expect(bill().outingId, 'out');
    expect(bill().paidBy, isNull);
    expect(keys(), ['d-a', 'd-o', 'd-s']);
  });

  test('a bill rejects a payer who is not on it', () {
    expect(() => dinner.copyWith(paidBy: () => 'nobody'), throwsArgumentError);
  });
}
