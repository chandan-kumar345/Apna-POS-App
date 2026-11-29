import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Result of attempting to save or export a CSV file across platforms.
class CsvSaveResult {
  final bool saved;
  final bool cancelled;
  final bool usedShareFallback;
  final String? savedPath;

  const CsvSaveResult({
    required this.saved,
    this.cancelled = false,
    this.usedShareFallback = false,
    this.savedPath,
  });
}

/// Platform-safe CSV save and share helper compatible with Android Scoped Storage.
class CsvDownloadHelper {
  CsvDownloadHelper._();

  /// Override in widget/unit tests to intercept the full save flow.
  @visibleForTesting
  static Future<CsvSaveResult> Function({
    required String fileName,
    required String content,
    String dialogTitle,
    String? shareText,
  })? testSaveOverride;

  /// Override the underlying FilePicker.saveFile call in tests without native platform channels.
  @visibleForTesting
  static Future<String?> Function({
    String? dialogTitle,
    String? fileName,
    FileType type,
    List<String>? allowedExtensions,
    Uint8List? bytes,
  })? testFilePickerSave;

  /// Saves [content] as a UTF-8 CSV file using the system Save dialog on Android/iOS/Desktop/Web.
  /// Never writes directly to `/storage/emulated/0/Download`, avoiding Scoped Storage EACCES (errno 13).
  static Future<CsvSaveResult> saveCsvFile({
    required String fileName,
    required String content,
    String dialogTitle = 'Save CSV File',
    String? shareText,
  }) async {
    if (testSaveOverride != null) {
      return testSaveOverride!(
        fileName: fileName,
        content: content,
        dialogTitle: dialogTitle,
        shareText: shareText,
      );
    }

    final bytes = Uint8List.fromList(utf8.encode(content));
    final isMobile = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final isDesktop = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.linux);

    try {
      final pickerSave = testFilePickerSave ??
          ({
            String? dialogTitle,
            String? fileName,
            FileType type = FileType.any,
            List<String>? allowedExtensions,
            Uint8List? bytes,
          }) =>
              FilePicker.platform.saveFile(
                dialogTitle: dialogTitle,
                fileName: fileName,
                type: type,
                allowedExtensions: allowedExtensions,
                bytes: bytes,
              );
      final String? pickedPath = await pickerSave(
        dialogTitle: dialogTitle,
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: const ['csv'],
        // macOS throws UnsupportedError when bytes are supplied; desktop writes the file after picking a path.
        bytes: (kIsWeb || isMobile) ? bytes : null,
      );

      if (pickedPath == null) {
        return const CsvSaveResult(saved: false, cancelled: true);
      }

      if (isDesktop) {
        await File(pickedPath).writeAsBytes(bytes, flush: true);
      }

      return CsvSaveResult(saved: true, savedPath: pickedPath);
    } catch (_) {
      if (kIsWeb) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile.fromData(bytes, mimeType: 'text/csv', name: fileName)],
            text: shareText ?? fileName,
          ),
        );
        return const CsvSaveResult(saved: true, usedShareFallback: true);
      }

      // If the device has no native document provider (e.g. stripped Android ROM),
      // write into the app-private sandbox directory and open the share sheet.
      try {
        final Directory sandboxDir = await _resolveAppPrivateDir();
        final file = File('${sandboxDir.path}/$fileName');
        await file.writeAsBytes(bytes, flush: true);
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: 'text/csv', name: fileName)],
            text: shareText ?? fileName,
          ),
        );
        return CsvSaveResult(
          saved: true,
          usedShareFallback: true,
          savedPath: file.path,
        );
      } catch (_) {
        rethrow;
      }
    }
  }

  /// Shares [content] cleanly via an app-private cache file without requiring public storage permissions.
  static Future<void> shareCsvContent({
    required String fileName,
    required String content,
    String? shareText,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(content));
    if (kIsWeb) {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'text/csv', name: fileName)],
          text: shareText ?? fileName,
        ),
      );
      return;
    }

    final Directory cacheDir = await _resolveAppPrivateDir(preferTemp: true);
    final file = File('${cacheDir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/csv', name: fileName)],
        text: shareText ?? fileName,
      ),
    );
  }

  static Future<Directory> _resolveAppPrivateDir({bool preferTemp = false}) async {
    if (preferTemp) {
      try {
        return await getTemporaryDirectory();
      } catch (_) {}
    }
    try {
      return await getApplicationDocumentsDirectory();
    } catch (_) {}
    try {
      return await getTemporaryDirectory();
    } catch (_) {}
    return Directory.systemTemp;
  }
}
