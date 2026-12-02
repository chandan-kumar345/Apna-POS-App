import 'package:flutter/material.dart';
import '../../storefront/models/storefront_model.dart';

class BannerTemplatePreset {
  final String id;
  final String title;
  final String defaultTag;
  final String defaultDiscountText;
  final String defaultSubtitle;
  final String defaultCtaText;
  final String category; // 'offer' | 'new_menu' | 'event' | 'festive'
  final String categoryLabel;
  final String assetPath;
  final int gradientStartHex;
  final int gradientEndHex;
  final int accentColorHex;
  final int pillBgHex;
  final int pillTextHex;

  const BannerTemplatePreset({
    required this.id,
    required this.title,
    required this.defaultTag,
    required this.defaultDiscountText,
    required this.defaultSubtitle,
    required this.defaultCtaText,
    required this.category,
    required this.categoryLabel,
    required this.assetPath,
    required this.gradientStartHex,
    required this.gradientEndHex,
    required this.accentColorHex,
    required this.pillBgHex,
    required this.pillTextHex,
  });

  Color get gradientStart => Color(gradientStartHex);
  Color get gradientEnd => Color(gradientEndHex);
  Color get accentColor => Color(accentColorHex);
  Color get pillBg => Color(pillBgHex);
  Color get pillText => Color(pillTextHex);

  StorefrontBanner toInitialBanner({String? id}) {
    final now = DateTime.now();
    return StorefrontBanner(
      id: id ?? 'banner_${now.millisecondsSinceEpoch}',
      tag: defaultTag,
      headline: title,
      subtitle: defaultSubtitle,
      ctaText: defaultCtaText,
      imageUrl: assetPath,
      accentColorHex: accentColorHex,
      gradientStartHex: gradientStartHex,
      gradientEndHex: gradientEndHex,
      templateId: this.id,
      category: category,
      redirectType: 'online_order',
      discountText: defaultDiscountText,
      isActive: true,
      startDate: DateTime(now.year, now.month, now.day),
      endDate: DateTime(now.year, now.month, now.day).add(const Duration(days: 30)),
      createdAt: now,
    );
  }
}

class BannerTemplateCatalog {
  const BannerTemplateCatalog._();

  static const String heroSales3dAsset = 'assets/images/coupon_hero_sales_3d.png';
  static const String giftGold3dAsset = 'assets/images/coupon_gift_gold_3d.png';
  static const String storefront3dAsset = 'assets/images/coupon_storefront_3d.png';
  static const String percent3dAsset = 'assets/images/coupon_type_percent_3d.png';
  static const String flat3dAsset = 'assets/images/coupon_type_flat_3d.png';
  static const String gift3dAsset = 'assets/images/coupon_type_gift_3d.png';
  static const String bogo3dAsset = 'assets/images/coupon_type_bogo_3d.png';
  static const String promo3dAsset = 'assets/images/coupon_type_promo_3d.png';
  static const String custom3dAsset = 'assets/images/coupon_type_custom_3d.png';

  static const String pizzaCutoutAsset = 'assets/images/banner_food_pizza_cutout.png';
  static const String burgerCutoutAsset = 'assets/images/banner_food_burger_cutout.png';
  static const String bowlCutoutAsset = 'assets/images/banner_food_bowl_cutout.png';
  static const String drinkCutoutAsset = 'assets/images/banner_food_drink_cutout.png';

  static const List<BannerTemplatePreset> presets = [
    BannerTemplatePreset(
      id: 'weekend_offer',
      title: 'Weekend Offer',
      defaultTag: 'WEEKEND DEAL',
      defaultDiscountText: 'Flat 20% OFF',
      defaultSubtitle: 'On Online Orders',
      defaultCtaText: 'ORDER NOW ->',
      category: 'offer',
      categoryLabel: 'Offer',
      assetPath: pizzaCutoutAsset,
      gradientStartHex: 0xFFB91C1C,
      gradientEndHex: 0xFFDC2626,
      accentColorHex: 0xFFDC2626,
      pillBgHex: 0xFFFACC15,
      pillTextHex: 0xFF1E1B4B,
    ),
    BannerTemplatePreset(
      id: 'special_offer',
      title: 'Special Offer',
      defaultTag: 'CHEF SPECIAL',
      defaultDiscountText: '',
      defaultSubtitle: 'Freshly prepared gourmet combos',
      defaultCtaText: 'TRY NOW ->',
      category: 'offer',
      categoryLabel: 'Offer',
      assetPath: burgerCutoutAsset,
      gradientStartHex: 0xFFEA580C,
      gradientEndHex: 0xFFF59E0B,
      accentColorHex: 0xFFEA580C,
      pillBgHex: 0xFFFACC15,
      pillTextHex: 0xFF7C2D12,
    ),
    BannerTemplatePreset(
      id: 'new_menu',
      title: 'New Menu Now Available',
      defaultTag: 'NEW LAUNCH',
      defaultDiscountText: 'Try Now',
      defaultSubtitle: 'Explore our latest kitchen specials',
      defaultCtaText: 'EXPLORE ->',
      category: 'new_menu',
      categoryLabel: 'New Menu',
      assetPath: bowlCutoutAsset,
      gradientStartHex: 0xFF065F46,
      gradientEndHex: 0xFF16A34A,
      accentColorHex: 0xFF16A34A,
      pillBgHex: 0xFFFACC15,
      pillTextHex: 0xFF064E3B,
    ),
    BannerTemplatePreset(
      id: 'happy_hours',
      title: 'Happy Hours',
      defaultTag: 'LIMITED TIME',
      defaultDiscountText: 'Up to 15% OFF',
      defaultSubtitle: 'Chill drinks & snacks all evening',
      defaultCtaText: 'GRAB DEAL ->',
      category: 'event',
      categoryLabel: 'Event',
      assetPath: drinkCutoutAsset,
      gradientStartHex: 0xFF4C1D95,
      gradientEndHex: 0xFF7C3AED,
      accentColorHex: 0xFF7C3AED,
      pillBgHex: 0xFFFACC15,
      pillTextHex: 0xFF3B0764,
    ),
    BannerTemplatePreset(
      id: 'festive_offer',
      title: 'Festive Offer',
      defaultTag: 'FESTIVE DEAL',
      defaultDiscountText: '',
      defaultSubtitle: 'Special treats for family & friends',
      defaultCtaText: 'CLAIM OFFER ->',
      category: 'festive',
      categoryLabel: 'Festive',
      assetPath: gift3dAsset,
      gradientStartHex: 0xFFEC2F89,
      gradientEndHex: 0xFFF97316,
      accentColorHex: 0xFFEC4899,
      pillBgHex: 0xFFFACC15,
      pillTextHex: 0xFF831843,
    ),
  ];

  static BannerTemplatePreset byId(String? templateId) {
    return presets.firstWhere(
      (t) => t.id == templateId,
      orElse: () => presets.first,
    );
  }

  static String graphicForOfferType(String offerType) {
    switch (offerType.trim().toLowerCase()) {
      case 'flat':
        return flat3dAsset;
      case 'free_gift':
        return gift3dAsset;
      case 'bogo':
        return bogo3dAsset;
      case 'promotional':
        return promo3dAsset;
      case 'custom':
        return custom3dAsset;
      case 'percentage':
      case 'percent':
      case 'cashback':
      default:
        return percent3dAsset;
    }
  }

  static const List<Map<String, String>> redirectOptions = [
    {'id': 'online_order', 'label': 'Online Order'},
    {'id': 'table_qr', 'label': 'Table QR Menu'},
    {'id': 'coupon', 'label': 'Apply Linked Coupon'},
    {'id': 'category', 'label': 'Menu Category'},
    {'id': 'none', 'label': 'Display Only (No Redirect)'},
  ];
}
