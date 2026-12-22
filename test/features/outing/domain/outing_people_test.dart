import 'package:fixer/core/money/currency.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/outing/domain/outing_people.dart';
import 'package:flutter_test/flutter_test.dart';

Bill bill(String id, List<Person> people, {int hour = 12}) => Bill(
  id: id,
  currency: Currency.jod,
  createdAt: DateTime(2026, 12, 22, hour),
  outingId: 'out',
  people: people,
);

void main() {
  final dinner = bill('dinner', [
    Person(id: 'd1', name: 'Ahmad', isMe: true),
    Person(id: 'd2', name: 'Omar', phone: '0791', contactId: 'c1'),
    Person(id: 'd3', name: 'Sara'),
  ]);

  List<String> keys(List<Person> people) => [
    for (final p in people) p.memberKey,
  ];

  test('members: one per friend, newest name, first known number', () {
    final members = outingMembers([
      bill('coffee', [
        Person(id: 'k1', name: 'Omar K', memberId: 'd2'),
        Person(id: 'k2', name: 'Lina'),
      ], hour: 15),
      dinner,
    ]);
    expect(members.map((m) => (m.id, m.name, m.phone)), [
      ('d1', 'Ahmad', null),
      ('d2', 'Omar K', '0791'),
      ('d3', 'Sara', null),
      ('k2', 'Lina', null),
    ]);
    expect(members.first.isMe, isTrue);
  });

  test('people are matched by contact, then Me, then name', () {
    final linked = linkPeople([
      Person(id: 'a', name: ' sara '),
      Person(id: 'b', name: 'Omar Work', contactId: 'c1'),
      Person(id: 'c', name: 'Me', isMe: true),
      Person(id: 'd', name: 'Lina'),
    ], outingMembers([dinner]));
    expect(keys(linked), ['d3', 'd2', 'd1', 'd']);
  });

  test('two contacts with the same name are two people', () {
    final linked = linkPeople([
      Person(id: 'a', name: 'Omar', contactId: 'c9'),
    ], outingMembers([dinner]));
    expect(keys(linked), ['a']);
  });

  test('a friend is matched once; a second same name is someone else', () {
    final linked = linkPeople([
      Person(id: 'a', name: 'Sara'),
      Person(id: 'b', name: 'Sara'),
    ], outingMembers([dinner]));
    expect(keys(linked), ['d3', 'b']);
  });

  test('a typed name picks up the number saved on another bill', () {
    final linked = linkPeople([
      Person(id: 'a', name: 'omar'),
    ], outingMembers([dinner]));
    expect(linked.single.phone, '0791');
    expect(linked.single.contactId, 'c1');
    expect(linked.single.name, 'omar');
  });

  test('someone already linked stays linked after a rename', () {
    final linked = linkPeople([
      Person(id: 'a', name: 'Sarah', memberId: 'd3'),
      Person(id: 'b', name: 'Sara'),
    ], outingMembers([dinner]));
    expect(keys(linked), ['d3', 'b']);
  });
}
