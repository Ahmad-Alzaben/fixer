import 'package:fixer/core/clock.dart';
import 'package:fixer/core/ids.dart';
import 'package:fixer/core/theme/app_theme.dart';
import 'package:fixer/core/widgets/section_label.dart';
import 'package:fixer/features/bill/application/bill_editor.dart';
import 'package:fixer/features/bill/application/providers.dart';
import 'package:fixer/features/outing/application/outing_providers.dart';
import 'package:fixer/features/outing/domain/outing.dart';
import 'package:fixer/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

/// On the Split screen: "Add to outing", or the bill's outing and who paid.
class OutingCard extends ConsumerWidget {
  const OutingCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bill = ref.watch(billEditorProvider);
    final outings = ref.watch(outingsProvider).value ?? const <Outing>[];
    final outing = outings.where((o) => o.id == bill.outingId).firstOrNull;
    final editor = ref.read(billEditorProvider.notifier);

    // A removed outing leaves its id on the bills; they are ordinary bills.
    if (outing == null) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: ActionChip(
          avatar: const Icon(Icons.groups_outlined, size: 18),
          label: const Text('Add to outing'),
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            builder: (_) => const _OutingSheet(),
          ),
        ),
      );
    }

    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.m, Gap.xs, Gap.xs, Gap.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.groups_outlined,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: Gap.s),
                Expanded(
                  child: Text(
                    outing.title,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Take bill out of ${outing.title}',
                  icon: const Icon(Icons.close),
                  onPressed: () => editor.setOuting(null),
                ),
              ],
            ),
            const SectionLabel('Paid by'),
            const SizedBox(height: Gap.xs),
            if (bill.people.isEmpty)
              Text(
                'Add the people first, then choose who paid.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            else
              Wrap(
                spacing: Gap.s,
                runSpacing: Gap.xs,
                children: [
                  for (final person in bill.people)
                    ChoiceChip(
                      label: Text(person.name),
                      selected: person.id == bill.paidBy,
                      onSelected: (_) => editor.togglePaidBy(person.id),
                    ),
                ],
              ),
            const SizedBox(height: Gap.s),
            OutlinedButton(
              onPressed: () async {
                await _saveCurrentBill(ref);
                if (context.mounted) context.go(Routes.outing(outing.id));
              },
              child: const Text('Open outing'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Saves the bill being edited now instead of after the auto-save delay, so
/// the outing shows it as it is.
Future<void> _saveCurrentBill(WidgetRef ref) async {
  final bill = ref.read(billEditorProvider);
  if (bill.hasItems) await ref.read(billRepositoryProvider).save(bill);
}

/// Pick a recent outing or name a new one.
class _OutingSheet extends ConsumerStatefulWidget {
  const _OutingSheet();

  @override
  ConsumerState<_OutingSheet> createState() => _OutingSheetState();
}

class _OutingSheetState extends ConsumerState<_OutingSheet> {
  /// Older outings are reached from History.
  static const _shown = 5;

  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _date(DateTime d) => DateFormat('d MMM', 'en_US').format(d);

  Future<void> _create() async {
    final now = ref.read(clockProvider)();
    final typed = _controller.text.trim();
    final outing = Outing(
      id: ref.read(idGeneratorProvider)(),
      title: typed.isEmpty ? 'Outing ${_date(now)}' : typed,
      createdAt: now,
    );
    await ref.read(outingRepositoryProvider).save(outing);
    _choose(outing.id);
  }

  void _choose(String outingId) {
    if (!mounted) return;
    ref.read(billEditorProvider.notifier).setOuting(outingId);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final outings = ref.watch(outingsProvider).value ?? const <Outing>[];
    // Watching the summaries also loads the bills, which `setOuting` needs
    // to recognise the friends already in the outing.
    final summaries = ref.watch(outingSummariesProvider);
    final today = _date(ref.read(clockProvider)());
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          Gap.l,
          0,
          Gap.l,
          Gap.l + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Add to outing',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: Gap.xs),
            const Text(
              'Put the bills of one outing together and settle them in one go.',
            ),
            const SizedBox(height: Gap.m),
            TextField(
              controller: _controller,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _create(),
              decoration: InputDecoration(
                labelText: 'New outing',
                hintText: 'Outing $today',
              ),
            ),
            const SizedBox(height: Gap.m),
            FilledButton(
              onPressed: _create,
              child: const Text('Start new outing'),
            ),
            if (outings.isNotEmpty) ...[
              const SizedBox(height: Gap.l),
              const SectionLabel('Recent'),
              for (final o in outings.take(_shown))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.groups_outlined),
                  title: Text(o.title, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    [
                      _date(o.createdAt),
                      ?summaries[o.id]?.members.map((m) => m.name).join(', '),
                    ].where((s) => s.isNotEmpty).join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => _choose(o.id),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
