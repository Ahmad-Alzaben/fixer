import 'package:fixer/core/clock.dart';
import 'package:fixer/core/ids.dart';
import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/money/money.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/bill/domain/bill_calculation.dart';
import 'package:fixer/features/bill/domain/bill_calculator.dart';
import 'package:fixer/features/settings/application/settings_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The bill currently being edited on the Split tab.
final billEditorProvider = NotifierProvider<BillEditor, Bill>(BillEditor.new);

final billCalculatorProvider = Provider<BillCalculator>(
  (ref) => const BillCalculator(),
);

/// Live results, recomputed whenever the bill changes.
final billCalculationProvider = Provider<BillCalculation>(
  (ref) => ref
      .watch(billCalculatorProvider)
      .calculate(ref.watch(billEditorProvider)),
);

/// Editing commands for the current bill. State is always a valid [Bill].
class BillEditor extends Notifier<Bill> {
  String _newId() => ref.read(idGeneratorProvider)();
  DateTime _now() => ref.read(clockProvider)();

  @override
  Bill build() {
    // A tax setting changed before anything was priced (e.g. right after
    // opening the app) applies to the bill being started.
    ref.listen(preferencesProvider, (_, prefs) {
      if (!state.hasNoAmounts) return;
      state = state.copyWith(
        taxRate: prefs.taxRate,
        taxMode: prefs.defaultTaxMode,
      );
    });
    return _newBill();
  }

  Bill _newBill() {
    final prefs = ref.read(preferencesProvider);
    return Bill(
      id: _newId(),
      currency: prefs.defaultCurrency,
      people: const [],
      createdAt: _now(),
      // New bills share fees and discount equally; switchable per bill.
      splitMode: SplitMode.equal,
      taxMode: prefs.defaultTaxMode,
      taxRate: prefs.taxRate,
    );
  }

  void setSplitMode(SplitMode mode) => state = state.copyWith(splitMode: mode);

  /// A bill without a rate (e.g. saved before tax existed) takes the rate
  /// from Settings when tax is switched on.
  void setTaxMode(TaxMode mode) => state = state.copyWith(
    taxMode: mode,
    taxRate: state.taxRate == 0 && mode != TaxMode.none
        ? ref.read(preferencesProvider).taxRate
        : null,
  );

  void reset() => state = _newBill();

  /// Continue editing a saved bill.
  void open(Bill bill) => state = bill;

  /// Start a new bill with the same people, items, fees and tags.
  /// Every id is new so the copy is saved as a separate bill.
  void duplicate(Bill bill) {
    final newIds = {for (final p in bill.people) p.id: _newId()};
    state = bill.copyWith(
      id: _newId(),
      createdAt: _now,
      people: [
        for (final p in bill.people)
          p.copyWith(
            id: newIds[p.id],
            items: [for (final i in p.items) i.copyWith(id: _newId())],
          ),
      ],
      sharedItems: [
        for (final i in bill.sharedItems)
          i.copyWith(
            id: _newId(),
            shares: {
              for (final MapEntry(:key, :value) in i.shares.entries)
                newIds[key]!: value,
            },
          ),
      ],
    );
  }

  void toggleTag(String tagId) {
    final tags = {...state.tagIds};
    if (!tags.remove(tagId)) tags.add(tagId);
    state = state.copyWith(tagIds: tags);
  }

  void setTitle(String title) {
    final trimmed = title.trim();
    state = state.copyWith(title: () => trimmed.isEmpty ? null : trimmed);
  }

  bool get canChangeCurrency => state.hasNoAmounts;

  void setCurrency(Currency currency) {
    if (!canChangeCurrency) {
      throw StateError('Currency can only change before amounts are entered');
    }
    state = state.copyWith(
      currency: currency,
      people: [
        for (final p in state.people)
          p.copyWith(
            items: [
              for (final i in p.items)
                i.copyWith(price: Money(i.price.minorUnits, currency)),
            ],
          ),
      ],
      sharedItems: [
        for (final i in state.sharedItems)
          i.copyWith(price: Money(i.price.minorUnits, currency)),
      ],
    );
  }

  // People ------------------------------------------------------------------

  /// Adds a person and returns their id. [phone] and [contactId] are set when
  /// the person comes from the phone's contacts.
  String addPerson(String name, {String? phone, String? contactId}) {
    final valid = _validName(name);
    final yourName = ref.read(preferencesProvider).yourName;
    // Your own name marks you as "Me" (for reports), unless someone already is.
    final isMe =
        yourName != null &&
        valid.toLowerCase() == yourName.toLowerCase() &&
        state.me == null;
    final person = Person(
      id: _newId(),
      name: valid,
      isMe: isMe,
      phone: phone,
      contactId: contactId,
    );
    state = state.copyWith(people: [...state.people, person]);
    return person.id;
  }

  void renamePerson(String personId, String name) {
    final valid = _validName(name);
    _updatePerson(personId, (p) => p.copyWith(name: valid));
  }

  /// Removes a person and returns a callback that puts them back in place.
  /// They leave every shared item; an item nobody shares any more is
  /// removed. Undo gives them their parts back and restores those items.
  void Function() removePerson(String personId) {
    final index = state.people.indexWhere((p) => p.id == personId);
    if (index < 0) return () {};
    final removed = state.people[index];
    final before = state.sharedItems;
    state = state.copyWith(
      people: [...state.people]..removeAt(index),
      sharedItems: [
        for (final i in before)
          if (!i.shares.containsKey(personId))
            i
          else if (i.shares.length > 1)
            i.copyWith(shares: {...i.shares}..remove(personId)),
      ],
    );
    return () {
      final people = [...state.people];
      people.insert(index.clamp(0, people.length), removed);
      final current = {for (final i in state.sharedItems) i.id: i};
      final restored = <SharedItem>[];
      for (final original in before) {
        final now = current.remove(original.id);
        final parts = original.shares[personId];
        if (now != null) {
          restored.add(
            parts == null
                ? now
                : now.copyWith(shares: {...now.shares, personId: parts}),
          );
        } else if (parts != null && original.shares.length == 1) {
          // Removed only because this person left.
          restored.add(original);
        }
      }
      state = state.copyWith(
        people: people,
        sharedItems: [...restored, ...current.values],
      );
    };
  }

  /// Marks [personId] as "Me" (clearing anyone else), or clears it if they
  /// already were.
  void toggleMe(String personId) {
    state = state.copyWith(
      people: [
        for (final p in state.people)
          p.copyWith(isMe: p.id == personId && !p.isMe),
      ],
    );
  }

  // Items -------------------------------------------------------------------

  /// Adds an item to a person and returns the item id.
  String addItem(String personId, Money price, {String? description}) {
    final item = BillItem(
      id: _newId(),
      price: price,
      description: _cleanDescription(description),
    );
    _updatePerson(personId, (p) => p.copyWith(items: [...p.items, item]));
    return item.id;
  }

  void updateItem(
    String personId,
    String itemId, {
    Money? price,
    String? description,
  }) {
    _updatePerson(
      personId,
      (p) => p.copyWith(
        items: [
          for (final i in p.items)
            if (i.id == itemId)
              i.copyWith(
                price: price,
                // null = keep the current description; '' clears it.
                description: description == null
                    ? null
                    : () => _cleanDescription(description),
              )
            else
              i,
        ],
      ),
    );
  }

  void removeItem(String personId, String itemId) {
    _updatePerson(
      personId,
      (p) => p.copyWith(items: p.items.where((i) => i.id != itemId).toList()),
    );
  }

  // Shared items ------------------------------------------------------------

  /// Adds an item split between people by [shares] (person id → parts) and
  /// returns its id.
  String addSharedItem(
    Money price,
    Map<String, int> shares, {
    String? description,
  }) {
    final item = SharedItem(
      id: _newId(),
      price: price,
      shares: shares,
      description: _cleanDescription(description),
    );
    state = state.copyWith(sharedItems: [...state.sharedItems, item]);
    return item.id;
  }

  void updateSharedItem(
    String itemId, {
    Money? price,
    String? description,
    Map<String, int>? shares,
  }) {
    state = state.copyWith(
      sharedItems: [
        for (final i in state.sharedItems)
          if (i.id == itemId)
            i.copyWith(
              price: price,
              shares: shares,
              // null = keep the current description; '' clears it.
              description: description == null
                  ? null
                  : () => _cleanDescription(description),
            )
          else
            i,
      ],
    );
  }

  void removeSharedItem(String itemId) {
    state = state.copyWith(
      sharedItems: state.sharedItems.where((i) => i.id != itemId).toList(),
    );
  }

  // Adjustments -------------------------------------------------------------

  void setServiceFee(Money value) => state = state.copyWith(serviceFee: value);
  void setDeliveryFee(Money value) =>
      state = state.copyWith(deliveryFee: value);
  void setDiscount(Money value) => state = state.copyWith(discount: value);

  // Helpers -----------------------------------------------------------------

  void _updatePerson(String personId, Person Function(Person) change) {
    state = state.copyWith(
      people: [for (final p in state.people) p.id == personId ? change(p) : p],
    );
  }

  static String _validName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError.value(name, 'name', 'is blank');
    return trimmed;
  }

  static String? _cleanDescription(String? description) {
    final trimmed = description?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }
}
