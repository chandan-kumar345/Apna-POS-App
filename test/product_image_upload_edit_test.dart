import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/services/upload_service.dart';
import 'package:apna_pos/core/utils/image_compress_helper.dart';
import 'package:apna_pos/features/menu/add_product_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final db = DatabaseService();
    db.menuItems.clear();
    db.categories.clear();
  });

  test('UploadService.resolveImageFormat assigns explicit image/* MIME types across formats', () {
    final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    final jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
    final webpBytes = Uint8List.fromList([
      0x52, 0x49, 0x46, 0x46, 0x00, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50,
    ]);

    final pngResolved = UploadService.resolveImageFormat(pngBytes, '10001234', folder: 'products');
    expect(pngResolved.fileName, '10001234.png');
    expect(pngResolved.contentType.mimeType, 'image/png');

    final jpegResolved = UploadService.resolveImageFormat(jpegBytes, 'IMG_01.HEIC', folder: 'products');
    expect(jpegResolved.fileName, 'IMG_01.jpg');
    expect(jpegResolved.contentType.mimeType, 'image/jpeg');

    final webpResolved = UploadService.resolveImageFormat(webpBytes, 'photo', folder: 'categories');
    expect(webpResolved.fileName, 'photo.webp');
    expect(webpResolved.contentType.mimeType, 'image/webp');
  });

  test('FormData.clone allows safe multipart retry after finalization', () async {
    final formData = FormData.fromMap({
      'image': MultipartFile.fromBytes(
        [0xFF, 0xD8, 0xFF, 0xE0],
        filename: 'dish.jpg',
        contentType: DioMediaType('image', 'jpeg'),
      ),
    });

    await formData.readAsBytes();
    expect(formData.isFinalized, isTrue);

    final cloned = formData.clone();
    expect(cloned.isFinalized, isFalse);
    final bytes = await cloned.readAsBytes();
    expect(bytes, isNotEmpty);
  });

  test('ImageCompressHelper.compressImageFile shrinks large image in isolate', () async {
    final tempDir = await Directory.systemTemp.createTemp('apna_pos_img_test_');
    try {
      final large = img.Image(width: 1800, height: 1400);
      for (int y = 0; y < 1400; y += 7) {
        for (int x = 0; x < 1800; x += 7) {
          large.setPixelRgb(x, y, (x * 13) % 255, (y * 17) % 255, ((x + y) * 7) % 255);
        }
      }
      final rawPng = Uint8List.fromList(img.encodePng(large));
      final inputFile = File('${tempDir.path}${Platform.pathSeparator}raw_large.png');
      await inputFile.writeAsBytes(rawPng);

      final compressed = await ImageCompressHelper.compressImageFile(inputFile);
      final decoded = img.decodeImage(compressed);
      expect(decoded, isNotNull);
      expect(decoded!.width, lessThanOrEqualTo(960));
      expect(decoded.height, lessThanOrEqualTo(960));
      expect(compressed.lengthInBytes, lessThan(rawPng.lengthInBytes));
    } finally {
      await tempDir.delete(recursive: true);
    }
  });

  test('ProductImageItem.isServerOrAssetMediaUrl distinguishes cloud URLs from local/base64 strings', () {
    expect(ProductImageItem.isServerOrAssetMediaUrl('https://cdn.example.com/a.jpg'), isTrue);
    expect(ProductImageItem.isServerOrAssetMediaUrl('/uploads/products/a.jpg'), isTrue);
    expect(ProductImageItem.isServerOrAssetMediaUrl('assets/images/food.png'), isTrue);
    expect(ProductImageItem.isServerOrAssetMediaUrl('data:image/jpeg;base64,/9j/4AAQ'), isFalse);
    expect(ProductImageItem.isServerOrAssetMediaUrl('/storage/emulated/0/DCIM/a.jpg'), isFalse);
  });

  test('DatabaseService.saveMenuItem with isEdit updates PRD- items cleanly in place', () async {
    final db = DatabaseService();
    await db.init();

    final initial = MenuItemModel(
      id: 'PRD-12345-1',
      productId: 'PRD-12345-1',
      name: 'Paneer Tikka',
      category: 'Starters',
      price: 260,
      description: 'Smoky tandoor paneer',
    );
    await db.saveMenuItem(initial);

    final updated = initial.copyWith(
      imageUrl: 'https://cdn.example.com/products/paneer.jpg',
      images: ['https://cdn.example.com/products/paneer.jpg', 'https://cdn.example.com/products/paneer-2.jpg'],
    );
    await db.saveMenuItem(updated, isEdit: true);

    expect(db.menuItems.where((m) => m.name == 'Paneer Tikka').length, 1);
    final saved = db.menuItems.firstWhere((m) => m.name == 'Paneer Tikka');
    expect(saved.imageUrl, 'https://cdn.example.com/products/paneer.jpg');
    expect(saved.images, [
      'https://cdn.example.com/products/paneer.jpg',
      'https://cdn.example.com/products/paneer-2.jpg',
    ]);
  });

  testWidgets('AddProductScreen renders existing remote images cleanly in Edit mode', (tester) async {
    final editItem = MenuItemModel(
      id: '679abc000000000000000001',
      productId: 'PRD-555',
      name: 'Butter Chicken',
      category: 'Main Course',
      price: 340,
      description: 'Creamy curry',
      imageUrl: 'https://cdn.example.com/products/bc-1.jpg',
      images: [
        'https://cdn.example.com/products/bc-1.jpg',
        'https://cdn.example.com/products/bc-2.jpg',
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: AddProductScreen(editItem: editItem),
      ),
    );
    await tester.pump();

    expect(find.text('Edit Product'), findsOneWidget);
    expect(find.text('Images (2)'), findsOneWidget);
    expect(find.text('Update Product'), findsOneWidget);
    expect(find.text('• Ready'), findsOneWidget);
  });
}
