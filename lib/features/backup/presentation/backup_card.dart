import 'package:fixer/core/theme/app_theme.dart';
import 'package:fixer/features/backup/application/backup_service.dart';
import 'package:fixer/features/backup/backup_files.dart';
import 'package:fixer/features/backup/domain/backup.dart';
import 'package:fixer/features/settings/application/settings_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// Export all data to a file, or import one (merge or replace).
class BackupCard extends ConsumerWidget {
  const BackupCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.upload_file_outlined),
            title: const Text('Export data'),
            subtitle: const Text('Save or send a backup of all bills'),
            onTap: () => _export(context, ref),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Text('Import data'),
            subtitle: const Text('Load a backup: merge or replace'),
            onTap: () => _import(context, ref),
          ),
        ],
      ),
    );
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    try {
      final backup = await ref.read(backupServiceProvider).create();
      await ref
          .read(backupFilesProvider)
          .share(
            backupFileName(backup.exportedAt),
            backup.encode(),
            origin: origin,
          );
    } on Exception {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not export the data')),
      );
    }
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));

    final Backup backup;
    try {
      final text = await ref.read(backupFilesProvider).pick();
      if (text == null) return;
      backup = Backup.decode(text);
    } on BackupFormatException catch (e) {
      say(e.message);
      return;
    } on Exception {
      say('This file is not a Fixer backup.');
      return;
    }
    if (!context.mounted) return;

    final mode = await showDialog<ImportMode>(
      context: context,
      builder: (_) => _ImportDialog(backup: backup),
    );
    if (mode == null || !context.mounted) return;
    if (mode == ImportMode.replace) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Replace all data?'),
          content: const Text(
            'Bills, tags, templates and settings on this phone are deleted '
            'and the backup is loaded instead. This cannot be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (sure != true) return;
    }

    try {
      final result = await ref.read(backupServiceProvider).import(backup, mode);
      ref
        ..invalidate(preferencesProvider)
        ..invalidate(accentProvider);
      ref.read(importCountProvider.notifier).increment();
      say(switch (mode) {
        ImportMode.replace => 'Data replaced: ${_bills(result.added)} loaded',
        ImportMode.merge => _mergeSummary(result),
      });
    } on BackupFormatException catch (e) {
      say(e.message);
    } on Exception {
      say('Could not import the data. Nothing was changed.');
    }
  }
}

String _bills(int n) => n == 1 ? '1 bill' : '$n bills';

String _mergeSummary(ImportResult r) {
  final parts = [
    if (r.added > 0) '${r.added} added',
    if (r.updated > 0) '${r.updated} updated',
    if (r.removed > 0) '${r.removed} removed',
  ];
  return parts.isEmpty
      ? 'Merged: nothing new in the backup'
      : 'Merged: ${parts.join(', ')}';
}

class _ImportDialog extends StatelessWidget {
  const _ImportDialog({required this.backup});

  final Backup backup;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final when = DateFormat('d MMM y, HH:mm').format(backup.exportedAt);
    Widget option(ImportMode mode, IconData icon, String title, String text) =>
        ListTile(
          key: ValueKey('import-${mode.name}'),
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(text),
          onTap: () => Navigator.pop(context, mode),
        );
    return AlertDialog(
      title: const Text('Import backup'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'From $when · ${_bills(backup.billCount)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: Gap.s),
            option(
              ImportMode.merge,
              Icons.merge_type,
              'Merge',
              'Adds bills you don\'t have. A bill on both keeps the copy '
                  'changed last. Your settings stay.',
            ),
            option(
              ImportMode.replace,
              Icons.restore_page_outlined,
              'Replace',
              'Deletes everything on this phone and loads the backup, '
                  'settings included.',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
