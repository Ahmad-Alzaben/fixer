import 'package:fixer/features/backup/domain/backup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/app_harness.dart';

Future<void> openBackup(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Settings'),
    ),
  );
  await tester.pumpAndSettle();
  await scrollTo(tester, find.text('Import data'));
}

/// A backup file with [bills] live bills and the name 'Sara' in settings.
String backupFile({int bills = 2}) => Backup(
  exportedAt: DateTime(2026, 12, 1, 9, 30),
  schema: 5,
  settings: const {'yourName': 'Sara', 'countryCode': '971'},
  data: {
    'bills': [
      for (var i = 0; i < bills; i++) {'id': 'b$i', 'deletedAt': null},
    ],
  },
).encode();

void main() {
  testWidgets('export shares one dated backup file', (tester) async {
    final h = await pumpApp(tester);
    await openBackup(tester);

    await tester.tap(find.text('Export data'));
    await tester.pumpAndSettle();

    final (name, contents) = h.backupFiles.shared.single;
    expect(name, 'fixer-backup-2026-11-27.json');
    final backup = Backup.decode(contents);
    expect(backup.exportedAt, testNow);
    expect(backup.data, h.backupStore.data);
  });

  testWidgets('import offers merge or replace; merge keeps settings', (
    tester,
  ) async {
    final h = Harness()..storedSettings = {'yourName': 'Ahmad'};
    h.backupFiles.next = backupFile();
    h.backupStore.result = const ImportResult(added: 2, updated: 1);
    await pumpApp(tester, harness: h);
    await openBackup(tester);

    await tester.tap(find.text('Import data'));
    await tester.pumpAndSettle();
    expect(find.text('From 1 Dec 2026, 09:30 · 2 bills'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('import-merge')));
    await tester.pumpAndSettle();

    expect(h.backupStore.restored, [ImportMode.merge]);
    expect(find.text('Merged: 2 added, 1 updated'), findsOneWidget);
    await scrollTo(tester, find.widgetWithText(TextField, 'Your name'));
    expect(find.widgetWithText(TextField, 'Ahmad'), findsOneWidget);
  });

  testWidgets('replace asks first, then loads the backup settings too', (
    tester,
  ) async {
    final h = Harness()..storedSettings = {'yourName': 'Ahmad'};
    h.backupFiles.next = backupFile(bills: 1);
    h.backupStore.result = const ImportResult(added: 1);
    await pumpApp(tester, harness: h);
    await openBackup(tester);

    // Cancelling the confirmation changes nothing.
    await tester.tap(find.text('Import data'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('import-replace')));
    await tester.pumpAndSettle();
    expect(find.text('Replace all data?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(h.backupStore.restored, isEmpty);

    await tester.tap(find.text('Import data'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('import-replace')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Replace'));
    await tester.pumpAndSettle();

    expect(h.backupStore.restored, [ImportMode.replace]);
    expect(find.text('Data replaced: 1 bill loaded'), findsOneWidget);
    await scrollTo(tester, find.widgetWithText(TextField, 'Your name'));
    expect(find.widgetWithText(TextField, 'Sara'), findsOneWidget);
    expect(find.widgetWithText(TextField, '971'), findsOneWidget);
  });

  testWidgets('a file that is not a backup is refused', (tester) async {
    final h = Harness();
    h.backupFiles.next = '{"hello": 1}';
    await pumpApp(tester, harness: h);
    await openBackup(tester);

    await tester.tap(find.text('Import data'));
    await tester.pumpAndSettle();

    expect(find.text('This file is not a Fixer backup.'), findsOneWidget);
    expect(find.text('Import backup'), findsNothing);
    expect(h.backupStore.restored, isEmpty);
  });

  testWidgets('cancelling the file picker does nothing', (tester) async {
    final h = await pumpApp(tester);
    await openBackup(tester);

    await tester.tap(find.text('Import data'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(h.backupStore.restored, isEmpty);
  });
}
