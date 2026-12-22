import 'package:fixer/features/bill/domain/bill.dart';

/// One friend across the bills of an outing. [id] is their
/// `Person.memberKey` on every bill.
class OutingMember {
  const OutingMember({
    required this.id,
    required this.name,
    this.isMe = false,
    this.phone,
    this.contactId,
  });

  final String id;
  final String name;
  final bool isMe;
  final String? phone;
  final String? contactId;
}

/// Bills by the time they were made, oldest first.
List<Bill> oldestFirst(Iterable<Bill> bills) => bills.toList()
  ..sort((a, b) {
    final byDate = (a.createdAt ?? DateTime(0)).compareTo(
      b.createdAt ?? DateTime(0),
    );
    return byDate != 0 ? byDate : a.id.compareTo(b.id);
  });

/// Everyone on [bills], in the order they first appear. A name changed on a
/// later bill is the one shown.
List<OutingMember> outingMembers(Iterable<Bill> bills) {
  final members = <String, OutingMember>{};
  for (final bill in oldestFirst(bills)) {
    for (final p in bill.people) {
      final known = members[p.memberKey];
      members[p.memberKey] = OutingMember(
        id: p.memberKey,
        name: p.name,
        isMe: p.isMe || (known?.isMe ?? false),
        phone: known?.phone ?? p.phone,
        contactId: known?.contactId ?? p.contactId,
      );
    }
  }
  return members.values.toList();
}

bool _sameName(String a, String b) =>
    a.trim().toLowerCase() == b.trim().toLowerCase();

/// The member called [name], leaving out those in [except].
OutingMember? memberNamed(
  String name,
  List<OutingMember> members, {
  Set<String> except = const {},
}) {
  for (final m in members) {
    if (!except.contains(m.id) && _sameName(m.name, name)) return m;
  }
  return null;
}

/// Links the [people] of one bill to the [members] of the outing's other
/// bills. Someone already linked stays linked; the others are matched by
/// contact, then "Me", then name. Each member is used once, so a second
/// person with the same name is someone new.
List<Person> linkPeople(List<Person> people, List<OutingMember> members) {
  final known = {for (final m in members) m.id};
  final used = <String>{};
  final linked = {
    for (final p in people)
      if (known.contains(p.memberKey) && used.add(p.memberKey)) p.id,
  };

  OutingMember? match(Person p) {
    final free = members.where((m) => !used.contains(m.id));
    for (final m in free) {
      if (p.contactId != null && p.contactId == m.contactId) return m;
    }
    for (final m in free) {
      if (p.isMe && m.isMe) return m;
    }
    for (final m in free) {
      // Two different contacts can share a name.
      final otherContact =
          p.contactId != null &&
          m.contactId != null &&
          p.contactId != m.contactId;
      if (!otherContact && _sameName(p.name, m.name)) return m;
    }
    return null;
  }

  Person link(Person p) {
    final member = match(p);
    if (member == null) {
      return used.add(p.memberKey) ? p : p.copyWith(memberId: () => null);
    }
    used.add(member.id);
    return Person(
      id: p.id,
      name: p.name,
      isMe: p.isMe,
      phone: p.phone ?? member.phone,
      contactId: p.contactId ?? member.contactId,
      memberId: member.id,
      items: p.items,
    );
  }

  return [for (final p in people) linked.contains(p.id) ? p : link(p)];
}
