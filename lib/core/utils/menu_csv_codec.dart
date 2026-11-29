import 'dart:convert';
import '../models/menu_item_model.dart';

/// Parsed output and media/addon counts returned by [MenuCsvCodec.parseMenuCsv].
class MenuCsvParseResult {
  final List<MenuItemModel> items;
  final int imageItemCount;
  final int videoItemCount;
  final int addonItemCount;
  final int variantAddonItemCount;

  const MenuCsvParseResult({
    required this.items,
    required this.imageItemCount,
    required this.videoItemCount,
    required this.addonItemCount,
    required this.variantAddonItemCount,
  });
}

/// Advanced menu CSV codec supporting images, videos, item addons, and variant-wise addons.
class MenuCsvCodec {
  MenuCsvCodec._();

  static const String sampleTemplateCsv =
      'Product Name,Category,Price,Food Type,Stock,GST (%),Custom Variants,Image URL,Video URL,Addons,Variant Addons,Description,Status\n'
      'Shahi Paneer,Main Course,230,Veg,50,5,Half:130 | Full:230,https://images.unsplash.com/photo-1631452180519-c014fe946bc7?w=800&auto=format&fit=crop&q=80,https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4,Butter Naan Dip:30 | Extra Gravy:40,Half => Extra Paneer:35 | Full => Extra Paneer:60; Extra Cream:25,Rich and creamy paneer curry,Active\n'
      'Dal Tadka,Main Course,199,Veg,50,5,Half:110 | Full:199,https://images.unsplash.com/photo-1546833999-b9f581a1996d?w=800&auto=format&fit=crop&q=80,,Roasted Papad:15 | Desi Ghee Tadka:25,Half => Extra Tadka:20 | Full => Extra Tadka:35,Classic yellow dal with tadka,Active\n'
      'Butter Naan,Bread,45,Veg,100,5,,https://images.unsplash.com/photo-1601050690597-df0568f70950?w=800&auto=format&fit=crop&q=80,,Extra Butter:15 | Garlic Brush:20,,Crispy clay oven bread,Active\n'
      'Chicken Biryani,Rice & Biryani,280,Non-Veg,30,5,Half:160 | Full:280,https://images.unsplash.com/photo-1563379091339-03b21ab4a4f8?w=800&auto=format&fit=crop&q=80,https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerEscapes.mp4,Boiled Egg:25 | Raita:30,Half => Extra Chicken Piece:70 | Full => Extra Chicken Piece:120; Boneless Upgrade:90,Aromatic spiced rice with tender chicken,Active\n'
      'Cold Coffee,Beverages,120,Beverage,40,18,Small:80 | Regular:120 | Large:160,https://images.unsplash.com/photo-1461023058943-07fcbe16d735?w=800&auto=format&fit=crop&q=80,,Vanilla Ice Cream Scoop:35 | Choco Chips:25,Small => Extra Shot:25 | Regular => Extra Shot:35; Whipped Cream:30 | Large => Extra Shot:45; Whipped Cream:40,Chilled creamy coffee shake,Active\n'
      'Margherita Pizza,Pizza,249,Veg,25,12,Regular:199 | Medium:299 | Large:399,https://images.unsplash.com/photo-1574071318508-1cdbab80d002?w=800&auto=format&fit=crop&q=80 | https://images.unsplash.com/photo-1513104890138-7c749659a591?w=800&auto=format&fit=crop&q=80,https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerJoy.mp4,Oregano Dip:20 | Chilli Flakes Dip:15,Regular => Extra Cheese:40; Olives:30 | Medium => Extra Cheese:60; Olives:45 | Large => Extra Cheese:80; Truffle Oil:90,Fresh mozzarella and basil pizza,Active\n';

  /// Parses raw CSV text following RFC-4180 quotes and escaped double quotes (`""`).
  static List<List<String>> parseCsvContent(String rawText) {
    final normalized = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final List<List<String>> rows = [];
    final List<String> currentRow = [];
    final StringBuffer currentCell = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < normalized.length; i++) {
      final char = normalized[i];
      if (char == '"') {
        if (!inQuotes) {
          if (currentCell.toString().trim().isEmpty) {
            currentCell.clear();
            inQuotes = true;
          } else {
            // Preserve mid-cell inch marks in unquoted fields (e.g. `Regular (7"):249`).
            currentCell.write('"');
          }
        } else if (i + 1 < normalized.length && normalized[i + 1] == '"') {
          currentCell.write('"');
          i++;
        } else if (_isClosingQuote(normalized, i)) {
          inQuotes = false;
        } else {
          currentCell.write('"');
        }
      } else if (char == ',' && !inQuotes) {
        currentRow.add(currentCell.toString().trim());
        currentCell.clear();
      } else if (char == '\n' && !inQuotes) {
        currentRow.add(currentCell.toString().trim());
        currentCell.clear();
        if (currentRow.any((c) => c.isNotEmpty)) {
          rows.add(List<String>.from(currentRow));
        }
        currentRow.clear();
      } else {
        currentCell.write(char);
      }
    }

    if (currentCell.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(currentCell.toString().trim());
      if (currentRow.any((c) => c.isNotEmpty)) {
        rows.add(List<String>.from(currentRow));
      }
    }

    return rows;
  }

  static bool _isClosingQuote(String input, int quoteIndex) {
    int j = quoteIndex + 1;
    while (j < input.length && (input[j] == ' ' || input[j] == '\t')) {
      j++;
    }
    return j >= input.length || input[j] == ',' || input[j] == '\n';
  }

  /// Parses `Name:Price`, `Name:Price:Stock`, `Name=Price`, or `Name-Price` variants separated by `|`, `;`, `\n`, or `,`.
  static List<ProductVariant> parseVariantsFromCsv(String rawText) {
    final cleanText = rawText.trim();
    if (cleanText.isEmpty) return const [];

    if (cleanText.startsWith('[') && cleanText.endsWith(']')) {
      try {
        final decoded = jsonDecode(cleanText);
        if (decoded is List) {
          return decoded
              .whereType<Map>()
              .map((v) => ProductVariant.fromJson(v))
              .where((v) => v.name.isNotEmpty)
              .toList();
        }
      } catch (_) {}
    }

    final chunks = _splitEntries(cleanText);
    final List<ProductVariant> variants = [];
    for (final chunk in chunks) {
      final clean = chunk.trim();
      if (clean.isEmpty) continue;

      String vName = '';
      double vPrice = 0.0;
      int vStock = -1;

      if (clean.contains(':')) {
        final parts = clean.split(':');
        vName = parts[0].trim();
        if (parts.length > 1) {
          vPrice = _extractNumber(parts[1]) ?? 0.0;
        }
        if (parts.length > 2) {
          final stockDigits = parts[2].replaceAll(RegExp(r'[^0-9\-]'), '');
          vStock = int.tryParse(stockDigits) ?? -1;
        }
      } else if (clean.contains('=')) {
        final parts = clean.split('=');
        vName = parts[0].trim();
        if (parts.length > 1) vPrice = _extractNumber(parts[1]) ?? 0.0;
      } else if (clean.contains('-')) {
        final parts = clean.split('-');
        vName = parts[0].trim();
        if (parts.length > 1) vPrice = _extractNumber(parts[1]) ?? 0.0;
      } else {
        vName = clean;
      }

      if (vName.isNotEmpty) {
        variants.add(ProductVariant(name: vName, price: vPrice, stock: vStock));
      }
    }
    return variants;
  }

  static double? parseGstFromCsv(String rawText) {
    if (rawText.trim().isEmpty) return null;
    final clean = rawText.replaceAll('%', '').trim().toLowerCase();
    if (clean == 'exempt' || clean == 'nil' || clean == 'none' || clean == 'zero' || clean == '0') {
      return 0.0;
    }
    return double.tryParse(clean);
  }

  /// Splits image or media URL lists on `|`, `;`, newlines, or `,` when followed by a URL/data scheme
  /// so query strings or Cloudinary transforms containing commas (e.g. `w_800,q_auto`) stay intact.
  static List<String> parseMediaUrls(String rawText) {
    final cleanText = rawText.trim();
    if (cleanText.isEmpty) return const [];

    if (cleanText.startsWith('[') && cleanText.endsWith(']')) {
      try {
        final decoded = jsonDecode(cleanText);
        if (decoded is List) {
          return decoded
              .map((e) => (e ?? '').toString().trim())
              .where((s) => s.isNotEmpty)
              .toList();
        }
      } catch (_) {}
    }

    final List<String> urls = [];
    final primaryChunks = cleanText.split(RegExp(r'\s*[|;\n]\s*'));
    for (final chunk in primaryChunks) {
      final subChunks = chunk.split(RegExp(r'\s*,\s*(?=https?://|data:|/)'));
      for (final u in subChunks) {
        final trimmed = u.trim();
        if (trimmed.isNotEmpty && !urls.contains(trimmed)) {
          urls.add(trimmed);
        }
      }
    }
    return urls;
  }

  /// Parses item-level addons such as `Extra Cheese:40 | Olives:30@https://...` or JSON arrays.
  static List<ProductAddon> parseAddonsFromCsv(String rawText, {bool allowCommaDelimiter = true}) {
    final cleanText = rawText.trim();
    if (cleanText.isEmpty) return const [];

    if (cleanText.startsWith('[') && cleanText.endsWith(']')) {
      try {
        final decoded = jsonDecode(cleanText);
        if (decoded is List) {
          return decoded
              .whereType<Map>()
              .map((a) => ProductAddon.fromJson(a))
              .where((a) => a.name.isNotEmpty)
              .toList();
        }
      } catch (_) {}
    }

    final chunks = _splitAddonEntries(cleanText, allowCommaDelimiter: allowCommaDelimiter);
    final List<ProductAddon> result = [];
    final Set<String> seen = {};
    for (final rawEntry in chunks) {
      final addon = _parseSingleAddon(rawEntry);
      if (addon != null && !seen.contains(addon.name.toLowerCase())) {
        seen.add(addon.name.toLowerCase());
        result.add(addon);
      }
    }
    return result;
  }

  /// Parses variant-wise addons mapping variant names to their specific addons.
  ///
  /// Supported formats:
  /// - `Regular => Extra Cheese:40, Olives:30 | Medium => Extra Cheese:60; Olives:45`
  /// - `Regular -> Extra Cheese:40 | Large -> Truffle Oil:90`
  /// - JSON map: `{"Regular":[{"name":"Extra Cheese","price":40}]}`
  static Map<String, List<ProductAddon>> parseVariantAddonsFromCsv(String rawText) {
    final cleanText = rawText.trim();
    if (cleanText.isEmpty) return const {};

    if (cleanText.startsWith('{') && cleanText.endsWith('}')) {
      try {
        final decoded = jsonDecode(cleanText);
        if (decoded is Map) {
          final Map<String, List<ProductAddon>> map = {};
          for (final entry in decoded.entries) {
            final key = entry.key.toString().trim();
            if (key.isEmpty) continue;
            if (entry.value is List) {
              final addons = (entry.value as List)
                  .whereType<Map>()
                  .map((a) => ProductAddon.fromJson(a))
                  .where((a) => a.name.isNotEmpty)
                  .toList();
              if (addons.isNotEmpty) map[key] = addons;
            } else if (entry.value is String) {
              final addons = parseAddonsFromCsv(entry.value as String);
              if (addons.isNotEmpty) map[key] = addons;
            }
          }
          return map;
        }
      } catch (_) {}
    }

    final List<String> groups = cleanText.contains('|')
        ? cleanText.split('|')
        : (cleanText.contains('\n') ? cleanText.split('\n') : [cleanText]);

    final Map<String, List<ProductAddon>> map = {};
    for (final group in groups) {
      final segment = group.trim();
      if (segment.isEmpty) continue;

      String? variantKey;
      String addonsPayload = '';

      final arrowMatch = RegExp(r'^(.+?)\s*(?:=>|->|::)\s*(.+)$').firstMatch(segment);
      if (arrowMatch != null) {
        variantKey = arrowMatch.group(1)?.trim();
        addonsPayload = arrowMatch.group(2)?.trim() ?? '';
      } else {
        // Support `VariantName: Addon1:40, Addon2:50` when RHS itself holds price/addon separators.
        final colonIdx = segment.indexOf(':');
        if (colonIdx > 0) {
          final lhs = segment.substring(0, colonIdx).trim();
          final rhs = segment.substring(colonIdx + 1).trim();
          if (rhs.contains(':') || rhs.contains('=') || rhs.contains(';') || rhs.contains(',')) {
            variantKey = lhs;
            addonsPayload = rhs;
          }
        }
      }

      if (variantKey == null || variantKey.isEmpty || addonsPayload.isEmpty) continue;
      final addons = parseAddonsFromCsv(addonsPayload);
      if (addons.isNotEmpty) {
        map.update(
          variantKey,
          (existing) => _mergeAddons(existing, addons),
          ifAbsent: () => addons,
        );
      }
    }
    return map;
  }

  /// Parses an entire CSV file into validated [MenuItemModel] objects.
  /// Throws [FormatException] when headers omit required Product Name or Price columns.
  static MenuCsvParseResult parseMenuCsv(String csvContent, {int? idSeedMs}) {
    final rows = parseCsvContent(csvContent);
    if (rows.length < 2) {
      throw const FormatException('CSV file has no data rows. Please use the template format.');
    }

    final headers = rows[0].map((e) => e.trim().toLowerCase()).toList();
    final nameIdx = headers.indexWhere((h) => h.contains('product') || h.contains('name') || h == 'item');
    final priceIdx = headers.indexWhere((h) => h.contains('price') || h.contains('rate') || h.contains('mrp') || h == 'amount');
    if (nameIdx == -1 || priceIdx == -1) {
      throw const FormatException(
        'Incorrect template format! Required columns "Product Name" and "Price" were not found in the header. Please download the sample template above.',
      );
    }

    final catIdx = headers.indexWhere((h) => h.contains('category') || h.contains('cat'));
    final typeIdx = headers.indexWhere((h) => h.contains('food') || h.contains('type'));
    final descIdx = headers.indexWhere((h) => h.contains('desc'));
    final stockIdx = headers.indexWhere((h) => h.contains('stock') || h.contains('quantity') || h.contains('qty'));
    final gstIdx = headers.indexWhere((h) => h.contains('gst') || h.contains('tax'));
    final variantAddonIdx = headers.indexWhere(
      (h) =>
          ((h.contains('variant') || h.contains('varient')) && (h.contains('addon') || h.contains('add-on') || h.contains('add on'))) ||
          h == 'variant_addons',
    );
    final variantIdx = headers.indexWhere(
      (h) =>
          !h.contains('addon') &&
          !h.contains('add-on') &&
          !h.contains('add on') &&
          (h.contains('variant') || h.contains('varient') || h.contains('portion') || h.contains('size')),
    );
    final imageIdx = headers.indexWhere(
      (h) => h.contains('image') || h.contains('img') || h.contains('photo') || h.contains('thumbnail'),
    );
    final videoIdx = headers.indexWhere((h) => h.contains('video'));
    final addonIdx = headers.indexWhere(
      (h) =>
          (h.contains('addon') || h.contains('add-on') || h.contains('add on') || h == 'extras') &&
          !h.contains('variant') &&
          !h.contains('varient'),
    );
    final statusIdx = headers.indexWhere((h) => h.contains('status') || h.contains('avail'));

    final int baseStamp = idSeedMs ?? DateTime.now().millisecondsSinceEpoch;
    final List<MenuItemModel> items = [];
    int imageItemCount = 0;
    int videoItemCount = 0;
    int addonItemCount = 0;
    int variantAddonItemCount = 0;

    for (int i = 1; i < rows.length; i++) {
      final row = rows[i];
      if (row.isEmpty) continue;
      final pName = _cell(row, nameIdx);
      if (pName.isEmpty) continue;

      final rawPriceStr = _cell(row, priceIdx).replaceAll(RegExp(r'[^0-9.]'), '');
      final pPrice = double.tryParse(rawPriceStr) ?? 0.0;
      final pCat = catIdx != -1 ? _cell(row, catIdx) : 'General';
      final pTypeRaw = typeIdx != -1 ? _cell(row, typeIdx).toLowerCase() : 'veg';
      final pDesc = descIdx != -1 ? _cell(row, descIdx) : '';
      final pStockRaw = stockIdx != -1 ? _cell(row, stockIdx).replaceAll(RegExp(r'[^0-9\-]'), '') : '50';
      final pStock = int.tryParse(pStockRaw) ?? 50;
      final pGst = gstIdx != -1 ? parseGstFromCsv(_cell(row, gstIdx)) : null;

      final baseVariants = variantIdx != -1 ? parseVariantsFromCsv(_cell(row, variantIdx)) : const <ProductVariant>[];
      final mediaUrls = imageIdx != -1 ? parseMediaUrls(_cell(row, imageIdx)) : const <String>[];
      final videoUrls = videoIdx != -1 ? parseMediaUrls(_cell(row, videoIdx)) : const <String>[];
      final primaryImage = mediaUrls.isNotEmpty ? mediaUrls.first : '';
      final primaryVideo = videoUrls.isNotEmpty ? videoUrls.first : '';
      final itemAddons = addonIdx != -1 ? parseAddonsFromCsv(_cell(row, addonIdx)) : const <ProductAddon>[];
      final variantAddonsMap = variantAddonIdx != -1 ? parseVariantAddonsFromCsv(_cell(row, variantAddonIdx)) : const <String, List<ProductAddon>>{};

      final attachedVariants = _attachVariantAddons(baseVariants, variantAddonsMap);

      final pStatusRaw = statusIdx != -1 ? _cell(row, statusIdx).toLowerCase() : 'active';
      final pIsAvailable = !pStatusRaw.contains('inactive') && !pStatusRaw.contains('disable') && !pStatusRaw.contains('no');

      final foodType = pTypeRaw.contains('non')
          ? 'Non-Veg'
          : (pTypeRaw.contains('egg') ? 'Egg' : (pTypeRaw.contains('bev') ? 'Beverage' : 'Veg'));

      final finalBasePrice = (pPrice == 0.0 && attachedVariants.isNotEmpty) ? attachedVariants.first.price : pPrice;

      if (mediaUrls.isNotEmpty) imageItemCount++;
      if (primaryVideo.isNotEmpty) videoItemCount++;
      if (itemAddons.isNotEmpty) addonItemCount++;
      if (attachedVariants.any((v) => v.addons.isNotEmpty)) variantAddonItemCount++;

      items.add(MenuItemModel(
        id: 'PRD-$baseStamp-$i',
        name: pName,
        description: pDesc,
        category: pCat.isNotEmpty ? pCat : 'General',
        price: finalBasePrice,
        imageUrl: primaryImage,
        images: mediaUrls,
        videoUrl: primaryVideo,
        itemType: foodType,
        stockQuantity: pStock,
        gstPercent: pGst,
        variants: attachedVariants,
        addons: itemAddons,
        isAvailable: pIsAvailable,
      ));
    }

    if (items.isEmpty) {
      throw const FormatException('No valid products found in CSV. Ensure rows contain product names and prices.');
    }

    return MenuCsvParseResult(
      items: items,
      imageItemCount: imageItemCount,
      videoItemCount: videoItemCount,
      addonItemCount: addonItemCount,
      variantAddonItemCount: variantAddonItemCount,
    );
  }

  /// Serializes menu items into a full 13-column CSV ready for Excel, Google Sheets, and re-import.
  static String exportMenuToCsv(List<MenuItemModel> items) {
    final buffer = StringBuffer();
    buffer.writeln(
      'Product Name,Category,Price,Food Type,Stock,GST (%),Custom Variants,Image URL,Video URL,Addons,Variant Addons,Status,Description',
    );
    for (final item in items) {
      final variantsStr = item.variants.isNotEmpty
          ? item.variants
              .map((v) {
                final priceStr = _formatNum(v.price);
                return v.stock >= 0 ? '${v.name}:$priceStr:${v.stock}' : '${v.name}:$priceStr';
              })
              .join(' | ')
          : '';
      final imageUrls = item.images.isNotEmpty
          ? item.images
          : (item.imageUrl.trim().isNotEmpty ? [item.imageUrl.trim()] : const <String>[]);
      final imagesStr = imageUrls.join(' | ');
      final addonsStr = _formatAddons(item.addons, itemSeparator: ' | ');
      final variantAddonsStr = item.variants
          .where((v) => v.addons.isNotEmpty)
          .map((v) => '${v.name} => ${_formatAddons(v.addons, itemSeparator: '; ')}')
          .join(' | ');
      final gstStr = item.gstPercent != null ? _formatNum(item.gstPercent!) : '';

      final cells = [
        _escapeCsvCell(item.name),
        _escapeCsvCell(item.category),
        _formatNum(item.price),
        _escapeCsvCell(item.itemType),
        '${item.stockQuantity}',
        _escapeCsvCell(gstStr),
        _escapeCsvCell(variantsStr),
        _escapeCsvCell(imagesStr),
        _escapeCsvCell(item.videoUrl.trim()),
        _escapeCsvCell(addonsStr),
        _escapeCsvCell(variantAddonsStr),
        item.isAvailable ? 'Active' : 'Inactive',
        _escapeCsvCell(item.description),
      ];
      buffer.writeln(cells.join(','));
    }
    return buffer.toString();
  }

  static String _cell(List<String> row, int idx) =>
      (idx >= 0 && idx < row.length) ? row[idx].trim() : '';

  static List<String> _splitEntries(String text) {
    if (text.contains('|')) return text.split('|');
    if (text.contains(';')) return text.split(';');
    if (text.contains('\n')) return text.split('\n');
    if (text.contains(',')) return text.split(',');
    return [text];
  }

  static List<String> _splitAddonEntries(String text, {bool allowCommaDelimiter = true}) {
    if (text.contains('|')) return text.split('|');
    if (text.contains(';')) return text.split(';');
    if (text.contains('\n')) return text.split('\n');
    if (!allowCommaDelimiter || !text.contains(',')) return [text];

    // Split on commas outside URL segments (e.g. `@https://.../w_400,q_auto/a.jpg`).
    final List<String> entries = [];
    final StringBuffer buf = StringBuffer();
    bool inUrl = false;
    for (int i = 0; i < text.length; i++) {
      final ch = text[i];
      if (ch == '@' && i + 1 < text.length && text.substring(i + 1).trimLeft().startsWith('http')) {
        inUrl = true;
      } else if (inUrl && (ch == ' ' || ch == '\t')) {
        inUrl = false;
      }
      if (ch == ',' && !inUrl) {
        entries.add(buf.toString().trim());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    if (buf.isNotEmpty) entries.add(buf.toString().trim());
    return entries;
  }

  static ProductAddon? _parseSingleAddon(String raw) {
    String clean = raw.trim();
    if (clean.isEmpty) return null;

    String imageUrl = '';
    final atIdx = clean.indexOf('@');
    if (atIdx > 0) {
      final candidate = clean.substring(atIdx + 1).trim();
      if (candidate.startsWith('http://') || candidate.startsWith('https://') || candidate.startsWith('/')) {
        imageUrl = candidate;
        clean = clean.substring(0, atIdx).trim();
      }
    }

    String name = clean;
    double price = 0.0;

    if (clean.contains(':')) {
      final idx = clean.lastIndexOf(':');
      name = clean.substring(0, idx).trim();
      price = _extractNumber(clean.substring(idx + 1)) ?? 0.0;
    } else if (clean.contains('=')) {
      final idx = clean.lastIndexOf('=');
      name = clean.substring(0, idx).trim();
      price = _extractNumber(clean.substring(idx + 1)) ?? 0.0;
    } else {
      final parenMatch = RegExp(r'^(.+?)\s*\(\s*[₹Rs.]*\s*([0-9]+(?:\.[0-9]+)?)\s*\)$').firstMatch(clean);
      if (parenMatch != null) {
        name = parenMatch.group(1)!.trim();
        price = double.tryParse(parenMatch.group(2)!) ?? 0.0;
      } else {
        final dashMatch = RegExp(r'^(.+?)\s+-\s*[₹Rs.]*\s*([0-9]+(?:\.[0-9]+)?)$').firstMatch(clean);
        if (dashMatch != null) {
          name = dashMatch.group(1)!.trim();
          price = double.tryParse(dashMatch.group(2)!) ?? 0.0;
        }
      }
    }

    if (name.isEmpty) return null;
    return ProductAddon(name: name, price: price < 0 ? 0.0 : price, imageUrl: imageUrl);
  }

  static List<ProductVariant> _attachVariantAddons(
    List<ProductVariant> variants,
    Map<String, List<ProductAddon>> variantAddonsMap,
  ) {
    if (variants.isEmpty || variantAddonsMap.isEmpty) return variants;

    final List<ProductAddon> wildcardAddons = [];
    for (final entry in variantAddonsMap.entries) {
      final k = entry.key.trim().toLowerCase();
      if (k == '*' || k == 'all') {
        wildcardAddons.addAll(entry.value);
      }
    }

    return variants.map((v) {
      final vNorm = _normalizeVariantKey(v.name);
      final List<ProductAddon> matched = [...wildcardAddons];
      for (final entry in variantAddonsMap.entries) {
        final keyLower = entry.key.trim().toLowerCase();
        if (keyLower == '*' || keyLower == 'all') continue;
        if (keyLower == v.name.trim().toLowerCase() || _normalizeVariantKey(entry.key) == vNorm) {
          matched.addAll(entry.value);
        }
      }
      if (matched.isEmpty) return v;
      return v.copyWith(addons: _mergeAddons(v.addons, matched));
    }).toList();
  }

  static String _normalizeVariantKey(String raw) =>
      raw.replaceAll(RegExp(r'\(.*?\)'), '').trim().toLowerCase();

  static List<ProductAddon> _mergeAddons(List<ProductAddon> base, List<ProductAddon> extra) {
    final List<ProductAddon> merged = List<ProductAddon>.from(base);
    final seen = base.map((a) => a.name.toLowerCase()).toSet();
    for (final addon in extra) {
      if (seen.add(addon.name.toLowerCase())) {
        merged.add(addon);
      }
    }
    return merged;
  }

  static double? _extractNumber(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^0-9.]'), '');
    if (cleaned.isEmpty) return null;
    return double.tryParse(cleaned);
  }

  static String _formatNum(double val) =>
      val == val.roundToDouble() ? val.toStringAsFixed(0) : val.toStringAsFixed(2);

  static String _formatAddons(List<ProductAddon> addons, {required String itemSeparator}) => addons
      .map((a) {
        final base = '${a.name}:${_formatNum(a.price)}';
        return a.imageUrl.trim().isNotEmpty ? '$base@${a.imageUrl.trim()}' : base;
      })
      .join(itemSeparator);

  static String _escapeCsvCell(String value) => '"${value.replaceAll('"', '""')}"';
}
