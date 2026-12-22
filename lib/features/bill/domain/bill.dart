import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/features/bill/domain/tax.dart';

/// One priced line on a person's order. Description is optional.
class BillItem {
  BillItem({required this.id, required this.price, this.description}) {
    if (price.isNegative) {
      throw ArgumentError.value(price, 'price', 'must not be negative');
    }
  }

  final String id;
  final String? description;
  final Money price;

  BillItem copyWith({
    String? id,
    Money? price,
    String? Function()? description,
  }) => BillItem(
    id: id ?? this.id,
    price: price ?? this.price,
    description: description != null ? description() : this.description,
  );
}

/// One priced line shared by several people. [shares] maps a person id to
/// their whole-number parts (all 1 = split equally; 4 and 3 = four sevenths
/// and three sevenths). Split by `splitSharedItem`.
class SharedItem {
  SharedItem({
    required this.id,
    required this.price,
    required Map<String, int> shares,
    this.description,
  }) : shares = Map.unmodifiable(shares) {
    if (price.isNegative) {
      throw ArgumentError.value(price, 'price', 'must not be negative');
    }
    if (shares.isEmpty) {
      throw ArgumentError.value(shares, 'shares', 'needs at least one person');
    }
    if (shares.values.any((parts) => parts < 1)) {
      throw ArgumentError.value(shares, 'shares', 'parts must be at least 1');
    }
  }

  final String id;
  final String? description;
  final Money price;
  final Map<String, int> shares;

  SharedItem copyWith({
    String? id,
    Money? price,
    String? Function()? description,
    Map<String, int>? shares,
  }) => SharedItem(
    id: id ?? this.id,
    price: price ?? this.price,
    description: description != null ? description() : this.description,
    shares: shares ?? this.shares,
  );
}

/// Someone sharing the bill. [isMe] marks the app owner for reports.
/// [phone] and [contactId] are set when the person was picked from contacts.
///
/// A person belongs to one bill. On the bills of an outing, the same friend
/// is recognised by [memberKey].
class Person {
  Person({
    required this.id,
    required this.name,
    this.isMe = false,
    this.phone,
    this.contactId,
    this.memberId,
    List<BillItem> items = const [],
  }) : items = List.unmodifiable(items);

  final String id;
  final String name;
  final bool isMe;
  final String? phone;
  final String? contactId;

  /// The [memberKey] of this friend on an earlier bill of the same outing;
  /// null when this is the first bill they are on.
  final String? memberId;
  final List<BillItem> items;

  String get memberKey => memberId ?? id;

  Person copyWith({
    String? id,
    String? name,
    bool? isMe,
    String? Function()? memberId,
    List<BillItem>? items,
  }) => Person(
    id: id ?? this.id,
    name: name ?? this.name,
    isMe: isMe ?? this.isMe,
    phone: phone,
    contactId: contactId,
    memberId: memberId != null ? memberId() : this.memberId,
    items: items ?? this.items,
  );
}

/// How service fee, delivery fee and discount are shared between people.
enum SplitMode {
  /// Everyone pays the same share (the default for new bills).
  equal,

  /// Each person pays in proportion to what they ordered.
  proportional,
}

/// Whether the bill's prices include tax, or tax is added on top.
enum TaxMode {
  /// No tax (bills saved before tax existed load as this).
  none,

  /// Item prices already include tax; totals don't change, the tax part is
  /// only shown.
  included,

  /// Tax is added on top of items + service fee, after the discount.
  added,
}

/// A label for grouping bills (Food, Electronics, ...). A bill can have
/// several.
class Tag {
  const Tag({required this.id, required this.name});

  final String id;
  final String name;
}

/// The source data for one bill. Totals are derived by `BillCalculator`,
/// never stored here.
class Bill {
  Bill({
    required this.id,
    required this.currency,
    required List<Person> people,
    List<SharedItem> sharedItems = const [],
    this.title,
    this.createdAt,
    this.splitMode = SplitMode.proportional,
    this.taxMode = TaxMode.none,
    this.taxRate = 0,
    this.outingId,
    this.paidBy,
    Set<String> tagIds = const {},
    Money? serviceFee,
    Money? deliveryFee,
    Money? discount,
  }) : people = List.unmodifiable(people),
       sharedItems = List.unmodifiable(sharedItems),
       tagIds = Set.unmodifiable(tagIds),
       serviceFee = serviceFee ?? Money.zero(currency),
       deliveryFee = deliveryFee ?? Money.zero(currency),
       discount = discount ?? Money.zero(currency) {
    _checkAdjustment(this.serviceFee, 'serviceFee');
    _checkAdjustment(this.deliveryFee, 'deliveryFee');
    _checkAdjustment(this.discount, 'discount');
    if (taxRate < 0 || taxRate > maxTaxRate) {
      throw ArgumentError.value(taxRate, 'taxRate', 'must be 0 to 10000');
    }
    for (final person in this.people) {
      for (final item in person.items) {
        if (item.price.currency.code != currency.code) {
          throw ArgumentError(
            'Item ${item.id} is in ${item.price.currency.code}, '
            'bill is in ${currency.code}',
          );
        }
      }
    }
    final personIds = {for (final p in this.people) p.id};
    for (final item in this.sharedItems) {
      if (item.price.currency.code != currency.code) {
        throw ArgumentError(
          'Shared item ${item.id} is in ${item.price.currency.code}, '
          'bill is in ${currency.code}',
        );
      }
      if (!personIds.containsAll(item.shares.keys)) {
        throw ArgumentError(
          'Shared item ${item.id} has a person not on the bill',
        );
      }
    }
    if (paidBy != null && !personIds.contains(paidBy)) {
      throw ArgumentError.value(paidBy, 'paidBy', 'is not on the bill');
    }
    if (this.people.where((p) => p.isMe).length > 1) {
      throw ArgumentError('Only one person can be marked as Me');
    }
  }

  final String id;
  final String? title;
  final Currency currency;
  final List<Person> people;

  /// Items split between several people, in the order they were added.
  final List<SharedItem> sharedItems;

  final Money serviceFee;
  final Money deliveryFee;
  final Money discount;

  /// When the bill was first saved; null for a bill never saved.
  final DateTime? createdAt;

  final Set<String> tagIds;

  /// How fees and discount are shared. Bills saved before this option
  /// existed are proportional; new bills from the editor start as equal.
  final SplitMode splitMode;

  final TaxMode taxMode;

  /// Tax rate in basis points (1600 = 16%), copied from settings when the
  /// bill is created so later changes to the setting don't alter it.
  final int taxRate;

  /// The outing this bill is part of, if any.
  final String? outingId;

  /// Id of the person who paid the bill; null when nobody was chosen yet.
  final String? paidBy;

  /// Nullable fields ([title], [createdAt], [outingId], [paidBy]) take a
  /// function so they can be set to null.
  Bill copyWith({
    String? id,
    Currency? currency,
    List<Person>? people,
    List<SharedItem>? sharedItems,
    String? Function()? title,
    DateTime? Function()? createdAt,
    Set<String>? tagIds,
    SplitMode? splitMode,
    TaxMode? taxMode,
    int? taxRate,
    String? Function()? outingId,
    String? Function()? paidBy,
    Money? serviceFee,
    Money? deliveryFee,
    Money? discount,
  }) {
    final newCurrency = currency ?? this.currency;
    Money keep(Money m) => currency == null ? m : Money(m.minorUnits, currency);
    return Bill(
      id: id ?? this.id,
      currency: newCurrency,
      people: people ?? this.people,
      sharedItems: sharedItems ?? this.sharedItems,
      title: title != null ? title() : this.title,
      createdAt: createdAt != null ? createdAt() : this.createdAt,
      tagIds: tagIds ?? this.tagIds,
      splitMode: splitMode ?? this.splitMode,
      taxMode: taxMode ?? this.taxMode,
      taxRate: taxRate ?? this.taxRate,
      outingId: outingId != null ? outingId() : this.outingId,
      paidBy: paidBy != null ? paidBy() : this.paidBy,
      serviceFee: serviceFee ?? keep(this.serviceFee),
      deliveryFee: deliveryFee ?? keep(this.deliveryFee),
      discount: discount ?? keep(this.discount),
    );
  }

  /// True when no item, fee or discount has a non-zero amount.
  bool get hasNoAmounts =>
      serviceFee.isZero &&
      deliveryFee.isZero &&
      discount.isZero &&
      people.every((p) => p.items.every((i) => i.price.isZero)) &&
      sharedItems.every((i) => i.price.isZero);

  /// Worth keeping in history: someone has at least one priced item.
  bool get hasItems =>
      sharedItems.isNotEmpty || people.any((p) => p.items.isNotEmpty);

  /// The person who paid, if chosen.
  Person? get payer {
    for (final p in people) {
      if (p.id == paidBy) return p;
    }
    return null;
  }

  Person? get me {
    for (final p in people) {
      if (p.isMe) return p;
    }
    return null;
  }

  void _checkAdjustment(Money value, String name) {
    if (value.isNegative) {
      throw ArgumentError.value(value, name, 'must not be negative');
    }
    if (value.currency.code != currency.code) {
      throw ArgumentError.value(value, name, 'must be in ${currency.code}');
    }
  }
}
