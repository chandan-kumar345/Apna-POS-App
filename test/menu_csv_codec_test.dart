import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/utils/menu_csv_codec.dart';
import 'package:apna_pos/features/storefront/widgets/item_customization_sheet.dart';

void main() {
  test('sample template parses images, videos, item addons, and variant-wise addons cleanly', () {
    final result = MenuCsvCodec.parseMenuCsv(MenuCsvCodec.sampleTemplateCsv);
    expect(result.items, hasLength(6));
    expect(result.imageItemCount, 6);
    expect(result.videoItemCount, 3);
    expect(result.addonItemCount, 6);
    expect(result.variantAddonItemCount, 5);

    final pizza = result.items.last;
    expect(pizza.name, 'Margherita Pizza');
    expect(pizza.images, hasLength(2));
    expect(pizza.imageUrl, pizza.images.first);
    expect(pizza.videoUrl, contains('ForBiggerJoy.mp4'));
    expect(pizza.addons.map((a) => '${a.name}:${a.price.toInt()}').toList(), [
      'Oregano Dip:20',
      'Chilli Flakes Dip:15',
    ]);

    expect(pizza.variants, hasLength(3));
    expect(pizza.variants[0].name, 'Regular');
    expect(pizza.variants[0].addons.map((a) => '${a.name}:${a.price.toInt()}').toList(), [
      'Extra Cheese:40',
      'Olives:30',
    ]);
    expect(pizza.variants[1].addons.map((a) => '${a.name}:${a.price.toInt()}').toList(), [
      'Extra Cheese:60',
      'Olives:45',
    ]);
    expect(pizza.variants[2].addons.map((a) => '${a.name}:${a.price.toInt()}').toList(), [
      'Extra Cheese:80',
      'Truffle Oil:90',
    ]);

    expect(pizza.addonsForVariant('Medium').map((a) => a.name), ['Extra Cheese', 'Olives']);
    expect(pizza.addonsForVariant('UnknownVariant').map((a) => a.name), ['Oregano Dip', 'Chilli Flakes Dip']);
  });

  test('preserves commas in Cloudinary/CDN URLs, parses addon images, and round-trips export -> import', () {
    const csvInput =
        'Product Name,Category,Price,Food Type,Stock,GST (%),Custom Variants,Image URL,Video URL,Addons,Variant Addons,Description,Status\n'
        '"Chef""s Special Pizza",Pizza,349,Veg,15,5,Regular (7"):249 | Large (12"):449,"https://res.cloudinary.com/demo/image/upload/w_500,q_auto/p1.jpg, https://res.cloudinary.com/demo/image/upload/w_500,q_auto/p2.jpg",https://youtu.be/abc123,"Extra Dip:25@https://cdn.example.com/w_100,q_auto/dip.jpg | Garlic Sauce:30","Regular => Extra Cheese:40@https://cdn.example.com/cheese.jpg; Herbs:15 | Large => Extra Cheese:80; Truffle Oil:90 | * => Box Charge:10","Best, crispy & fresh",Active\n';

    final parsed = MenuCsvCodec.parseMenuCsv(csvInput);
    expect(parsed.items, hasLength(1));
    final item = parsed.items.single;

    expect(item.name, 'Chef"s Special Pizza');
    expect(item.description, 'Best, crispy & fresh');
    expect(item.images, [
      'https://res.cloudinary.com/demo/image/upload/w_500,q_auto/p1.jpg',
      'https://res.cloudinary.com/demo/image/upload/w_500,q_auto/p2.jpg',
    ]);
    expect(item.videoUrl, 'https://youtu.be/abc123');
    expect(item.addons.first.name, 'Extra Dip');
    expect(item.addons.first.price, 25);
    expect(item.addons.first.imageUrl, 'https://cdn.example.com/w_100,q_auto/dip.jpg');

    final regular = item.variants.firstWhere((v) => v.name == 'Regular (7")');
    expect(regular.addons.map((a) => a.name), ['Box Charge', 'Extra Cheese', 'Herbs']);
    expect(regular.addons[1].imageUrl, 'https://cdn.example.com/cheese.jpg');

    // JSON round-trip (API & local storage)
    final fromJson = MenuItemModel.fromJson(item.toJson());
    expect(fromJson.images, item.images);
    expect(fromJson.videoUrl, item.videoUrl);
    expect(fromJson.addons.length, item.addons.length);
    expect(fromJson.variants.first.addons.length, regular.addons.length);

    // Export -> Re-import round-trip
    final exportedCsv = MenuCsvCodec.exportMenuToCsv([item]);
    final reparsed = MenuCsvCodec.parseMenuCsv(exportedCsv).items.single;
    expect(reparsed.name, item.name);
    expect(reparsed.images, item.images);
    expect(reparsed.videoUrl, item.videoUrl);
    expect(reparsed.addons.map((a) => a.name), item.addons.map((a) => a.name));
    expect(
      reparsed.variants.last.addons.map((a) => '${a.name}:${a.price.toInt()}'),
      item.variants.last.addons.map((a) => '${a.name}:${a.price.toInt()}'),
    );
  });

  test('remains backwards compatible with legacy 9-column CSV uploads', () {
    const legacyCsv =
        'Product Name,Category,Price,Food Type,Stock,GST (%),Custom Variants,Description,Status\n'
        'Butter Roti,Bread,30,Veg,100,5,,Whole wheat roti,Active\n';

    final parsed = MenuCsvCodec.parseMenuCsv(legacyCsv);
    expect(parsed.items, hasLength(1));
    final item = parsed.items.single;
    expect(item.name, 'Butter Roti');
    expect(item.price, 30);
    expect(item.imageUrl, '');
    expect(item.videoUrl, '');
    expect(item.addons, isEmpty);
  });

  testWidgets('ItemCustomizationSheet displays and switches variant-wise addons dynamically', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final item = MenuItemModel(
      id: 'pizza_adv',
      name: 'Farmhouse Pizza',
      category: 'Pizza',
      price: 199,
      description: 'Loaded veggies',
      variants: const [
        ProductVariant(
          name: 'Regular',
          price: 199,
          addons: [ProductAddon(name: 'Regular Cheese Burst', price: 40)],
        ),
        ProductVariant(
          name: 'Large',
          price: 399,
          addons: [ProductAddon(name: 'Large Truffle Drizzle', price: 95)],
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ItemCustomizationSheet(
            item: item,
            onAddToCart: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Regular Cheese Burst'), findsOneWidget);
    expect(find.text('Large Truffle Drizzle'), findsNothing);

    await tester.tap(find.text('Large'));
    await tester.pumpAndSettle();

    expect(find.text('Large Truffle Drizzle'), findsOneWidget);
    expect(find.text('Regular Cheese Burst'), findsNothing);
  });
}
