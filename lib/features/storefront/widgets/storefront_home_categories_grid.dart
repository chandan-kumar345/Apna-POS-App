import 'package:flutter/material.dart';
import '../../../core/models/menu_item_model.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/services/youtube_service.dart';
import 'online_order_flow_widgets.dart';

const List<String> _fallbackCutoutAssets = [
  'assets/images/banner_food_pizza_cutout.png',
  'assets/images/banner_food_burger_cutout.png',
  'assets/images/category_food_snacks_cutout.png',
  'assets/images/category_food_pasta_cutout.png',
  'assets/images/banner_food_drink_cutout.png',
  'assets/images/category_food_dessert_cutout.png',
  'assets/images/banner_food_bowl_cutout.png',
];

const List<({List<String> keywords, String asset})> _categoryAssetRules = [
  (
    keywords: ['pizza', 'calzone', 'margherita', 'crust', 'garlic bread'],
    asset: 'assets/images/banner_food_pizza_cutout.png',
  ),
  (
    keywords: ['burger', 'sandwich', 'sub', 'wrap', 'roll', 'slider'],
    asset: 'assets/images/banner_food_burger_cutout.png',
  ),
  (
    keywords: [
      'snack',
      'fries',
      'side',
      'starter',
      'appetizer',
      'chaat',
      'pakora',
      'momos',
      'nugget',
      'wing',
      'tikka',
      'kebab',
    ],
    asset: 'assets/images/category_food_snacks_cutout.png',
  ),
  (
    keywords: [
      'pasta',
      'noodle',
      'maggi',
      'mac',
      'spaghetti',
      'penne',
      'lasagna',
      'chow',
      'ramen',
      'hakka',
    ],
    asset: 'assets/images/category_food_pasta_cutout.png',
  ),
  (
    keywords: [
      'beverage',
      'drink',
      'shake',
      'juice',
      'lime',
      'coffee',
      'tea',
      'chai',
      'mocktail',
      'soda',
      'cola',
      'lassi',
      'smoothie',
      'cooler',
    ],
    asset: 'assets/images/banner_food_drink_cutout.png',
  ),
  (
    keywords: [
      'dessert',
      'cake',
      'sweet',
      'pastry',
      'ice',
      'brownie',
      'waffle',
      'donut',
      'muffin',
      'pudding',
      'gulab',
      'halwa',
      'mithai',
    ],
    asset: 'assets/images/category_food_dessert_cutout.png',
  ),
  (
    keywords: [
      'bowl',
      'biryani',
      'rice',
      'thali',
      'combo',
      'meal',
      'main',
      'curry',
      'dal',
      'paneer',
      'platter',
      'box',
      'indian',
    ],
    asset: 'assets/images/banner_food_bowl_cutout.png',
  ),
];

/// Returns normalized non-"All" display categories preserving source order.
List<String> resolveStorefrontHomeCategories(
  List<String> categories,
  List<MenuItemModel> menuItems, {
  bool onlyWithItems = false,
}) {
  final itemCategories = <String>[];
  final itemCatKeys = <String>{};
  for (final item in menuItems) {
    final trimmed = item.category.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'all') continue;
    final lower = trimmed.toLowerCase();
    if (itemCatKeys.add(lower)) {
      itemCategories.add(trimmed);
    }
  }

  final out = <String>[];
  final seen = <String>{};
  for (final cat in categories) {
    final trimmed = cat.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'all') continue;
    final lower = trimmed.toLowerCase();
    if (onlyWithItems && !itemCatKeys.contains(lower)) continue;
    if (seen.add(lower)) out.add(trimmed);
  }

  if (out.isEmpty) {
    return itemCategories;
  }

  for (final itemCat in itemCategories) {
    if (seen.add(itemCat.toLowerCase())) {
      out.add(itemCat);
    }
  }
  return out;
}

/// Resolves the best bundled transparent cutout asset for a category name.
String resolveStorefrontCategoryFallbackAsset(String category, {int seed = 0}) {
  final lower = category.trim().toLowerCase();
  for (final rule in _categoryAssetRules) {
    for (final keyword in rule.keywords) {
      if (lower.contains(keyword)) {
        return rule.asset;
      }
    }
  }
  final hash = lower.codeUnits.fold<int>(seed, (acc, c) => acc + c);
  return _fallbackCutoutAssets[hash % _fallbackCutoutAssets.length];
}

/// Resolves the category image URL: prefers an explicit product image from items
/// in that category (available items first), otherwise returns the bundled cutout.
String resolveStorefrontCategoryImageUrl(
  String category,
  List<MenuItemModel> menuItems, {
  int seed = 0,
}) {
  final target = category.trim().toLowerCase();
  if (target.isEmpty || target == 'all') return '';

  String? fallbackProductImg;
  for (final item in menuItems) {
    if (item.category.trim().toLowerCase() != target) continue;
    final img = _extractItemPrimaryImage(item);
    if (img.isEmpty) continue;
    if (item.isAvailable && !item.isOutOfStock) {
      return img;
    }
    fallbackProductImg ??= img;
  }

  if (fallbackProductImg != null && fallbackProductImg.isNotEmpty) {
    return fallbackProductImg;
  }
  return resolveStorefrontCategoryFallbackAsset(category, seed: seed);
}

String _extractItemPrimaryImage(MenuItemModel item) {
  if (item.imageUrl.trim().isNotEmpty) return item.imageUrl.trim();
  for (final img in item.images) {
    if (img.trim().isNotEmpty) return img.trim();
  }
  final rawVideo = item.videoUrl.trim();
  if (rawVideo.isNotEmpty && YouTubeService.isYouTubeUrl(rawVideo)) {
    final videoId = YouTubeService.extractVideoId(rawVideo);
    if (videoId != null && videoId.isNotEmpty) {
      return YouTubeService.getThumbnailUrl(videoId);
    }
  }
  return '';
}

/// Primary gradient CTA button placed directly above the Home Categories grid.
class StorefrontExploreMenuButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final Color accentColor;
  final IconData icon;

  const StorefrontExploreMenuButton({
    super.key,
    this.label = 'Explore Menu',
    required this.onPressed,
    this.accentColor = const Color(0xFF064CF5),
    this.icon = Icons.restaurant_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final startColor = Color.lerp(accentColor, Colors.white, 0.14) ?? accentColor;
    final endColor = Color.lerp(accentColor, Colors.black, 0.08) ?? accentColor;

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(15),
      child: Ink(
        height: 48,
        decoration: BoxDecoration(
          gradient: onPressed == null
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [startColor, endColor],
                ),
          color: onPressed == null ? const Color(0xFF94A3B8) : null,
          borderRadius: BorderRadius.circular(15),
          boxShadow: onPressed == null
              ? null
              : [
                  BoxShadow(
                    color: accentColor.withValues(alpha: 0.28),
                    blurRadius: 12,
                    offset: const Offset(0, 5),
                  ),
                ],
        ),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(15),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 19, color: Colors.white),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.1,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 21,
                  color: Colors.white,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 3-column Categories image-card grid shared by Online Order & Table QR Home screens.
class StorefrontHomeCategoriesGrid extends StatelessWidget {
  final List<String> categories;
  final List<MenuItemModel> menuItems;
  final String selectedCategory;
  final ValueChanged<String> onSelectCategory;
  final Color accentColor;
  final bool onlyWithItems;

  const StorefrontHomeCategoriesGrid({
    super.key,
    required this.categories,
    required this.menuItems,
    required this.selectedCategory,
    required this.onSelectCategory,
    this.accentColor = const Color(0xFF064CF5),
    this.onlyWithItems = false,
  });

  @override
  Widget build(BuildContext context) {
    final displayCategories = resolveStorefrontHomeCategories(
      categories,
      menuItems,
      onlyWithItems: onlyWithItems,
    );
    if (displayCategories.isEmpty) {
      return const SizedBox.shrink();
    }

    final normalizedSelected = selectedCategory.trim().toLowerCase();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.grid_view_rounded,
              size: 21,
              color: accentColor,
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Categories',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF0F172A),
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            const columns = 3;
            const spacing = 10.0;
            final cardWidth = (constraints.maxWidth - (spacing * 2)) / columns;
            final minCardHeight = (cardWidth * 0.98).clamp(96.0, 132.0);
            final imageHeight = (cardWidth * 0.56).clamp(50.0, 72.0);
            final rowCount = (displayCategories.length / columns).ceil();

            return Column(
              children: List.generate(rowCount, (rowIndex) {
                return Padding(
                  padding: EdgeInsets.only(
                    bottom: rowIndex < rowCount - 1 ? spacing : 0,
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: List.generate(columns, (colIndex) {
                        final itemIndex = rowIndex * columns + colIndex;
                        final rightGap = colIndex < columns - 1 ? spacing : 0.0;
                        if (itemIndex >= displayCategories.length) {
                          return Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(right: rightGap),
                              child: const SizedBox.shrink(),
                            ),
                          );
                        }

                        final category = displayCategories[itemIndex];
                        final isSelected =
                            normalizedSelected.isNotEmpty &&
                            normalizedSelected != 'all' &&
                            normalizedSelected == category.trim().toLowerCase();
                        final imageUrl = resolveStorefrontCategoryImageUrl(
                          category,
                          menuItems,
                          seed: itemIndex,
                        );
                        final cutoutAsset = resolveStorefrontCategoryFallbackAsset(
                          category,
                          seed: itemIndex,
                        );

                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: rightGap),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(minHeight: minCardHeight),
                              child: _CategoryImageCard(
                                key: ValueKey('home_category_card_$category'),
                                label: category,
                                imageUrl: imageUrl,
                                cutoutAsset: cutoutAsset,
                                imageHeight: imageHeight,
                                isSelected: isSelected,
                                accentColor: accentColor,
                                onTap: () => onSelectCategory(category),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                );
              }),
            );
          },
        ),
      ],
    );
  }
}

class _CategoryImageCard extends StatelessWidget {
  final String label;
  final String imageUrl;
  final String cutoutAsset;
  final double imageHeight;
  final bool isSelected;
  final Color accentColor;
  final VoidCallback onTap;

  const _CategoryImageCard({
    super.key,
    required this.label,
    required this.imageUrl,
    required this.cutoutAsset,
    required this.imageHeight,
    required this.isSelected,
    required this.accentColor,
    required this.onTap,
  });

  bool get _isCutoutAsset =>
      imageUrl.startsWith('assets/images/banner_food_') ||
      imageUrl.startsWith('assets/images/category_food_');

  @override
  Widget build(BuildContext context) {
    final selectedTint = Color.lerp(Colors.white, accentColor, 0.14) ??
        const Color(0xFFD8E8FF);

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isSelected
              ? [const Color(0xFFFFFFFF), selectedTint]
              : const [Color(0xFFFFFFFF), Color(0xFFF1F6FF)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isSelected ? accentColor : const Color(0xFFDDE7F6),
          width: isSelected ? 1.5 : 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: isSelected
                ? accentColor.withValues(alpha: 0.16)
                : const Color(0x120F172A),
            blurRadius: isSelected ? 12 : 9,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  height: imageHeight,
                  child: Center(
                    child: _buildCategoryMedia(),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  label,
                  softWrap: true,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isSelected ? accentColor : const Color(0xFF0F172A),
                    height: 1.15,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryMedia() {
    final cutoutFallback = Image.asset(
      cutoutAsset,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => Icon(
        Icons.restaurant_menu_rounded,
        size: 30,
        color: accentColor,
      ),
    );

    if (_isCutoutAsset) {
      return Image.asset(
        imageUrl,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => cutoutFallback,
      );
    }

    if (imageUrl.startsWith('assets/')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 1.2,
          child: Image.asset(
            imageUrl,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, _, _) => cutoutFallback,
          ),
        ),
      );
    }

    final resolvedUrl = imageUrl.startsWith('/uploads/')
        ? ApiEndpoints.resolveMediaUrl(imageUrl)
        : imageUrl;

    if (resolvedUrl.startsWith('http://') ||
        resolvedUrl.startsWith('https://')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 1.2,
          child: Image.network(
            resolvedUrl,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => cutoutFallback,
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: buildFoodThumbnail(
        resolvedUrl,
        width: 68,
        height: 56,
        radius: 12,
        fit: BoxFit.cover,
      ),
    );
  }
}
