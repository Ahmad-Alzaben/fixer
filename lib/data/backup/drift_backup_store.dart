import 'package:drift/drift.dart';
import 'package:fixer/data/db/app_database.dart';
import 'package:fixer/features/backup/application/backup_service.dart';
import 'package:fixer/features/backup/domain/backup.dart';

/// [BackupStore] for the local SQLite database. Rows are written with
/// Drift's JSON form (dates as milliseconds since the epoch).
///
/// Merging goes bill by bill: the copy with the later `updatedAt` wins with
/// all its people and items (saving a bill rewrites them all). Outings, the
/// payments marked in them, tags and templates are merged one by one the
/// same way; a new tag or template that matches one here (same tag name, same
/// template name and text) is taken as that one, so merging twice adds
/// nothing.
class DriftBackupStore implements BackupStore {
  DriftBackupStore(this._db);

  final AppDatabase _db;

  @override
  int get schemaVersion => _db.schemaVersion;

  @override
  Future<Map<String, Object?>> dump() => _db.transaction(() async {
    List<Map<String, Object?>> json(List<DataClass> rows) => [
      for (final r in rows) r.toJson(),
    ];
    return {
      'bills': json(await _db.select(_db.bills).get()),
      'people': json(await _db.select(_db.people).get()),
      'items': json(await _db.select(_db.items).get()),
      'sharedItems': json(await _db.select(_db.sharedItems).get()),
      'sharedItemShares': json(await _db.select(_db.sharedItemShares).get()),
      'tags': json(await _db.select(_db.tags).get()),
      'billTags': json(await _db.select(_db.billTags).get()),
      'messageTemplates': json(await _db.select(_db.messageTemplates).get()),
      'outings': json(await _db.select(_db.outings).get()),
      'outingPayments': json(await _db.select(_db.outingPayments).get()),
    };
  });

  @override
  Future<ImportResult> restore(
    Map<String, Object?> data,
    ImportMode mode,
  ) async {
    final rows = _Rows.parse(data);
    try {
      return await _db.transaction(
        () => switch (mode) {
          ImportMode.replace => _replace(rows),
          ImportMode.merge => _merge(rows),
        },
      );
    } on BackupFormatException {
      rethrow;
    } on Exception {
      // e.g. an item pointing at a person the file does not have.
      throw const BackupFormatException('This backup is damaged.');
    }
  }

  Future<ImportResult> _replace(_Rows rows) async {
    await _db.delete(_db.sharedItemShares).go();
    await _db.delete(_db.sharedItems).go();
    await _db.delete(_db.items).go();
    await _db.delete(_db.billTags).go();
    await _db.delete(_db.people).go();
    await _db.delete(_db.bills).go();
    await _db.delete(_db.tags).go();
    await _db.delete(_db.messageTemplates).go();
    await _db.delete(_db.outingPayments).go();
    await _db.delete(_db.outings).go();

    await _db.batch((b) {
      b.insertAll(_db.bills, rows.bills);
      b.insertAll(_db.people, rows.people);
      b.insertAll(_db.items, rows.items);
      b.insertAll(_db.sharedItems, rows.sharedItems);
      b.insertAll(_db.sharedItemShares, rows.sharedItemShares);
      b.insertAll(_db.tags, rows.tags);
      b.insertAll(_db.billTags, rows.billTags);
      b.insertAll(_db.messageTemplates, rows.templates);
      b.insertAll(_db.outings, rows.outings);
      b.insertAll(_db.outingPayments, rows.outingPayments);
    });
    await _oneDefaultTemplate(keep: null);
    return ImportResult(
      added: rows.bills.where((b) => b.deletedAt == null).length,
    );
  }

  Future<ImportResult> _merge(_Rows rows) async {
    final tagIds = await _mergeTags(rows.tags);
    await _mergeOutings(rows);

    final local = {for (final b in await _db.select(_db.bills).get()) b.id: b};
    var added = 0, updated = 0, removed = 0;
    for (final bill in rows.bills) {
      final mine = local[bill.id];
      if (mine != null && !bill.updatedAt.isAfter(mine.updatedAt)) continue;
      final wasLive = mine != null && mine.deletedAt == null;
      final isLive = bill.deletedAt == null;
      if (isLive && !wasLive) added++;
      if (isLive && wasLive) updated++;
      if (!isLive && wasLive) removed++;

      if (mine != null) await _deleteChildren(bill.id);
      await _db.into(_db.bills).insertOnConflictUpdate(bill);
      bool ofBill(String billId) => billId == bill.id;
      await _db.batch((b) {
        b.insertAll(_db.people, rows.people.where((r) => ofBill(r.billId)));
        b.insertAll(_db.items, rows.items.where((r) => ofBill(r.billId)));
        b.insertAll(
          _db.sharedItems,
          rows.sharedItems.where((r) => ofBill(r.billId)),
        );
        b.insertAll(
          _db.sharedItemShares,
          rows.sharedItemShares.where((r) => ofBill(r.billId)),
        );
        b.insertAll(_db.billTags, [
          for (final t in rows.billTags)
            if (ofBill(t.billId)) t.copyWith(tagId: tagIds[t.tagId] ?? t.tagId),
        ], mode: InsertMode.insertOrReplace);
      });
    }

    final defaultBefore = await (_db.select(
      _db.messageTemplates,
    )..where((t) => t.isDefault & t.deletedAt.isNull())).get();
    await _mergeTemplates(rows.templates);
    await _oneDefaultTemplate(
      keep: defaultBefore.isEmpty ? null : defaultBefore.first.id,
    );
    return ImportResult(added: added, updated: updated, removed: removed);
  }

  Future<void> _deleteChildren(String billId) async {
    await (_db.delete(
      _db.sharedItemShares,
    )..where((r) => r.billId.equals(billId))).go();
    await (_db.delete(
      _db.sharedItems,
    )..where((r) => r.billId.equals(billId))).go();
    await (_db.delete(_db.items)..where((r) => r.billId.equals(billId))).go();
    await (_db.delete(
      _db.billTags,
    )..where((r) => r.billId.equals(billId))).go();
    await (_db.delete(_db.people)..where((r) => r.billId.equals(billId))).go();
  }

  Future<void> _mergeOutings(_Rows rows) async {
    final outings = {
      for (final o in await _db.select(_db.outings).get()) o.id: o.updatedAt,
    };
    final payments = {
      for (final p in await _db.select(_db.outingPayments).get())
        p.id: p.updatedAt,
    };
    bool isNewer(DateTime theirs, DateTime? mine) =>
        mine == null || theirs.isAfter(mine);
    await _db.batch((b) {
      b.insertAllOnConflictUpdate(
        _db.outings,
        rows.outings.where((o) => isNewer(o.updatedAt, outings[o.id])),
      );
      b.insertAllOnConflictUpdate(
        _db.outingPayments,
        rows.outingPayments.where((p) => isNewer(p.updatedAt, payments[p.id])),
      );
    });
  }

  /// Returns backup tag id → the tag here with the same name, for tags that
  /// were made separately on each phone.
  Future<Map<String, String>> _mergeTags(List<TagRow> incoming) async {
    final local = {for (final t in await _db.select(_db.tags).get()) t.id: t};
    final byName = {
      for (final t in local.values)
        if (t.deletedAt == null) t.name.trim().toLowerCase(): t.id,
    };
    var position = local.values.fold(
      -1,
      (m, t) => t.position > m ? t.position : m,
    );
    final sameAs = <String, String>{};
    for (final tag in incoming) {
      final mine = local[tag.id];
      if (mine == null) {
        final same = byName[tag.name.trim().toLowerCase()];
        if (same != null && tag.deletedAt == null) {
          sameAs[tag.id] = same;
          continue;
        }
        await _db.into(_db.tags).insert(tag.copyWith(position: ++position));
      } else if (tag.updatedAt.isAfter(mine.updatedAt)) {
        await _db.into(_db.tags).insertOnConflictUpdate(tag);
      }
    }
    return sameAs;
  }

  Future<void> _mergeTemplates(List<TemplateRow> incoming) async {
    final local = {
      for (final t in await _db.select(_db.messageTemplates).get()) t.id: t,
    };
    var position = local.values.fold(
      -1,
      (m, t) => t.position > m ? t.position : m,
    );
    for (final template in incoming) {
      final mine = local[template.id];
      if (mine == null) {
        final duplicate = local.values.any(
          (t) =>
              t.deletedAt == null &&
              t.name == template.name &&
              t.body == template.body,
        );
        if (duplicate || template.deletedAt != null) continue;
        await _db
            .into(_db.messageTemplates)
            .insert(template.copyWith(position: ++position));
      } else if (template.updatedAt.isAfter(mine.updatedAt)) {
        await _db
            .into(_db.messageTemplates)
            .insertOnConflictUpdate(template.copyWith(position: mine.position));
      }
    }
  }

  /// Leaves exactly one default among the live templates: [keep] if it is
  /// one of them, else the first.
  Future<void> _oneDefaultTemplate({required String? keep}) async {
    final live =
        await (_db.select(_db.messageTemplates)
              ..where((t) => t.deletedAt.isNull())
              ..orderBy([(t) => OrderingTerm.asc(t.position)]))
            .get();
    if (live.isEmpty) return;
    final defaults = live.where((t) => t.isDefault).toList();
    if (defaults.length == 1) return;
    final chosen = defaults.any((t) => t.id == keep)
        ? keep!
        : (defaults.isEmpty ? live.first : defaults.first).id;
    await _db
        .update(_db.messageTemplates)
        .write(const MessageTemplatesCompanion(isDefault: Value(false)));
    await (_db.update(_db.messageTemplates)..where((t) => t.id.equals(chosen)))
        .write(const MessageTemplatesCompanion(isDefault: Value(true)));
  }
}

class _Rows {
  _Rows({
    required this.bills,
    required this.people,
    required this.items,
    required this.sharedItems,
    required this.sharedItemShares,
    required this.tags,
    required this.billTags,
    required this.templates,
    required this.outings,
    required this.outingPayments,
  });

  final List<BillRow> bills;
  final List<PersonRow> people;
  final List<ItemRow> items;
  final List<SharedItemRow> sharedItems;
  final List<SharedItemShareRow> sharedItemShares;
  final List<TagRow> tags;
  final List<BillTagRow> billTags;
  final List<TemplateRow> templates;
  final List<OutingRow> outings;
  final List<OutingPaymentRow> outingPayments;

  static _Rows parse(Map<String, Object?> data) {
    List<T> table<T>(String name, T Function(Map<String, dynamic>) fromJson) {
      final rows = data[name] ?? const <Object?>[];
      if (rows is! List) throw const BackupFormatException(_damaged);
      return [
        for (final row in rows)
          if (row is Map<String, dynamic>)
            fromJson(row)
          else
            throw const BackupFormatException(_damaged),
      ];
    }

    try {
      return _Rows(
        bills: table('bills', BillRow.fromJson),
        people: table('people', PersonRow.fromJson),
        items: table('items', ItemRow.fromJson),
        sharedItems: table('sharedItems', SharedItemRow.fromJson),
        sharedItemShares: table(
          'sharedItemShares',
          SharedItemShareRow.fromJson,
        ),
        tags: table('tags', TagRow.fromJson),
        billTags: table('billTags', BillTagRow.fromJson),
        templates: table('messageTemplates', TemplateRow.fromJson),
        outings: table('outings', OutingRow.fromJson),
        outingPayments: table('outingPayments', OutingPaymentRow.fromJson),
      );
    } on BackupFormatException {
      rethrow;
    } on Object {
      // A missing or mistyped value (TypeError).
      throw const BackupFormatException(_damaged);
    }
  }

  static const _damaged = 'This backup is damaged.';
}
