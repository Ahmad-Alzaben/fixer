import 'package:drift/drift.dart';
import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/data/db/app_database.dart';
import 'package:fixer/features/outing/application/outing_repository.dart';
import 'package:fixer/features/outing/domain/outing.dart';

/// [OutingRepository] backed by the local SQLite database.
class DriftOutingRepository implements OutingRepository {
  DriftOutingRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  @override
  Stream<List<Outing>> watchAll() => _db
      // Re-query whenever either table changes. The SQL has to differ from
      // the one in DriftBillRepository.watchAll: Drift gives queries with the
      // same SQL the same stream, whatever tables they read from.
      .customSelect(
        "SELECT 'outings'",
        readsFrom: {_db.outings, _db.outingPayments},
      )
      .watch()
      .asyncMap((_) => _load());

  Future<List<Outing>> _load() async {
    final outings =
        await (_db.select(_db.outings)
              ..where((o) => o.deletedAt.isNull())
              ..orderBy([(o) => OrderingTerm.desc(o.createdAt)]))
            .get();
    final payments =
        await (_db.select(_db.outingPayments)
              ..where((p) => p.deletedAt.isNull())
              ..orderBy([
                (p) => OrderingTerm.asc(p.paidAt),
                (p) => OrderingTerm.asc(p.id),
              ]))
            .get();
    return [
      for (final o in outings)
        Outing(
          id: o.id,
          title: o.title,
          createdAt: o.createdAt,
          payments: [
            for (final p in payments)
              if (p.outingId == o.id)
                OutingPayment(
                  id: p.id,
                  from: p.fromMember,
                  fromName: p.fromName,
                  to: p.toMember,
                  toName: p.toName,
                  amount: Money(
                    p.amount,
                    Currency.byCode(p.currency) ?? Currency.defaultCurrency,
                  ),
                  paidAt: p.paidAt,
                ),
          ],
        ),
    ];
  }

  @override
  Future<void> save(Outing outing) => _db
      .into(_db.outings)
      .insertOnConflictUpdate(
        OutingsCompanion.insert(
          id: outing.id,
          title: outing.title,
          createdAt: outing.createdAt,
          updatedAt: _clock(),
        ),
      );

  @override
  Future<void> delete(String id) => _setDeleted(id, _clock());

  @override
  Future<void> restore(String id) => _setDeleted(id, null);

  Future<void> _setDeleted(String id, DateTime? deletedAt) =>
      (_db.update(_db.outings)..where((o) => o.id.equals(id))).write(
        OutingsCompanion(
          deletedAt: Value(deletedAt),
          updatedAt: Value(_clock()),
        ),
      );

  @override
  Future<void> addPayment(String outingId, OutingPayment payment) => _db
      .into(_db.outingPayments)
      .insert(
        OutingPaymentsCompanion.insert(
          id: payment.id,
          outingId: outingId,
          fromMember: payment.from,
          fromName: payment.fromName,
          toMember: payment.to,
          toName: payment.toName,
          amount: payment.amount.minorUnits,
          currency: payment.amount.currency.code,
          paidAt: payment.paidAt,
          updatedAt: _clock(),
        ),
      );

  @override
  Future<void> removePayment(String paymentId) {
    final now = _clock();
    return (_db.update(
      _db.outingPayments,
    )..where((p) => p.id.equals(paymentId))).write(
      OutingPaymentsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  }
}
