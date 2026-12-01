import 'dart:io';
import 'dart:ui';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Hands a backup file to the share sheet and opens one the user picks,
/// behind an interface so widget tests need no platform plugins.
abstract interface class BackupFiles {
  /// [origin] positions the share popover on iPad.
  Future<void> share(String fileName, String contents, {Rect? origin});

  /// The picked file's text, or null when the user cancelled.
  Future<String?> pick();
}

/// Larger than any real backup; anything bigger is not one.
const _maxBytes = 50 * 1024 * 1024;

class PlatformBackupFiles implements BackupFiles {
  const PlatformBackupFiles();

  @override
  Future<void> share(String fileName, String contents, {Rect? origin}) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(contents, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        subject: 'Fixer backup',
        sharePositionOrigin: origin,
      ),
    );
  }

  @override
  Future<String?> pick() async {
    // No type filter: chat apps often save JSON as a generic file.
    final file = await openFile();
    if (file == null) return null;
    if (await file.length() > _maxBytes) {
      throw const FormatException('too large');
    }
    return file.readAsString();
  }
}

final backupFilesProvider = Provider<BackupFiles>(
  (ref) => const PlatformBackupFiles(),
);
