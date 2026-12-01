import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/theme/app_accent.dart';
import 'package:fixer/features/backup/application/backup_service.dart';
import 'package:fixer/features/backup/domain/backup.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/settings/application/settings_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeStore implements BackupStore {
  final restored = <(Map<String, Object?>, ImportMode)>[];

  @override
  int get schemaVersion => 5;

  @override
  Future<Map<String, Object?>> dump() async => {
    'bills': [
      {'id': 'b1', 'deletedAt': null},
      {'id': 'b2', 'deletedAt': 123},
    ],
  };

  @override
  Future<ImportResult> restore(
    Map<String, Object?> data,
    ImportMode mode,
  ) async {
    restored.add((data, mode));
    return const ImportResult(added: 1);
  }
}

void main() {
  final at = DateTime(2026, 12, 2, 14, 5);

  test('a backup survives encode and decode', () async {
    final settings = InMemorySettingsRepository()..yourName = 'Ahmad';
    final backup = await BackupService(
      FakeStore(),
      settings,
      () => at,
    ).create();

    final back = Backup.decode(backup.encode());

    expect(back.exportedAt, at);
    expect(back.schema, 5);
    expect(back.billCount, 1, reason: 'deleted bills are not counted');
    expect(back.settings['yourName'], 'Ahmad');
    expect(backupFileName(at), 'fixer-backup-2026-12-02.json');
  });

  test('files that are not backups are refused with a reason', () {
    for (final text in [
      '',
      'hello',
      '[]',
      '{"app":"other"}',
      '{"app":"fixer"}',
    ]) {
      expect(
        () => Backup.decode(text),
        throwsA(
          isA<BackupFormatException>().having(
            (e) => e.message,
            'message',
            contains('not a Fixer backup'),
          ),
        ),
        reason: text,
      );
    }
    expect(
      () => Backup.decode(
        '{"app":"fixer","format":99,"schema":5,'
        '"exportedAt":"2026-12-02T10:00:00Z","settings":{},"data":{}}',
      ),
      throwsA(isA<BackupFormatException>()),
    );
  });

  test('a backup from a newer database is refused before touching data', () {
    final store = FakeStore();
    final service = BackupService(
      store,
      InMemorySettingsRepository(),
      () => at,
    );
    final newer = Backup(exportedAt: at, schema: 6, settings: {}, data: {});

    expect(
      service.import(newer, ImportMode.merge),
      throwsA(isA<BackupFormatException>()),
    );
    expect(store.restored, isEmpty);
  });

  test(
    'replace takes the settings from the backup, merge keeps them',
    () async {
      final from = InMemorySettingsRepository()
        ..accent = AppAccent.values.last
        ..yourName = 'Ahmad'
        ..defaultCurrency = Currency.supported.last
        ..countryCode = '971'
        ..taxRate = 500
        ..defaultTaxMode = TaxMode.added;
      final backup = await BackupService(FakeStore(), from, () => at).create();

      final merged = InMemorySettingsRepository();
      await BackupService(
        FakeStore(),
        merged,
        () => at,
      ).import(backup, ImportMode.merge);
      expect(merged.yourName, isNull);
      expect(merged.countryCode, defaultCountryCode);

      final replaced = InMemorySettingsRepository();
      final store = FakeStore();
      await BackupService(
        store,
        replaced,
        () => at,
      ).import(backup, ImportMode.replace);
      expect(store.restored.single.$2, ImportMode.replace);
      expect(replaced.accent, AppAccent.values.last);
      expect(replaced.yourName, 'Ahmad');
      expect(replaced.defaultCurrency, Currency.supported.last);
      expect(replaced.countryCode, '971');
      expect(replaced.taxRate, 500);
      expect(replaced.defaultTaxMode, TaxMode.added);
    },
  );
}
