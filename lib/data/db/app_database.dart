import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:fixer/features/messaging/domain/message_template.dart';

part 'app_database.g.dart';

// Sync-ready schema: every row has a globally unique text id, an
// `updatedAt` timestamp and a nullable `deletedAt` tombstone instead of being
// hard-deleted. A future sync service can upload rows changed since the last
// sync, including deletions.

@DataClassName('BillRow')
class Bills extends Table {
  TextColumn get id => text()();
  TextColumn get title => text().nullable()();
  TextColumn get currency => text()();
  IntColumn get serviceFee => integer()();
  IntColumn get deliveryFee => integer()();
  IntColumn get discount => integer()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  /// 'equal' or 'proportional'. Bills saved before schema 3 get the default
  /// 'proportional', which is how they were calculated.
  TextColumn get splitMode =>
      text().withDefault(const Constant('proportional'))();

  /// 'none', 'included' or 'added'. Bills from before schema 4 have no tax.
  TextColumn get taxMode => text().withDefault(const Constant('none'))();

  /// Basis points (1600 = 16%).
  IntColumn get taxRate => integer().withDefault(const Constant(0))();

  /// The outing the bill is part of (schema 6). It may be a deleted one, so
  /// that undoing the delete brings its bills back.
  TextColumn get outingId => text().nullable()();

  /// Id of the person who paid (schema 6); null when nobody was chosen.
  TextColumn get paidBy => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PersonRow')
class People extends Table {
  TextColumn get id => text()();
  TextColumn get billId => text().references(Bills, #id)();
  IntColumn get position => integer()();
  TextColumn get name => text()();
  BoolColumn get isMe => boolean().withDefault(const Constant(false))();
  TextColumn get phone => text().nullable()();
  TextColumn get contactId => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  /// Who this is on the other bills of the outing (schema 6), see
  /// `Person.memberId`.
  TextColumn get memberId => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ItemRow')
class Items extends Table {
  TextColumn get id => text()();
  TextColumn get billId => text().references(Bills, #id)();
  TextColumn get personId => text().references(People, #id)();
  IntColumn get position => integer()();
  TextColumn get description => text().nullable()();
  IntColumn get price => integer()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// An item split between several people (schema 5). Who shares it, and
/// how many parts each, is in [SharedItemShares].
@DataClassName('SharedItemRow')
class SharedItems extends Table {
  TextColumn get id => text()();
  TextColumn get billId => text().references(Bills, #id)();
  IntColumn get position => integer()();
  TextColumn get description => text().nullable()();
  IntColumn get price => integer()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SharedItemShareRow')
class SharedItemShares extends Table {
  TextColumn get billId => text().references(Bills, #id)();
  TextColumn get itemId => text().references(SharedItems, #id)();
  TextColumn get personId => text().references(People, #id)();
  IntColumn get parts => integer()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {itemId, personId};
}

@DataClassName('TagRow')
class Tags extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get position => integer()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('BillTagRow')
class BillTags extends Table {
  TextColumn get billId => text().references(Bills, #id)();
  TextColumn get tagId => text().references(Tags, #id)();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {billId, tagId};
}

/// Several bills settled together (schema 6).
@DataClassName('OutingRow')
class Outings extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Money given from one friend to another, marked as paid (schema 6).
@DataClassName('OutingPaymentRow')
class OutingPayments extends Table {
  TextColumn get id => text()();
  TextColumn get outingId => text().references(Outings, #id)();
  TextColumn get fromMember => text()();
  TextColumn get fromName => text()();
  TextColumn get toMember => text()();
  TextColumn get toName => text()();
  IntColumn get amount => integer()();
  TextColumn get currency => text()();
  DateTimeColumn get paidAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TemplateRow')
class MessageTemplates extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get body => text()();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  IntColumn get position => integer()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Default categories. Fixed ids so they match across devices after sync.
const defaultTags = [
  ('tag-food', 'Food'),
  ('tag-groceries', 'Groceries'),
  ('tag-electronics', 'Electronics'),
  ('tag-transport', 'Transport'),
  ('tag-entertainment', 'Entertainment'),
  ('tag-utilities', 'Utilities'),
  ('tag-other', 'Other'),
];

@DriftDatabase(
  tables: [
    Bills,
    People,
    Items,
    SharedItems,
    SharedItemShares,
    Tags,
    BillTags,
    MessageTemplates,
    Outings,
    OutingPayments,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// The on-device database file (`fixer.sqlite` in app documents).
  factory AppDatabase.onDevice() => AppDatabase(driftDatabase(name: 'fixer'));

  // v1: bills, people, items, tags. v2: message templates.
  // v3: bills.split_mode. v4: bills.tax_mode, bills.tax_rate.
  // v5: shared_items, shared_item_shares.
  // v6: outings, outing_payments, bills.outing_id, bills.paid_by,
  // people.member_id.
  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      final now = DateTime.now();
      await batch((b) {
        for (final (i, (id, name)) in defaultTags.indexed) {
          b.insert(
            tags,
            TagsCompanion.insert(
              id: id,
              name: name,
              position: i,
              updatedAt: now,
            ),
          );
        }
      });
      await _seedDefaultTemplate(now);
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(messageTemplates);
        await _seedDefaultTemplate(DateTime.now());
      }
      if (from < 3) {
        await m.addColumn(bills, bills.splitMode);
      }
      if (from < 4) {
        await m.addColumn(bills, bills.taxMode);
        await m.addColumn(bills, bills.taxRate);
      }
      if (from < 5) {
        await m.createTable(sharedItems);
        await m.createTable(sharedItemShares);
      }
      if (from < 6) {
        await m.addColumn(bills, bills.outingId);
        await m.addColumn(bills, bills.paidBy);
        await m.addColumn(people, people.memberId);
        await m.createTable(outings);
        await m.createTable(outingPayments);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  Future<void> _seedDefaultTemplate(DateTime now) =>
      into(messageTemplates).insert(
        MessageTemplatesCompanion.insert(
          id: MessageTemplate.builtIn.id,
          name: MessageTemplate.builtIn.name,
          body: MessageTemplate.builtIn.body,
          isDefault: const Value(true),
          position: 0,
          updatedAt: now,
        ),
      );
}
