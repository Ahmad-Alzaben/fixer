import 'dart:convert';

/// How an imported backup meets the data already on the phone.
enum ImportMode {
  /// Bills missing here are added; a bill on both sides keeps the copy
  /// changed last. Settings on this phone stay.
  merge,

  /// Everything here is deleted and the backup is loaded, settings included.
  replace,
}

/// The file is not a Fixer backup, or one this version cannot read.
class BackupFormatException implements Exception {
  const BackupFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// What an import changed, counting bills that are not deleted.
class ImportResult {
  const ImportResult({this.added = 0, this.updated = 0, this.removed = 0});

  final int added;
  final int updated;

  /// Bills deleted on the other phone after they were changed here.
  final int removed;
}

/// A whole-app backup: every database row (deleted ones too, so a merge
/// carries deletions) and the settings, as one JSON file.
class Backup {
  const Backup({
    required this.exportedAt,
    required this.schema,
    required this.settings,
    required this.data,
  });

  /// Version of this file layout.
  static const format = 1;
  static const _app = 'fixer';

  final DateTime exportedAt;

  /// The database schema version the rows were written with.
  final int schema;
  final Map<String, Object?> settings;

  /// Table name → list of rows.
  final Map<String, Object?> data;

  /// Bills in the backup that are not deleted.
  int get billCount => switch (data['bills']) {
    final List<Object?> rows =>
      rows.where((r) => r is Map && r['deletedAt'] == null).length,
    _ => 0,
  };

  String encode() => jsonEncode({
    'app': _app,
    'format': format,
    'schema': schema,
    'exportedAt': exportedAt.toUtc().toIso8601String(),
    'settings': settings,
    'data': data,
  });

  static Backup decode(String text) {
    const notBackup = BackupFormatException('This file is not a Fixer backup.');
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw notBackup;
    }
    if (json is! Map<String, Object?> || json['app'] != _app) throw notBackup;
    final fileFormat = json['format'];
    final schema = json['schema'];
    final exportedAt = DateTime.tryParse('${json['exportedAt']}');
    final settings = json['settings'];
    final data = json['data'];
    if (fileFormat is! int ||
        schema is! int ||
        exportedAt == null ||
        settings is! Map<String, Object?> ||
        data is! Map<String, Object?>) {
      throw notBackup;
    }
    if (fileFormat > format) {
      throw const BackupFormatException(
        'This backup is from a newer version of Fixer. Update the app first.',
      );
    }
    return Backup(
      exportedAt: exportedAt.toLocal(),
      schema: schema,
      settings: settings,
      data: data,
    );
  }
}

/// `fixer-backup-2026-12-02.json`
String backupFileName(DateTime at) {
  String two(int n) => '$n'.padLeft(2, '0');
  return 'fixer-backup-${at.year}-${two(at.month)}-${two(at.day)}.json';
}
