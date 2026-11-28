import 'package:fixer/core/money/money.dart';
import 'package:fixer/features/bill/application/bill_editor.dart';

/// A reviewed receipt line and the people it belongs to.
class AssignedLine {
  AssignedLine({required this.price, required this.people, this.description}) {
    if (people.isEmpty) {
      throw ArgumentError.value(people, 'people', 'needs at least one person');
    }
  }

  final Money price;
  final String? description;
  final Set<String> people;
}

/// Adds reviewed receipt lines to the bill: a line for one person becomes
/// their item, a line for several becomes a shared item split equally
/// (parts can be changed afterwards on the shared item). A recognised
/// [serviceFee], [deliveryFee] or [discount] replaces the bill's.
void addScannedLines(
  BillEditor editor,
  List<AssignedLine> lines, {
  Money? serviceFee,
  Money? deliveryFee,
  Money? discount,
}) {
  for (final line in lines) {
    if (line.people.length == 1) {
      editor.addItem(
        line.people.single,
        line.price,
        description: line.description,
      );
    } else {
      editor.addSharedItem(line.price, {
        for (final id in line.people) id: 1,
      }, description: line.description);
    }
  }
  if (serviceFee != null) editor.setServiceFee(serviceFee);
  if (deliveryFee != null) editor.setDeliveryFee(deliveryFee);
  if (discount != null) editor.setDiscount(discount);
}
