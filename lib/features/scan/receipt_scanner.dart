import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:fixer/features/scan/domain/receipt_parser.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

enum ScanSource { camera, gallery }

/// A receipt photo (encoded image bytes) and the text lines found on it.
class ReceiptScan {
  const ReceiptScan({required this.lines, required this.photo});

  final List<OcrLine> lines;
  final Uint8List photo;
}

/// Takes or picks a receipt photo and reads the text lines on it. Null when
/// the user cancels.
abstract interface class ReceiptScanner {
  Future<ReceiptScan?> scan(ScanSource source);
}

/// On-device text recognition (Google ML Kit, Latin script). Nothing leaves
/// the phone; the photo copy is deleted after reading, and the photo is only
/// kept in memory while the receipt is reviewed.
class MlKitReceiptScanner implements ReceiptScanner {
  @override
  Future<ReceiptScan?> scan(ScanSource source) async {
    final photo = await ImagePicker().pickImage(
      source: source == ScanSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      // Plenty for receipt text, and keeps recognition fast.
      maxWidth: 2400,
      maxHeight: 2400,
    );
    if (photo == null) return null;
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final text = await recognizer.processImage(
        InputImage.fromFilePath(photo.path),
      );
      return ReceiptScan(
        photo: await photo.readAsBytes(),
        lines: [
          for (final block in text.blocks)
            for (final line in block.lines)
              OcrLine(
                text: line.text,
                left: line.boundingBox.left,
                top: line.boundingBox.top,
                right: line.boundingBox.right,
                bottom: line.boundingBox.bottom,
                slope: _slope(line.cornerPoints),
              ),
        ],
      );
    } finally {
      await recognizer.close();
      // image_picker hands back a copy in the app's cache.
      try {
        await File(photo.path).delete();
      } on FileSystemException {
        // Already gone.
      }
    }
  }

  /// Tilt of the line's top edge (corner points start top-left, top-right).
  static double _slope(List<Point<int>> corners) {
    if (corners.length < 2) return 0;
    final dx = corners[1].x - corners[0].x;
    return dx == 0 ? 0 : (corners[1].y - corners[0].y) / dx;
  }
}

final receiptScannerProvider = Provider<ReceiptScanner>(
  (ref) => MlKitReceiptScanner(),
);
