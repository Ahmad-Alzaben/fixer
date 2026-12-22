import 'dart:ffi';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:fixer/data/db/app_database.dart';
import 'package:sqlite3/open.dart';

var _configured = false;

/// In-memory database for tests. On Windows the host's built-in
/// `winsqlite3.dll` is used, so no extra download is needed.
AppDatabase openTestDatabase() {
  if (!_configured) {
    if (Platform.isWindows) {
      open.overrideFor(
        OperatingSystem.windows,
        () => DynamicLibrary.open('winsqlite3.dll'),
      );
    }
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    _configured = true;
  }
  return AppDatabase(NativeDatabase.memory());
}

/// Takes away what schema 6 added, for tests that turn a current database
/// back into an older one.
Future<void> dropSchema6(AppDatabase db) async {
  await db.customStatement('DROP TABLE outing_payments');
  await db.customStatement('DROP TABLE outings');
  await db.customStatement('ALTER TABLE bills DROP COLUMN outing_id');
  await db.customStatement('ALTER TABLE bills DROP COLUMN paid_by');
  await db.customStatement('ALTER TABLE people DROP COLUMN member_id');
}
