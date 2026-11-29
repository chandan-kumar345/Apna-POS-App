import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:apna_pos/core/utils/csv_download_helper.dart';

void main() {
  tearDown(() {
    CsvDownloadHelper.testFilePickerSave = null;
    CsvDownloadHelper.testSaveOverride = null;
    debugDefaultTargetPlatformOverride = null;
  });

  test('passes bytes directly to FilePicker on Android so scoped storage never throws errno 13', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    Uint8List? seenBytes;
    String? seenFileName;

    CsvDownloadHelper.testFilePickerSave = ({
      String? dialogTitle,
      String? fileName,
      FileType type = FileType.any,
      List<String>? allowedExtensions,
      Uint8List? bytes,
    }) async {
      seenBytes = bytes;
      seenFileName = fileName;
      return '/content/Download/$fileName';
    };

    final result = await CsvDownloadHelper.saveCsvFile(
      fileName: 'Apna_POS_Menu_Template.csv',
      content: 'Product Name,Category,Price\nTea,Beverages,20\n',
    );

    expect(result.saved, isTrue);
    expect(result.cancelled, isFalse);
    expect(seenFileName, 'Apna_POS_Menu_Template.csv');
    expect(utf8.decode(seenBytes!), contains('Product Name,Category,Price'));
  });

  test('returns cancelled when user dismisses system save dialog', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    CsvDownloadHelper.testFilePickerSave = ({
      String? dialogTitle,
      String? fileName,
      FileType type = FileType.any,
      List<String>? allowedExtensions,
      Uint8List? bytes,
    }) async =>
        null;

    final result = await CsvDownloadHelper.saveCsvFile(
      fileName: 'Apna_POS_Menu_Template.csv',
      content: 'a,b\n1,2\n',
    );

    expect(result.saved, isFalse);
    expect(result.cancelled, isTrue);
  });

  test('omits bytes argument on desktop and writes CSV file cleanly to chosen path', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final tempDir = await Directory.systemTemp.createTemp('csv_helper_test_');
    addTearDown(() => tempDir.delete(recursive: true));

    Uint8List? seenBytes;
    CsvDownloadHelper.testFilePickerSave = ({
      String? dialogTitle,
      String? fileName,
      FileType type = FileType.any,
      List<String>? allowedExtensions,
      Uint8List? bytes,
    }) async {
      seenBytes = bytes;
      return '${tempDir.path}/$fileName';
    };

    const csvText = 'Product Name,Price\nCoffee,99\n';
    final result = await CsvDownloadHelper.saveCsvFile(
      fileName: 'export.csv',
      content: csvText,
    );

    expect(seenBytes, isNull);
    expect(result.saved, isTrue);
    expect(await File(result.savedPath!).readAsString(), csvText);
  });
}
