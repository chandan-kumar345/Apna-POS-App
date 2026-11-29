import 'package:flutter/foundation.dart';
import '../models/menu_item_model.dart';
import '../network/api_client.dart';
import '../network/api_endpoints.dart';

class ProductService {
  final ApiClient _apiClient = ApiClient();

  // In-memory cache for fast tab navigation
  static final Map<String, List<MenuItemModel>> _posCache = {};
  static DateTime? _lastCacheTime;

  static void clearPosCache() {
    _posCache.clear();
    _lastCacheTime = null;
  }

  /// High-speed POS catalog fetch with caching and lean projection
  Future<List<MenuItemModel>> fetchPosProducts({
    int page = 1,
    int limit = 100,
    String? category,
    String? search,
    bool forceRefresh = false,
  }) async {
    final cacheKey = '${category ?? "All"}_${search?.trim() ?? ""}_$page';
    final now = DateTime.now();

    // Cache valid for 3 minutes unless forceRefresh
    if (!forceRefresh &&
        _lastCacheTime != null &&
        now.difference(_lastCacheTime!).inMinutes < 3 &&
        _posCache.containsKey(cacheKey)) {
      return _posCache[cacheKey]!;
    }

    try {
      final queryParams = <String, dynamic>{
        'page': page,
        'limit': limit,
      };
      if (category != null && category.isNotEmpty && category != 'All') {
        queryParams['category'] = category;
      }
      if (search != null && search.trim().isNotEmpty) {
        queryParams['search'] = search.trim();
      }

      final response = await _apiClient.get(
        ApiEndpoints.productsPos,
        queryParameters: queryParams,
      );

      if (response != null && response['data'] != null) {
        final productsData = response['data']['products'] as List<dynamic>?;
        final list = productsData != null
            ? productsData
                .map((p) => MenuItemModel.fromJson(p as Map<String, dynamic>))
                .toList()
            : <MenuItemModel>[];
        _posCache[cacheKey] = list;
        _lastCacheTime = now;
        return list;
      }
      _posCache[cacheKey] = [];
      _lastCacheTime = now;
      return [];
    } catch (e) {
      debugPrint('[ProductService.fetchPosProducts] error: $e');
      if (!forceRefresh && _posCache.containsKey(cacheKey)) {
        return _posCache[cacheKey]!;
      }
      return fetchProducts(page: page, limit: limit, category: category, search: search);
    }
  }

  /// Fetch products from backend with optional category and search filters
  Future<List<MenuItemModel>> fetchProducts({
    int page = 1,
    int limit = 100,
    String? category,
    String? search,
  }) async {
    try {
      final queryParams = <String, dynamic>{
        'page': page,
        'limit': limit,
      };
      if (category != null && category.isNotEmpty && category != 'All') {
        queryParams['category'] = category;
      }
      if (search != null && search.trim().isNotEmpty) {
        queryParams['search'] = search.trim();
      }

      final response = await _apiClient.get(
        ApiEndpoints.products,
        queryParameters: queryParams,
      );

      if (response != null && response['data'] != null) {
        final productsData = response['data']['products'] as List<dynamic>?;
        if (productsData != null) {
          return productsData
              .map((p) => MenuItemModel.fromJson(p as Map<String, dynamic>))
              .toList();
        }
      }
      return [];
    } catch (e) {
      debugPrint('[ProductService.fetchProducts] error: $e');
      rethrow;
    }
  }

  /// Create a new product in backend MongoDB
  Future<MenuItemModel> createProduct(MenuItemModel item) async {
    try {
      clearPosCache();
      final payload = item.toJson();

      final response = await _apiClient.post(
        ApiEndpoints.products,
        data: payload,
      );

      if (response != null && response is Map && response['data'] != null && response['data']['product'] != null) {
        return MenuItemModel.fromJson(response['data']['product'] as Map);
      }
      return item;
    } catch (e) {
      debugPrint('[ProductService.createProduct] error: $e');
      rethrow;
    }
  }

  /// Update an existing product (prefer Mongo ObjectId [item.id] when valid so edits always hit the exact document).
  Future<MenuItemModel> updateProduct(MenuItemModel item) async {
    try {
      clearPosCache();
      final payload = item.toJson();
      final cleanId = item.id.trim();
      final isMongoObjectId = RegExp(r'^[a-fA-F0-9]{24}$').hasMatch(cleanId);
      final targetId = isMongoObjectId
          ? cleanId
          : (item.productId.trim().isNotEmpty ? item.productId.trim() : cleanId);

      final response = await _apiClient.put(
        '${ApiEndpoints.products}/$targetId',
        data: payload,
      );

      if (response != null && response is Map && response['data'] != null && response['data']['product'] != null) {
        return MenuItemModel.fromJson(response['data']['product'] as Map);
      }
      return item;
    } catch (e) {
      debugPrint('[ProductService.updateProduct] error: $e');
      rethrow;
    }
  }

  /// Delete a product
  Future<bool> deleteProduct(String productId) async {
    try {
      clearPosCache();
      await _apiClient.delete('${ApiEndpoints.products}/$productId');
      return true;
    } catch (e) {
      debugPrint('[ProductService.deleteProduct] error: $e');
      rethrow;
    }
  }

  /// Fetch categories list and optionally populate category images map
  Future<List<String>> fetchCategories({Map<String, String>? categoryImagesTarget}) async {
    try {
      final response = await _apiClient.get(ApiEndpoints.categories);
      if (response != null && response['data'] != null && response['data']['categories'] != null) {
        final raw = response['data']['categories'] as List<dynamic>;
        final List<String> result = [];
        for (final c in raw) {
          if (c is String && c.trim().isNotEmpty) {
            result.add(c.trim());
          } else if (c is Map) {
            final name = (c['name'] ?? '').toString().trim();
            final img = (c['image'] ?? c['imageUrl'] ?? '').toString().trim();
            if (name.isNotEmpty) {
              result.add(name);
              if (img.isNotEmpty && categoryImagesTarget != null) {
                categoryImagesTarget[name.toLowerCase()] = img;
                categoryImagesTarget[name] = img;
              }
            }
          }
        }
        return result;
      }
      return [];
    } catch (e) {
      debugPrint('[ProductService.fetchCategories] error: $e');
      return [];
    }
  }

  /// Add new category with optional Cloudflare R2 image URL
  Future<bool> createCategory(String name, {String? imageUrl}) async {
    try {
      final payload = <String, dynamic>{'name': name.trim()};
      if (imageUrl != null && imageUrl.trim().isNotEmpty) {
        payload['image'] = imageUrl.trim();
        payload['imageUrl'] = imageUrl.trim();
      }
      await _apiClient.post(
        ApiEndpoints.categories,
        data: payload,
      );
      return true;
    } catch (e) {
      debugPrint('[ProductService.createCategory] error: $e');
      rethrow;
    }
  }

  /// Edit / rename category with optional Cloudflare R2 image URL (cascades on backend to all products)
  Future<bool> updateCategory(String oldName, String newName, {String? imageUrl, int? sortOrder}) async {
    try {
      final payload = <String, dynamic>{'name': newName.trim()};
      if (imageUrl != null) {
        payload['image'] = imageUrl.trim();
        payload['imageUrl'] = imageUrl.trim();
      }
      if (sortOrder != null) {
        payload['sortOrder'] = sortOrder;
      }
      await _apiClient.put(
        '${ApiEndpoints.categories}/${Uri.encodeComponent(oldName.trim())}',
        data: payload,
      );
      return true;
    } catch (e) {
      debugPrint('[ProductService.updateCategory] error: $e');
      rethrow;
    }
  }

  /// Update category sort order
  Future<bool> updateCategorySortOrder(String name, int sortOrder) async {
    try {
      await _apiClient.put(
        '${ApiEndpoints.categories}/${Uri.encodeComponent(name.trim())}',
        data: {'sortOrder': sortOrder},
      );
      return true;
    } catch (e) {
      debugPrint('[ProductService.updateCategorySortOrder] error: $e');
      return false;
    }
  }

  /// Delete category
  Future<bool> deleteCategory(String name) async {
    try {
      await _apiClient.delete('${ApiEndpoints.categories}/${Uri.encodeComponent(name.trim())}');
      return true;
    } catch (e) {
      debugPrint('[ProductService.deleteCategory] error: $e');
      rethrow;
    }
  }

  /// Bulk import products from CSV with robust cloud sync and createProduct fallback
  Future<List<MenuItemModel>> bulkImport(List<MenuItemModel> items) async {
    clearPosCache();
    if (items.isEmpty) return [];

    try {
      final payload = {
        'items': items.map((item) => item.toJson()).toList(),
      };

      final response = await _apiClient.post(
        ApiEndpoints.productsBulk,
        data: payload,
      );

      if (response != null && response is Map && response['data'] != null) {
        final List<dynamic>? rawList = response['data']['products'] as List<dynamic>? ??
            response['data']['items'] as List<dynamic>?;
        if (rawList != null && rawList.isNotEmpty) {
          return rawList
              .map((p) => MenuItemModel.fromJson(p as Map<dynamic, dynamic>))
              .toList();
        }
      }
    } catch (e) {
      debugPrint('[ProductService.bulkImport] /products/bulk error, falling back to individual product creation: $e');
    }

    // Fallback: create each product using standard createProduct API (/products)
    final List<MenuItemModel> createdList = [];
    for (final item in items) {
      try {
        final created = await createProduct(item);
        createdList.add(created);
      } catch (e) {
        debugPrint('[ProductService.bulkImport] createProduct fallback error for "${item.name}": $e');
        createdList.add(item);
      }
    }
    return createdList;
  }
}

