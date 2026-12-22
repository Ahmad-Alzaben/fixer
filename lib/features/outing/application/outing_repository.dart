import 'package:fixer/features/outing/domain/outing.dart';

/// Saved outings. Their bills are saved by `BillRepository`.
abstract interface class OutingRepository {
  /// Non-deleted outings with their payments, newest first.
  Stream<List<Outing>> watchAll();

  /// Inserts an outing or updates its title. Payments are not touched.
  Future<void> save(Outing outing);

  /// Soft delete; [restore] undoes it. Its bills are kept and go back to
  /// being ordinary bills.
  Future<void> delete(String id);
  Future<void> restore(String id);

  /// Marks a payment as made.
  Future<void> addPayment(String outingId, OutingPayment payment);

  Future<void> removePayment(String paymentId);
}
