import 'package:fixer/core/clock.dart';
import 'package:fixer/core/money/currency.dart';
import 'package:fixer/core/theme/app_accent.dart';
import 'package:fixer/features/backup/domain/backup.dart';
import 'package:fixer/features/bill/domain/bill.dart';
import 'package:fixer/features/bill/domain/tax.dart';
import 'package:fixer/features/settings/application/settings_providers.dart';
import 'package:fixer/features/settings/application/settings_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reads and writes every database row for a backup.
abstract interface class BackupStore {
  int get schemaVersion;

  /// Table name → rows, deleted rows included.
  Future<Map<String, Object?>> dump();

  /// Loads [data] (from [dump], maybe on another phone) in one transaction:
  /// nothing changes when it fails. Throws [BackupFormatException] for rows
  /// that cannot be read.
  Future<ImportResult> restore(Map<String, Object?> data, ImportMode mode);
}

final backupStoreProvider = Provider<BackupStore>(
  (ref) => throw UnimplementedError('backupStoreProvider not set'),
);

final backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(
    ref.watch(backupStoreProvider),
    ref.watch(settingsRepositoryProvider),
    ref.watch(clockProvider),
  ),
);

/// Goes up after each import, so screens showing settings in text fields
/// can rebuild them with the imported values.
final importCountProvider = NotifierProvider<ImportCount, int>(ImportCount.new);

class ImportCount extends Notifier<int> {
  @override
  int build() => 0;

  void increment() => state++;
}

class BackupService {
  BackupService(this._store, this._settings, this._clock);

  final BackupStore _store;
  final SettingsRepository _settings;
  final DateTime Function() _clock;

  Future<Backup> create() async => Backup(
    exportedAt: _clock(),
    schema: _store.schemaVersion,
    settings: settingsToJson(_settings),
    data: await _store.dump(),
  );

  /// Settings are only taken from the backup when replacing.
  Future<ImportResult> import(Backup backup, ImportMode mode) async {
    if (backup.schema > _store.schemaVersion) {
      throw const BackupFormatException(
        'This backup is from a newer version of Fixer. Update the app first.',
      );
    }
    final result = await _store.restore(backup.data, mode);
    if (mode == ImportMode.replace) {
      await applySettings(_settings, backup.settings);
    }
    return result;
  }
}

Map<String, Object?> settingsToJson(SettingsRepository s) => {
  'accent': s.accent.name,
  'yourName': s.yourName,
  'defaultCurrency': s.defaultCurrency.code,
  'countryCode': s.countryCode,
  'taxRate': s.taxRate,
  'defaultTaxMode': s.defaultTaxMode.name,
};

/// Applies the values in [json] that are valid; others are left as they are.
Future<void> applySettings(
  SettingsRepository s,
  Map<String, Object?> json,
) async {
  if (json['accent'] case final String name) {
    await s.setAccent(AppAccent.fromName(name));
  }
  if (json.containsKey('yourName')) {
    final name = json['yourName'];
    await s.setYourName(name is String && name.isNotEmpty ? name : null);
  }
  if (json['defaultCurrency'] case final String code) {
    final currency = Currency.byCode(code);
    if (currency != null) await s.setDefaultCurrency(currency);
  }
  if (json['countryCode'] case final String code
      when RegExp(r'^[1-9]\d{0,3}$').hasMatch(code)) {
    await s.setCountryCode(code);
  }
  if (json['taxRate'] case final int rate
      when rate >= 0 && rate <= maxTaxRate) {
    await s.setTaxRate(rate);
  }
  if (json['defaultTaxMode'] case final String name) {
    for (final mode in TaxMode.values) {
      if (mode.name == name) await s.setDefaultTaxMode(mode);
    }
  }
}
