import 'package:fixer/core/theme/app_theme.dart';
import 'package:fixer/core/widgets/section_label.dart';
import 'package:fixer/features/bill/application/providers.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/history/presentation/bill_tile.dart';
import 'package:fixer/features/outing/application/outing_providers.dart';
import 'package:fixer/features/outing/domain/settle_up.dart';
import 'package:fixer/features/outing/presentation/widgets/outing_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// Saved bills grouped by month, with search and tag filters. The bills of an
/// outing are listed inside it, not on their own.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  String _query = '';
  final _selectedTags = <String>{};

  bool _matches(Bill bill) {
    if (_selectedTags.isNotEmpty && !bill.tagIds.any(_selectedTags.contains)) {
      return false;
    }
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return (bill.title ?? '').toLowerCase().contains(q) ||
        bill.people.any((p) => p.name.toLowerCase().contains(q));
  }

  /// An outing shows up when one of its bills does, or by its own name.
  bool _matchesOuting(OutingSummary outing) =>
      outing.bills.any(_matches) ||
      (_selectedTags.isEmpty &&
          outing.outing.title.toLowerCase().contains(
            _query.trim().toLowerCase(),
          ));

  @override
  Widget build(BuildContext context) {
    final bills = ref.watch(savedBillsProvider);
    final outings = ref.watch(outingSummariesProvider);
    final tags = ref.watch(tagsProvider).value ?? const <Tag>[];
    final tagNames = {for (final t in tags) t.id: t.name};

    return Scaffold(
      appBar: AppBar(title: const Text('HISTORY')),
      body: bills.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load history: $e')),
        data: (all) {
          final visible = <_Entry>[
            for (final bill in all)
              if (!outings.containsKey(bill.outingId) && _matches(bill))
                (
                  date: bill.createdAt!,
                  tile: BillTile(bill: bill, tagNames: tagNames),
                ),
            for (final outing in outings.values)
              if (_matchesOuting(outing))
                (
                  date:
                      outing.bills.lastOrNull?.createdAt ??
                      outing.outing.createdAt,
                  tile: OutingTile(summary: outing),
                ),
          ]..sort((a, b) => b.date.compareTo(a.date));
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.s),
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    decoration: const InputDecoration(
                      labelText: 'Search',
                      prefixIcon: Icon(Icons.search),
                    ),
                  ),
                ),
              ),
              if (tags.isNotEmpty)
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 48,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: Gap.l),
                      children: [
                        for (final tag in tags)
                          Padding(
                            padding: const EdgeInsets.only(right: Gap.s),
                            child: FilterChip(
                              label: Text(tag.name),
                              selected: _selectedTags.contains(tag.id),
                              onSelected: (on) => setState(
                                () => on
                                    ? _selectedTags.add(tag.id)
                                    : _selectedTags.remove(tag.id),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              if (visible.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _EmptyHistory(
                    filtered: all.isNotEmpty || outings.isNotEmpty,
                  ),
                )
              else
                ..._monthSections(visible),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _monthSections(List<_Entry> entries) {
    final monthFormat = DateFormat('MMMM yyyy', 'en_US');
    final sections = <Widget>[];
    String? currentMonth;
    for (final entry in entries) {
      final month = monthFormat.format(entry.date);
      if (month != currentMonth) {
        currentMonth = month;
        sections.add(
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, Gap.l, Gap.l, Gap.s),
              child: SectionLabel(month),
            ),
          ),
        );
      }
      sections.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.s),
            child: entry.tile,
          ),
        ),
      );
    }
    sections.add(const SliverToBoxAdapter(child: SizedBox(height: Gap.xl)));
    return sections;
  }
}

/// A bill or an outing, placed by its date.
typedef _Entry = ({DateTime date, Widget tile});

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory({required this.filtered});

  final bool filtered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Gap.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.history, size: 48, color: theme.colorScheme.primary),
            const SizedBox(height: Gap.m),
            Text(
              filtered
                  ? 'No bills match.'
                  : 'Bills you split are saved here automatically.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }
}
