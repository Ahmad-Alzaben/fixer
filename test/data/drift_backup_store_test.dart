import 'dart:convert';

import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/data/backup/drift_backup_store.dart';
import 'package:fixer/data/db/app_database.dart';
import 'package:fixer/data/repositories/drift_bill_repository.dart';
import 'package:fixer/data/repositories/drift_outing_repository.dart';
import 'package:fixer/data/repositories/drift_tag_repository.dart';
import 'package:fixer/data/repositories/drift_template_repository.dart';
import 'package:fixer/features/backup/domain/backup.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/messaging/domain/message_template.dart';
import 'package:fixer/features/outing/domain/outing.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_database.dart';

Money jod(String s) => Money.parse(s, Currency.jod);

Bill bill(String id, {String title = 'Lunch', Set<String> tags = const {}}) =>
    Bill(
      id: id,
      title: title,
      currency: Currency.jod,
      createdAt: DateTime(2026, 11, 20, 13),
      tagIds: tags,
      people: [
        Person(
          id: '$id-a',
          name: 'Ahmad',
          isMe: true,
          items: [BillItem(id: '$id-i1', price: jod('1.45'))],
        ),
        Person(id: '$id-o', name: 'Omar'),
      ],
      sharedItems: [
        SharedItem(
          id: '$id-s1',
          price: jod('3'),
          shares: {'$id-a': 1, '$id-o': 2},
          description: 'Fries',
        ),
      ],
      serviceFee: jod('0.7'),
    );

/// A bill in outing 'out', paid by Ahmad.
Bill outingBill(String id) => bill(id).copyWith(
  outingId: () => 'out',
  paidBy: () => '$id-a',
  people: [
    for (final p in bill(id).people) p.copyWith(memberId: () => 'm-${p.name}'),
  ],
);

final outing = Outing(
  id: 'out',
  title: 'Friday',
  createdAt: DateTime(2026, 11, 20, 12),
);

OutingPayment payment(String id) => OutingPayment(
  id: id,
  from: 'm-Omar',
  fromName: 'Omar',
  to: 'm-Ahmad',
  toName: 'Ahmad',
  amount: jod('2'),
  paidAt: DateTime(2026, 11, 21),
);

/// One phone: its database and repositories, with a clock to move.
class Phone {
  Phone() {
    db = openTestDatabase();
    bills = DriftBillRepository(db, clock: () => now);
    tags = DriftTagRepository(
      db,
      idGenerator: () => 'tag-$name',
      clock: () => now,
    );
    templates = DriftTemplateRepository(db, clock: () => now);
    outings = DriftOutingRepository(db, clock: () => now);
    store = DriftBackupStore(db);
  }

  late final AppDatabase db;
  late final DriftBillRepository bills;
  late final DriftTagRepository tags;
  late final DriftTemplateRepository templates;
  late final DriftOutingRepository outings;
  late final DriftBackupStore store;
  DateTime now = DateTime(2026, 11, 27, 12);
  String name = 'x';

  /// The dump as it comes back from a file.
  Future<Map<String, Object?>> exported() async =>
      jsonDecode(jsonEncode(await store.dump())) as Map<String, Object?>;

  Future<List<String?>> titles() async =>
      [for (final b in await bills.watchAll().first) b.title]..sort();
}

void main() {
  late Phone a, b;

  setUp(() {
    a = Phone();
    b = Phone();
  });

  tearDown(() async {
    await a.db.close();
    await b.db.close();
  });

  test('replace: the other phone ends up with exactly the backup', () async {
    await a.bills.save(bill('b1', title: 'Lunch', tags: {'tag-food'}));
    await a.bills.save(bill('b2', title: 'Dinner'));
    await b.bills.save(bill('b9', title: 'Only on B'));

    final result = await b.store.restore(
      await a.exported(),
      ImportMode.replace,
    );

    expect(result.added, 2);
    expect(await b.titles(), ['Dinner', 'Lunch']);
    final lunch = (await b.bills.getById('b1'))!;
    expect(lunch.tagIds, {'tag-food'});
    expect(lunch.people.first.items.single.price, jod('1.45'));
    expect(lunch.sharedItems.single.shares, {'b1-a': 1, 'b1-o': 2});
    expect(lunch.serviceFee, jod('0.7'));
  });

  test('merge: adds missing bills, keeps bills only here', () async {
    await a.bills.save(bill('b1', title: 'Lunch'));
    await b.bills.save(bill('b9', title: 'Only on B'));

    final result = await b.store.restore(await a.exported(), ImportMode.merge);

    expect(result.added, 1);
    expect(result.updated, 0);
    expect(await b.titles(), ['Lunch', 'Only on B']);
  });

  test('merge: a bill on both phones keeps the copy changed last', () async {
    await a.bills.save(bill('b1', title: 'Old'));
    await b.restoreFrom(a, ImportMode.merge);

    // Changed later on A: A's copy wins on B, people and items with it.
    a.now = DateTime(2026, 11, 28);
    await a.bills.save(
      bill('b1', title: 'New').copyWith(
        people: [Person(id: 'b1-z', name: 'Zaid', items: [])],
        sharedItems: [],
      ),
    );
    final result = await b.store.restore(await a.exported(), ImportMode.merge);
    expect(result.updated, 1);
    final merged = (await b.bills.getById('b1'))!;
    expect(merged.title, 'New');
    expect(merged.people.map((p) => p.name), ['Zaid']);
    expect(merged.sharedItems, isEmpty);

    // Changed even later on B: an older backup does not undo it.
    b.now = DateTime(2026, 11, 29);
    await b.bills.save(merged.copyWith(title: () => 'Newest'));
    final again = await b.store.restore(await a.exported(), ImportMode.merge);
    expect(again.updated, 0);
    expect((await b.bills.getById('b1'))!.title, 'Newest');
  });

  test('merge: a bill deleted later on the other phone is deleted', () async {
    await a.bills.save(bill('b1'));
    await b.restoreFrom(a, ImportMode.merge);
    a.now = DateTime(2026, 11, 28);
    await a.bills.delete('b1');

    final result = await b.store.restore(await a.exported(), ImportMode.merge);

    expect(result.removed, 1);
    expect(await b.titles(), isEmpty);
  });

  test('merging the same backup twice changes nothing more', () async {
    a.name = 'gym';
    final gym = await a.tags.create('Gym');
    await a.bills.save(bill('b1', tags: {gym.id}));
    await a.templates.save(
      const MessageTemplate(id: 't-a', name: 'Short', body: '{amount}'),
    );
    final backup = await a.exported();

    await b.store.restore(backup, ImportMode.merge);
    final second = await b.store.restore(backup, ImportMode.merge);

    expect(second.added + second.updated + second.removed, 0);
    expect((await b.bills.watchAll().first).length, 1);
    expect(
      (await b.tags.watchAll().first).where((t) => t.name == 'Gym').length,
      1,
    );
    expect(
      (await b.templates.watchAll().first).where((t) => t.name == 'Short'),
      hasLength(1),
    );
  });

  test(
    'merge: a tag made on each phone with the same name is one tag',
    () async {
      a.name = 'a';
      b.name = 'b';
      final onA = await a.tags.create('Gym');
      final onB = await b.tags.create('gym');
      await a.bills.save(bill('b1', tags: {onA.id}));

      await b.store.restore(await a.exported(), ImportMode.merge);

      final gymTags = (await b.tags.watchAll().first).where(
        (t) => t.name.toLowerCase() == 'gym',
      );
      expect(gymTags.map((t) => t.id), [onB.id]);
      expect((await b.bills.getById('b1'))!.tagIds, {onB.id});
    },
  );

  test('merge: the default template here stays the only default', () async {
    await a.templates.save(
      const MessageTemplate(id: 't-a', name: 'From A', body: 'A {amount}'),
    );
    await a.templates.setDefault('t-a');
    await b.templates.save(
      const MessageTemplate(id: 't-b', name: 'From B', body: 'B {amount}'),
    );
    await b.templates.setDefault('t-b');

    await b.store.restore(await a.exported(), ImportMode.merge);

    final defaults = (await b.templates.watchAll().first).where(
      (t) => t.isDefault,
    );
    expect(defaults.map((t) => t.id), ['t-b']);
  });

  for (final mode in ImportMode.values) {
    test('${mode.name}: outings, payers and payments come along', () async {
      await a.outings.save(outing);
      await a.outings.addPayment('out', payment('p1'));
      await a.bills.save(outingBill('b1'));

      await b.store.restore(await a.exported(), mode);

      final loaded = (await b.outings.watchAll().first).single;
      expect(loaded.title, 'Friday');
      expect(loaded.payments.single.amount, jod('2'));
      expect(loaded.payments.single.toName, 'Ahmad');
      final b1 = (await b.bills.getById('b1'))!;
      expect(b1.outingId, 'out');
      expect(b1.paidBy, 'b1-a');
      expect(b1.people.map((p) => p.memberKey), ['m-Ahmad', 'm-Omar']);
    });

    test('${mode.name}: a backup from before outings still loads', () async {
      await a.bills.save(bill('b1', tags: {'tag-food'}));
      final old = await a.exported();
      // As written by schema 5: no outing tables or columns.
      old
        ..remove('outings')
        ..remove('outingPayments');
      for (final row in old['bills']! as List) {
        (row as Map)
          ..remove('outingId')
          ..remove('paidBy');
      }
      for (final row in old['people']! as List) {
        (row as Map).remove('memberId');
      }

      final result = await b.store.restore(old, mode);

      expect(result.added, 1);
      final b1 = (await b.bills.getById('b1'))!;
      expect(b1.outingId, isNull);
      expect(b1.paidBy, isNull);
      expect(b1.people.map((p) => p.name), ['Ahmad', 'Omar']);
    });
  }

  test('merge: the later change to an outing or payment wins', () async {
    await a.outings.save(outing);
    await a.outings.addPayment('out', payment('p1'));
    await b.restoreFrom(a, ImportMode.merge);

    // Later on A: renamed, one payment taken back, another added.
    a.now = DateTime(2026, 11, 28);
    await a.outings.save(outing.copyWith(title: 'Friday night'));
    await a.outings.removePayment('p1');
    await a.outings.addPayment('out', payment('p2'));
    await b.restoreFrom(a, ImportMode.merge);
    var onB = (await b.outings.watchAll().first).single;
    expect(onB.title, 'Friday night');
    expect(onB.payments.map((p) => p.id), ['p2']);

    // Even later on B: the older backup does not undo it.
    b.now = DateTime(2026, 11, 29);
    await b.outings.save(outing.copyWith(title: 'Mine'));
    await b.restoreFrom(a, ImportMode.merge);
    onB = (await b.outings.watchAll().first).single;
    expect(onB.title, 'Mine');
    expect(onB.payments.map((p) => p.id), ['p2']);
  });

  test('replace: outings only on this phone are gone', () async {
    await b.outings.save(outing);
    await b.outings.addPayment('out', payment('p1'));
    await a.bills.save(bill('b1'));
    await b.restoreFrom(a, ImportMode.replace);
    expect(await b.outings.watchAll().first, isEmpty);
  });

  test('a damaged backup changes nothing', () async {
    await b.bills.save(bill('b9', title: 'Only on B'));
    await a.bills.save(bill('b1'));
    final data = await a.exported();
    // An extra item of bill b1 whose person is missing from the file.
    data['items'] = [
      ...data['items']! as List,
      {
        'id': 'i',
        'billId': 'b1',
        'personId': 'nope',
        'position': 0,
        'description': null,
        'price': 100,
        'updatedAt': 0,
        'deletedAt': null,
      },
    ];

    for (final mode in ImportMode.values) {
      await expectLater(
        b.store.restore(data, mode),
        throwsA(isA<BackupFormatException>()),
      );
      expect(await b.titles(), ['Only on B']);
    }
    await expectLater(
      b.store.restore({'bills': 'x'}, ImportMode.merge),
      throwsA(isA<BackupFormatException>()),
    );
    await expectLater(
      b.store.restore({
        'bills': [
          {'id': 1},
        ],
      }, ImportMode.merge),
      throwsA(isA<BackupFormatException>()),
    );
  });
}

extension on Phone {
  Future<void> restoreFrom(Phone other, ImportMode mode) async =>
      store.restore(await other.exported(), mode);
}
