import 'dart:io';

import 'package:drift/native.dart';
import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/data/db/app_database.dart';
import 'package:fixer/data/repositories/drift_bill_repository.dart';
import 'package:fixer/data/repositories/drift_outing_repository.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/outing/domain/outing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../support/test_database.dart';

Money jod(String s) => Money.parse(s, Currency.jod);

Outing outing(String id, {int day = 20}) =>
    Outing(id: id, title: 'Outing $id', createdAt: DateTime(2026, 11, day));

OutingPayment payment(String id, {int day = 21}) => OutingPayment(
  id: id,
  from: 'o',
  fromName: 'Omar',
  to: 'a',
  toName: 'Ahmad',
  amount: jod('2.5'),
  paidAt: DateTime(2026, 11, day),
);

/// The tables exactly as v1.1.6 (schema 5) creates them.
const schema5 = '''
CREATE TABLE "bills" ("id" TEXT NOT NULL, "title" TEXT NULL, "currency" TEXT NOT NULL, "service_fee" INTEGER NOT NULL, "delivery_fee" INTEGER NOT NULL, "discount" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, "split_mode" TEXT NOT NULL DEFAULT 'proportional', "tax_mode" TEXT NOT NULL DEFAULT 'none', "tax_rate" INTEGER NOT NULL DEFAULT 0, PRIMARY KEY ("id"));
CREATE TABLE "people" ("id" TEXT NOT NULL, "bill_id" TEXT NOT NULL REFERENCES bills (id), "position" INTEGER NOT NULL, "name" TEXT NOT NULL, "is_me" INTEGER NOT NULL DEFAULT 0 CHECK ("is_me" IN (0, 1)), "phone" TEXT NULL, "contact_id" TEXT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "items" ("id" TEXT NOT NULL, "bill_id" TEXT NOT NULL REFERENCES bills (id), "person_id" TEXT NOT NULL REFERENCES people (id), "position" INTEGER NOT NULL, "description" TEXT NULL, "price" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "shared_items" ("id" TEXT NOT NULL, "bill_id" TEXT NOT NULL REFERENCES bills (id), "position" INTEGER NOT NULL, "description" TEXT NULL, "price" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "shared_item_shares" ("bill_id" TEXT NOT NULL REFERENCES bills (id), "item_id" TEXT NOT NULL REFERENCES shared_items (id), "person_id" TEXT NOT NULL REFERENCES people (id), "parts" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("item_id", "person_id"));
CREATE TABLE "tags" ("id" TEXT NOT NULL, "name" TEXT NOT NULL, "position" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "bill_tags" ("bill_id" TEXT NOT NULL REFERENCES bills (id), "tag_id" TEXT NOT NULL REFERENCES tags (id), "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("bill_id", "tag_id"));
CREATE TABLE "message_templates" ("id" TEXT NOT NULL, "name" TEXT NOT NULL, "body" TEXT NOT NULL, "is_default" INTEGER NOT NULL DEFAULT 0 CHECK ("is_default" IN (0, 1)), "position" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("id"));
INSERT INTO bills VALUES ('b1', 'Lunch', 'JOD', 700, 0, 500, 1795168800, 1795168800, NULL, 'equal', 'added', 1600);
INSERT INTO people VALUES ('a', 'b1', 0, 'Ahmad', 1, NULL, NULL, 1795168800, NULL);
INSERT INTO people VALUES ('o', 'b1', 1, 'Omar', 0, '+962791234567', 'c42', 1795168800, NULL);
INSERT INTO items VALUES ('i1', 'b1', 'a', 0, 'Falafel', 1450, 1795168800, NULL);
INSERT INTO shared_items VALUES ('s1', 'b1', 0, 'Fries', 3000, 1795168800, NULL);
INSERT INTO shared_item_shares VALUES ('b1', 's1', 'a', 1, 1795168800, NULL);
INSERT INTO shared_item_shares VALUES ('b1', 's1', 'o', 2, 1795168800, NULL);
INSERT INTO tags VALUES ('tag-food', 'Food', 0, 1795168800, NULL);
INSERT INTO bill_tags VALUES ('b1', 'tag-food', 1795168800, NULL);
INSERT INTO message_templates VALUES ('builtin', 'Default', 'Hi {name}', 1, 0, 1795168800, NULL);
PRAGMA user_version = 5;
''';

void main() {
  late AppDatabase db;
  late DriftOutingRepository outings;
  late DriftBillRepository bills;
  var now = DateTime(2026, 11, 27, 12);

  setUp(() {
    now = DateTime(2026, 11, 27, 12);
    db = openTestDatabase();
    outings = DriftOutingRepository(db, clock: () => now);
    bills = DriftBillRepository(db, clock: () => now);
  });

  tearDown(() => db.close());

  test('outings load newest first with their own payments', () async {
    await outings.save(outing('x'));
    await outings.save(outing('y', day: 25));
    await outings.addPayment('x', payment('p2', day: 23));
    await outings.addPayment('x', payment('p1'));

    final loaded = await outings.watchAll().first;
    expect(loaded.map((o) => o.id), ['y', 'x']);
    expect(loaded.first.payments, isEmpty);
    expect(loaded.last.createdAt, DateTime(2026, 11, 20));
    expect(loaded.last.payments.map((p) => p.id), ['p1', 'p2']);
    final p = loaded.last.payments.first;
    expect((p.from, p.fromName, p.to, p.toName), ('o', 'Omar', 'a', 'Ahmad'));
    expect(p.amount, jod('2.5'));
    expect(p.paidAt, DateTime(2026, 11, 21));
  });

  test('renaming an outing keeps its payments', () async {
    await outings.save(outing('x'));
    await outings.addPayment('x', payment('p1'));
    await outings.save(outing('x').copyWith(title: 'Aqaba'));
    final loaded = (await outings.watchAll().first).single;
    expect(loaded.title, 'Aqaba');
    expect(loaded.payments, hasLength(1));
  });

  test('a removed payment and a deleted outing leave tombstones', () async {
    await outings.save(outing('x'));
    await outings.addPayment('x', payment('p1'));
    now = DateTime(2026, 11, 28);
    await outings.removePayment('p1');
    expect((await outings.watchAll().first).single.payments, isEmpty);
    expect((await db.select(db.outingPayments).getSingle()).deletedAt, now);

    await outings.delete('x');
    expect(await outings.watchAll().first, isEmpty);
    expect((await db.select(db.outings).getSingle()).deletedAt, now);
    await outings.restore('x');
    expect(await outings.watchAll().first, hasLength(1));
  });

  test('bills and outings watched together each see their changes', () async {
    // Drift shares one stream between watched queries with the same SQL.
    var titles = <String?>[], names = <String>[], paid = 0;
    final subscriptions = [
      outings.watchAll().listen((all) {
        names = [for (final o in all) o.title];
        paid = all.fold(0, (n, o) => n + o.payments.length);
      }),
      bills.watchAll().listen((all) {
        titles = [for (final b in all) b.title];
      }),
    ];
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 30));
    await settle();

    await bills.save(
      Bill(id: 'b1', title: 'Dinner', currency: Currency.jod, people: const []),
    );
    await settle();
    expect(titles, ['Dinner']);

    await outings.save(outing('x'));
    await outings.addPayment('x', payment('p1'));
    await settle();
    expect(names, ['Outing x']);
    expect(paid, 1);

    for (final s in subscriptions) {
      await s.cancel();
    }
  });

  test('a bill keeps its outing, payer and linked people', () async {
    final bill = Bill(
      id: 'b1',
      currency: Currency.jod,
      createdAt: DateTime(2026, 11, 20),
      outingId: 'x',
      paidBy: 'b1-o',
      people: [
        Person(id: 'b1-a', name: 'Ahmad'),
        Person(id: 'b1-o', name: 'Omar', memberId: 'b0-o'),
      ],
    );
    await bills.save(bill);
    final loaded = (await bills.getById('b1'))!;
    expect(loaded.outingId, 'x');
    expect(loaded.paidBy, 'b1-o');
    expect(loaded.people.map((p) => p.memberKey), ['b1-a', 'b0-o']);

    await bills.save(loaded.copyWith(outingId: () => null, paidBy: () => null));
    final out = (await bills.getById('b1'))!;
    expect(out.outingId, isNull);
    expect(out.paidBy, isNull);
  });

  test('a v1.1.6 database (schema 5) upgrades and keeps its bills', () async {
    openTestDatabase(); // loads sqlite on Windows
    final file = File(
      '${Directory.systemTemp.createTempSync('fixer').path}/v5.sqlite',
    );
    sqlite.sqlite3.open(file.path)
      ..execute(schema5)
      ..dispose();

    final upgraded = AppDatabase(NativeDatabase(file));
    addTearDown(upgraded.close);
    final repo = DriftBillRepository(upgraded, clock: () => now);
    final lunch = (await repo.getById('b1'))!;
    expect(lunch.title, 'Lunch');
    expect(lunch.taxRate, 1600);
    expect(lunch.tagIds, {'tag-food'});
    expect(lunch.people.last.phone, '+962791234567');
    expect(lunch.sharedItems.single.shares, {'a': 1, 'o': 2});
    expect(lunch.outingId, isNull);
    expect(lunch.paidBy, isNull);

    // And it can be put in an outing.
    final upgradedOutings = DriftOutingRepository(upgraded, clock: () => now);
    await upgradedOutings.save(outing('x'));
    await upgradedOutings.addPayment('x', payment('p1'));
    await repo.save(lunch.copyWith(outingId: () => 'x', paidBy: () => 'o'));
    expect((await repo.getById('b1'))!.paidBy, 'o');
    expect(
      (await upgradedOutings.watchAll().first).single.payments,
      hasLength(1),
    );
  });
}
