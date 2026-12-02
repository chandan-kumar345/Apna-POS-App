import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/database/database_service.dart';
import '../../core/models/restaurant_model.dart';
import '../../core/models/table_model.dart';
import '../../core/navigation/storefront_route.dart';
import '../../core/network/api_endpoints.dart';
import '../../core/utils/storefront_share_helper.dart';
import '../storefront/screens/customer_storefront_screen.dart';

/// Table Stand Themes for Designer QR Stand Printing (Matching Reference UI)
enum TableStandTheme {
  oceanSapphire,
  midnightCharcoal,
  goldenAmber,
  royalEmerald,
  crimsonRuby,
}

class StandThemeConfig {
  final String label;
  final String shortLabel;
  final String subtitle;
  final List<Color> backgroundGradient;
  final List<Color> buttonGradient;
  final Color qrEyeColor;
  final Color qrDataColor;
  final Color accentPillBg;
  final Color accentPillText;

  const StandThemeConfig({
    required this.label,
    required this.shortLabel,
    required this.subtitle,
    required this.backgroundGradient,
    required this.buttonGradient,
    required this.qrEyeColor,
    required this.qrDataColor,
    required this.accentPillBg,
    required this.accentPillText,
  });
}

/// Curated restaurant ambiance background presets for standees
class StandeeBackgroundPreset {
  final String id;
  final String name;
  final String description;
  final String imageUrl;

  const StandeeBackgroundPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.imageUrl,
  });
}

class TableQrDownloadScreen extends StatefulWidget {
  final String? initialTableCode;

  const TableQrDownloadScreen({
    super.key,
    this.initialTableCode,
  });

  @override
  State<TableQrDownloadScreen> createState() => _TableQrDownloadScreenState();
}

class _TableQrDownloadScreenState extends State<TableQrDownloadScreen> {
  final DatabaseService _db = DatabaseService();
  final Map<String, GlobalKey> _cardKeys = {};
  final Map<String, Uint8List> _base64Cache = {};

  static const String _prefStandeeBgKey = 'table_qr_standee_custom_bg_v1';

  TableStandTheme _currentTheme = TableStandTheme.oceanSapphire;
  String _selectedFloor = 'All';
  String _searchQuery = '';
  bool _isDownloadingAll = false;
  final String _restaurantCode = 'R1';

  /// Active custom background image across ALL table standees (URL, local path, or null)
  String? _customStandeeBg;

  // Curated high-resolution restaurant ambiance presets (Matching Reference UI)
  static const List<StandeeBackgroundPreset> _ambiancePresets = [
    StandeeBackgroundPreset(
      id: 'cozy_bistro',
      name: 'Cozy Bistro & Cafe',
      description: 'Warm cafe ambiance with pendant lights & wooden tables',
      imageUrl: 'https://images.unsplash.com/photo-1554118811-1e0d58224f24?w=800&q=80',
    ),
    StandeeBackgroundPreset(
      id: 'fine_dining',
      name: 'Fine Dining Room',
      description: 'Elegant restaurant dining hall with subtle warm lighting',
      imageUrl: 'https://images.unsplash.com/photo-1517248135467-4c7edcad34c4?w=800&q=80',
    ),
    StandeeBackgroundPreset(
      id: 'rustic_steakhouse',
      name: 'Rustic Wood Lounge',
      description: 'Warm dark wood & exposed brick steakhouse aesthetic',
      imageUrl: 'https://images.unsplash.com/photo-1550966871-3ed3cdb5ed0c?w=800&q=80',
    ),
    StandeeBackgroundPreset(
      id: 'modern_lounge',
      name: 'Modern Bar & Lounge',
      description: 'Chic contemporary restaurant with ambient glow',
      imageUrl: 'https://images.unsplash.com/photo-1559339352-11d035aa65de?w=800&q=80',
    ),
    StandeeBackgroundPreset(
      id: 'trattoria',
      name: 'Italian Trattoria',
      description: 'Authentic pizzeria and trattoria dining room ambiance',
      imageUrl: 'https://images.unsplash.com/photo-1537047902294-62a40c20a6ae?w=800&q=80',
    ),
  ];

  // Palette tokens for Table QR redesign
  static const Color _textDark = Color(0xFF0F172A);
  static const Color _textMuted = Color(0xFF64748B);
  static const Color _blueBrand = Color(0xFF0052FF);
  static const Color _navyBrand = Color(0xFF051C48);

  @override
  void initState() {
    super.initState();
    _initKeys();
    _loadSavedBackground();
  }

  Future<void> _loadSavedBackground() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefStandeeBgKey);
      if (saved != null && saved.isNotEmpty && mounted) {
        setState(() => _customStandeeBg = saved);
      }
    } catch (e) {
      debugPrint('[TableQrDownloadScreen] Failed to load saved background: $e');
    }
  }

  Future<void> _updateStandeeBackground(String? pathOrUrl) async {
    setState(() => _customStandeeBg = pathOrUrl);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (pathOrUrl == null || pathOrUrl.isEmpty) {
        await prefs.remove(_prefStandeeBgKey);
      } else {
        await prefs.setString(_prefStandeeBgKey, pathOrUrl);
      }
    } catch (e) {
      debugPrint('[TableQrDownloadScreen] Failed to save background: $e');
    }
  }

  RestaurantModel? get _restaurant => _db.restaurant;

  String get _restaurantName {
    final restName = _restaurant?.name.trim() ?? '';
    if (restName.isNotEmpty) return restName;
    final compName = _db.currentUser?.companyName?.trim() ?? '';
    if (compName.isNotEmpty) return compName;
    final userName = _db.currentUser?.name.trim() ?? '';
    if (userName.isNotEmpty) return userName;
    return 'Apna POS';
  }

  /// Max table limit for this business
  int get _maxTableCount {
    final configured = _restaurant?.tableCount ?? 0;
    final maxDbNum = _db.tables.fold<int>(0, (prev, t) => t.tableNumber > prev ? t.tableNumber : prev);
    final count = configured > 0 ? configured : (maxDbNum > 0 ? maxDbNum : _db.tables.length);
    return count > 0 ? count : 20;
  }

  /// All valid tables strictly bounded by _maxTableCount (1 to _maxTableCount)
  List<TableModel> get _allValidTables {
    final total = _maxTableCount;
    final existingMap = {for (final t in _db.tables) t.tableNumber: t};
    final List<TableModel> result = [];
    for (int i = 1; i <= total; i++) {
      if (existingMap.containsKey(i)) {
        result.add(existingMap[i]!);
      } else {
        result.add(TableModel(
          id: 'TBL_AUTO_$i',
          tableNumber: i,
          name: 'Table ${i.toString().padLeft(2, '0')}',
          floor: 'Ground Floor',
          capacity: 4,
          status: TableStatus.free,
          position: i,
        ));
      }
    }
    return result;
  }

  void _initKeys() {
    for (final table in _allValidTables) {
      final keyId = 'table_${table.id}_${table.tableNumber}';
      if (!_cardKeys.containsKey(keyId)) {
        _cardKeys[keyId] = GlobalKey();
      }
    }
  }

  String get _companySlug {
    final slug = _restaurant?.storefrontSlug.trim() ?? '';
    if (slug.isNotEmpty) return slug.toLowerCase();
    final name = _restaurant?.name.trim() ?? 'store';
    return name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  }

  String _formatTableCode(int tableNum) {
    return 'T${tableNum.toString().padLeft(2, '0')}';
  }

  String _buildTableDirectUrl(int tableNum) {
    return buildPublicStorefrontUri(
      _companySlug,
      restaurantCode: _restaurantCode,
      tableCode: _formatTableCode(tableNum),
    ).toString();
  }

  List<String> get _floors {
    final list = _allValidTables.map((t) => t.floor.trim()).where((f) => f.isNotEmpty).toSet().toList();
    list.sort();
    return ['All', ...list];
  }

  List<TableModel> get _filteredTables {
    var list = _allValidTables;
    if (_selectedFloor != 'All') {
      list = list.where((t) => t.floor.trim() == _selectedFloor).toList();
    }
    if (_searchQuery.trim().isNotEmpty) {
      final q = _searchQuery.trim().toLowerCase();
      list = list.where((t) {
        final tNumStr = t.tableNumber.toString();
        final tName = t.name.toLowerCase();
        final code = _formatTableCode(t.tableNumber).toLowerCase();
        return tNumStr.contains(q) || tName.contains(q) || code.contains(q);
      }).toList();
    }
    return list;
  }

  StandThemeConfig _getThemeConfig(TableStandTheme theme) {
    switch (theme) {
      case TableStandTheme.oceanSapphire:
        return const StandThemeConfig(
          label: 'Ocean Sapphire Blue',
          shortLabel: 'Ocean Sapphire',
          subtitle: 'Cobalt deep ocean with bright cyan highlights',
          backgroundGradient: [Color(0xFF062552), Color(0xFF0A3A75), Color(0xFF072D5E)],
          buttonGradient: [Color(0xFF0057FF), Color(0xFF1D61E7)],
          qrEyeColor: Color(0xFF0B2545),
          qrDataColor: Color(0xFF134074),
          accentPillBg: Color(0xFFEFF6FF),
          accentPillText: Color(0xFF1D4ED8),
        );
      case TableStandTheme.midnightCharcoal:
        return const StandThemeConfig(
          label: 'Midnight Onyx & Slate',
          shortLabel: 'Midnight Onyx',
          subtitle: 'Deep charcoal slate with electric cyan accents',
          backgroundGradient: [Color(0xFF181B20), Color(0xFF23272F)],
          buttonGradient: [Color(0xFF0284C7), Color(0xFF06B6D4)],
          qrEyeColor: Color(0xFF0F172A),
          qrDataColor: Color(0xFF1E293B),
          accentPillBg: Color(0xFFE0F2FE),
          accentPillText: Color(0xFF0284C7),
        );
      case TableStandTheme.goldenAmber:
        return const StandThemeConfig(
          label: 'Golden Amber & Honey',
          shortLabel: 'Golden Amber',
          subtitle: 'Rich warm sunburst amber and gold',
          backgroundGradient: [Color(0xFFD97706), Color(0xFFF59E0B)],
          buttonGradient: [Color(0xFFD97706), Color(0xFFF59E0B)],
          qrEyeColor: Color(0xFF78350F),
          qrDataColor: Color(0xFF451A03),
          accentPillBg: Color(0xFFFFFBEB),
          accentPillText: Color(0xFFB45309),
        );
      case TableStandTheme.royalEmerald:
        return const StandThemeConfig(
          label: 'Royal Emerald Green',
          shortLabel: 'Royal Emerald',
          subtitle: 'Deep forest emerald with fresh mint accents',
          backgroundGradient: [Color(0xFF064E3B), Color(0xFF047857)],
          buttonGradient: [Color(0xFF059669), Color(0xFF10B981)],
          qrEyeColor: Color(0xFF064E3B),
          qrDataColor: Color(0xFF064E3B),
          accentPillBg: Color(0xFFECFDF5),
          accentPillText: Color(0xFF047857),
        );
      case TableStandTheme.crimsonRuby:
        return const StandThemeConfig(
          label: 'Crimson Ruby Wine',
          shortLabel: 'Crimson Ruby',
          subtitle: 'Luxurious ruby wine with warm gold accents',
          backgroundGradient: [Color(0xFF881337), Color(0xFFBE123C)],
          buttonGradient: [Color(0xFFBE123C), Color(0xFFF43F5E)],
          qrEyeColor: Color(0xFF881337),
          qrDataColor: Color(0xFF4C0519),
          accentPillBg: Color(0xFFFFF1F2),
          accentPillText: Color(0xFFBE123C),
        );
    }
  }

  /// Authoritative dynamic logo resolution across all database fallbacks
  String _resolveEffectiveLogo() {
    final compLogo = _db.companyLogoPath?.trim();
    final restLogo = _db.restaurant?.logoUrl?.trim();
    final userLogo = _db.currentUser?.profilePhotoPath?.trim();
    final ownerLogo = _db.cachedOwnerUser?.profilePhotoPath?.trim();

    if (compLogo != null && compLogo.isNotEmpty && compLogo != 'assets/images/logo.png' && compLogo != 'none') {
      return compLogo;
    }
    if (restLogo != null && restLogo.isNotEmpty && restLogo != 'assets/images/logo.png' && restLogo != 'none') {
      return restLogo;
    }
    if (userLogo != null && userLogo.isNotEmpty && userLogo != 'assets/images/logo.png' && userLogo != 'none') {
      return userLogo;
    }
    if (ownerLogo != null && ownerLogo.isNotEmpty && ownerLogo != 'assets/images/logo.png' && ownerLogo != 'none') {
      return ownerLogo;
    }
    return '';
  }

  /// Profile logo resolver with dynamic database sources, Base64, network URL,
  /// local file, assets, and monogram fallback
  Widget _buildProfileLogoWidget({
    required double size,
    required Color borderColor,
    double borderWidth = 2.0,
    bool isCircular = true,
  }) {
    final effectiveLogo = _resolveEffectiveLogo();
    final displayName = _restaurantName;
    final initial = displayName.trim().isNotEmpty ? displayName.trim()[0].toUpperCase() : 'P';

    Widget buildInitialFallback() {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: isCircular ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: isCircular ? null : BorderRadius.circular(size * 0.22),
          gradient: const LinearGradient(
            colors: [Color(0xFF0052FF), Color(0xFF051C48)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          initial,
          style: TextStyle(
            fontSize: size * 0.44,
            fontWeight: FontWeight.w900,
            color: Colors.white,
          ),
        ),
      );
    }

    Widget imageContent;

    if (effectiveLogo.isEmpty) {
      imageContent = buildInitialFallback();
    } else {
      final trimmed = effectiveLogo;

      // 1. Base64 / Data URI image
      if (trimmed.startsWith('data:image') ||
          trimmed.startsWith('data:') ||
          (trimmed.length > 80 && !trimmed.startsWith('/') && !trimmed.startsWith('assets') && !trimmed.startsWith('http'))) {
        try {
          Uint8List? bytes = _base64Cache[trimmed];
          if (bytes == null) {
            final commaIdx = trimmed.indexOf(',');
            final clean = commaIdx != -1 ? trimmed.substring(commaIdx + 1) : trimmed;
            bytes = base64Decode(clean.replaceAll('\n', '').replaceAll('\r', '').trim());
            _base64Cache[trimmed] = bytes;
          }
          imageContent = Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (context, error, stackTrace) => buildInitialFallback(),
          );
        } catch (_) {
          imageContent = buildInitialFallback();
        }
      } else if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
        // 2. HTTP / HTTPS Network image
        final resolvedUrl = ApiEndpoints.resolveMediaUrl(trimmed);
        imageContent = Image.network(
          resolvedUrl.isNotEmpty ? resolvedUrl : trimmed,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (context, error, stackTrace) => buildInitialFallback(),
        );
      } else if (trimmed.startsWith('assets/')) {
        // 3. Asset Image
        imageContent = Image.asset(
          trimmed,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (context, error, stackTrace) => buildInitialFallback(),
        );
      } else {
        // 4. File on disk / Relative path resolved via ApiEndpoints
        if (!kIsWeb) {
          try {
            final f = File(trimmed);
            if (f.existsSync()) {
              imageContent = Image.file(
                f,
                width: size,
                height: size,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                errorBuilder: (context, error, stackTrace) => buildInitialFallback(),
              );
            } else {
              final resolved = ApiEndpoints.resolveMediaUrl(trimmed);
              if (resolved.startsWith('http://') || resolved.startsWith('https://')) {
                imageContent = Image.network(
                  resolved,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (context, error, stackTrace) => buildInitialFallback(),
                );
              } else {
                imageContent = buildInitialFallback();
              }
            }
          } catch (_) {
            imageContent = buildInitialFallback();
          }
        } else {
          final resolved = ApiEndpoints.resolveMediaUrl(trimmed);
          if (resolved.startsWith('http://') || resolved.startsWith('https://')) {
            imageContent = Image.network(
              resolved,
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              errorBuilder: (context, error, stackTrace) => buildInitialFallback(),
            );
          } else {
            imageContent = buildInitialFallback();
          }
        }
      }
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: isCircular ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: isCircular ? null : BorderRadius.circular(size * 0.22),
        border: borderWidth > 0 ? Border.all(color: borderColor, width: borderWidth) : null,
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: isCircular ? BorderRadius.circular(size) : BorderRadius.circular(size * 0.22),
        child: imageContent,
      ),
    );
  }

  /// Standee background renderer supporting custom image / preset image / gradient fallback
  Widget _buildStandeeBackground(StandThemeConfig cfg) {
    if (_customStandeeBg != null && _customStandeeBg!.trim().isNotEmpty) {
      final bg = _customStandeeBg!.trim();
      Widget img;
      if (bg.startsWith('http://') || bg.startsWith('https://')) {
        img = Image.network(
          bg,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => _buildGradientFallback(cfg),
        );
      } else if (bg.startsWith('data:image') || bg.startsWith('data:')) {
        try {
          final commaIdx = bg.indexOf(',');
          final clean = commaIdx != -1 ? bg.substring(commaIdx + 1) : bg;
          final bytes = base64Decode(clean.replaceAll('\n', '').replaceAll('\r', '').trim());
          img = Image.memory(
            bytes,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => _buildGradientFallback(cfg),
          );
        } catch (_) {
          img = _buildGradientFallback(cfg);
        }
      } else if (bg.startsWith('assets/')) {
        img = Image.asset(
          bg,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => _buildGradientFallback(cfg),
        );
      } else if (!kIsWeb) {
        final f = File(bg);
        if (f.existsSync()) {
          img = Image.file(
            f,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => _buildGradientFallback(cfg),
          );
        } else {
          img = _buildGradientFallback(cfg);
        }
      } else {
        img = _buildGradientFallback(cfg);
      }

      return SizedBox.expand(child: img);
    }

    return _buildGradientFallback(cfg);
  }

  Widget _buildGradientFallback(StandThemeConfig cfg) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: cfg.backgroundGradient,
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
    );
  }

  Future<Uint8List?> _captureWidgetImage(GlobalKey key) async {
    try {
      final boundary = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } catch (e) {
      debugPrint('[TableQrDownloadScreen] Error capturing card: $e');
      return null;
    }
  }

  Future<void> _downloadTableQrImage(TableModel table) async {
    final keyId = 'table_${table.id}_${table.tableNumber}';
    final key = _cardKeys[keyId];
    if (key == null) return;

    try {
      final bytes = await _captureWidgetImage(key);
      if (bytes == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Failed to generate image. Please try again.')),
          );
        }
        return;
      }

      final tCode = _formatTableCode(table.tableNumber);
      final directUrl = _buildTableDirectUrl(table.tableNumber);
      final fileName = 'Table_${tCode}_Standee_QR.png';

      if (!kIsWeb) {
        final dir = await getApplicationDocumentsDirectory();
        final file = File('${dir.path}/$fileName');
        await file.writeAsBytes(bytes);

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Saved $fileName to device storage',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              backgroundColor: const Color(0xFF10B981),
              behavior: SnackBarBehavior.floating,
              action: SnackBarAction(
                label: 'Share',
                textColor: Colors.white,
                onPressed: () => StorefrontShareHelper.shareBytesWithText(
                  bytes: bytes,
                  fileName: fileName,
                  text:
                      'Scan to order at $_restaurantName - ${table.name} ($tCode):\n👉 $directUrl',
                  subject: '$_restaurantName - ${table.name} ($tCode)',
                ),
              ),
            ),
          );
        }
      } else {
        await StorefrontShareHelper.shareBytesWithText(
          bytes: bytes,
          fileName: fileName,
          text:
              'Table $tCode QR Standee - $_restaurantName\n👉 $directUrl',
          subject: '$_restaurantName - Table $tCode QR',
        );
      }
    } catch (e) {
      debugPrint('[TableQrDownloadScreen] Download error: $e');
    }
  }

  Future<void> _shareTableQr(TableModel table) async {
    final keyId = 'table_${table.id}_${table.tableNumber}';
    final key = _cardKeys[keyId];
    final directUrl = _buildTableDirectUrl(table.tableNumber);
    final tCode = _formatTableCode(table.tableNumber);

    try {
      await StorefrontShareHelper.shareQrCodeWithLink(
        boundaryKey: key,
        restaurantName: _restaurantName,
        storeUrl: directUrl,
        slug: '${_companySlug}_$tCode',
        eyeColor: _blueBrand,
        customText:
            '🍽️ $_restaurantName - ${table.name} ($tCode)\nScan our table QR to view our digital menu and order directly from your table:\n👉 $directUrl',
        customSubject: '$_restaurantName - ${table.name} ($tCode)',
      );
    } catch (e) {
      debugPrint('[TableQrDownloadScreen] Share error: $e');
    }
  }

  Future<void> _downloadAllTableQrs() async {
    if (_isDownloadingAll) return;
    setState(() => _isDownloadingAll = true);

    try {
      int successCount = 0;
      final List<XFile> filesToShare = [];
      final storefrontLink = buildPublicStorefrontUri(
        _companySlug,
        restaurantCode: _restaurantCode,
      ).toString();

      for (final table in _filteredTables) {
        final keyId = 'table_${table.id}_${table.tableNumber}';
        final key = _cardKeys[keyId];
        if (key != null) {
          final bytes = await _captureWidgetImage(key);
          if (bytes != null) {
            final tCode = _formatTableCode(table.tableNumber);
            final fileName = 'Table_${tCode}_Standee.png';
            if (!kIsWeb) {
              final dir = await getApplicationDocumentsDirectory();
              final file = File('${dir.path}/$fileName');
              await file.writeAsBytes(bytes);
              filesToShare.add(XFile(file.path));
            } else {
              filesToShare.add(
                XFile.fromData(bytes, name: fileName, mimeType: 'image/png'),
              );
            }
            successCount++;
          }
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.download_done_rounded, color: Colors.white),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Downloaded $successCount Table QR standees successfully!',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            backgroundColor: _blueBrand,
            behavior: SnackBarBehavior.floating,
            action: filesToShare.isNotEmpty
                ? SnackBarAction(
                    label: 'Share All',
                    textColor: Colors.white,
                    onPressed: () => SharePlus.instance.share(ShareParams(
                      files: filesToShare,
                      text:
                          'All Table QR Stands - $_restaurantName\n👉 $storefrontLink',
                    )),
                  )
                : null,
          ),
        );
      }
    } catch (e) {
      debugPrint('[TableQrDownloadScreen] Error downloading all: $e');
    } finally {
      if (mounted) {
        setState(() => _isDownloadingAll = false);
      }
    }
  }

  void _copyToClipboard(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied $label to clipboard'),
        backgroundColor: _navyBrand,
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _openStorefrontPreview(TableModel table) {
    final tCode = _formatTableCode(table.tableNumber);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CustomerStorefrontScreen(
          slug: _companySlug,
          tableCode: tCode,
          restaurantCode: _restaurantCode,
          isPreviewMode: true,
        ),
      ),
    );
  }

  void _showEditTableCountDialog() {
    final ctrl = TextEditingController(text: _maxTableCount.toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Row(
          children: [
            Icon(Icons.table_restaurant_rounded, color: _blueBrand),
            SizedBox(width: 10),
            Text('Configure Active Tables', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _textDark)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter the total number of dining tables available at your outlet. Only tables up to this count will be generated and accessible by customers.',
              style: TextStyle(fontSize: 13, color: _textMuted),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'Total Tables',
                hintText: 'e.g. 20',
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFFCBD5E1))),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFFCBD5E1))),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: _blueBrand, width: 2)),
                prefixIcon: const Icon(Icons.pin_rounded, color: _blueBrand),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: _textMuted, fontWeight: FontWeight.w600)),
          ),
          ElevatedButton(
            onPressed: () async {
              final newCount = int.tryParse(ctrl.text.trim()) ?? 0;
              if (newCount > 0 && newCount <= 200) {
                Navigator.pop(ctx);
                await _db.syncTableCount(newCount);
                if (mounted) {
                  setState(() {
                    _cardKeys.clear();
                    _initKeys();
                  });
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Updated to $newCount tables successfully.'),
                      backgroundColor: const Color(0xFF10B981),
                    ),
                  );
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: _blueBrand,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
            child: const Text('Save Count', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  /// Theme Selector Modal (100% visible text, high-contrast swatches)
  void _showThemeSelectorModal() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.75,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4.5,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.palette_rounded, color: _blueBrand, size: 22),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Choose Theme Color',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: _textDark),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Select accent & gradient for table standees',
                            style: TextStyle(fontSize: 12, color: _textMuted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: _textMuted),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: ListView.separated(
                    itemCount: TableStandTheme.values.length,
                    separatorBuilder: (context, index) => const SizedBox(height: 10),
                    itemBuilder: (ctx, idx) {
                      final t = TableStandTheme.values[idx];
                      final cfg = _getThemeConfig(t);
                      final isSelected = _currentTheme == t;

                      return InkWell(
                        onTap: () {
                          setState(() => _currentTheme = t);
                          Navigator.pop(ctx);
                        },
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isSelected ? const Color(0xFFEFF6FF) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isSelected ? _blueBrand : const Color(0xFFE2E8F0),
                              width: isSelected ? 2.0 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  gradient: LinearGradient(colors: cfg.backgroundGradient),
                                  boxShadow: [
                                    BoxShadow(
                                      color: cfg.backgroundGradient.first.withValues(alpha: 0.35),
                                      blurRadius: 6,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      cfg.label,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: isSelected ? _blueBrand : _textDark,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      cfg.subtitle,
                                      style: const TextStyle(fontSize: 11.5, color: _textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              if (isSelected)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: _blueBrand,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Text(
                                    'Active',
                                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Bottom Sheet to customize Standee Background Image across ALL Table QRs
  void _showBackgroundSelectorModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.85,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top drag handle
                Center(
                  child: Container(
                    width: 44,
                    height: 4.5,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Title and Close Button
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.wallpaper_rounded, color: _blueBrand, size: 22),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Standee Background Image',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              color: _textDark,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Changes background across all table standees',
                            style: TextStyle(fontSize: 12, color: _textMuted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: _textMuted),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Device Gallery / Camera & Reset Buttons (Always solid and clearly visible)
                Row(
                  children: [
                    // Upload from Device
                    Expanded(
                      flex: 3,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          try {
                            final picker = ImagePicker();
                            final XFile? picked = await picker.pickImage(
                              source: ImageSource.gallery,
                              maxWidth: 1200,
                              maxHeight: 1600,
                              imageQuality: 88,
                            );
                            if (picked != null) {
                              await _updateStandeeBackground(picked.path);
                              if (ctx.mounted) Navigator.pop(ctx);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Custom background applied to all table standees!'),
                                    backgroundColor: Color(0xFF10B981),
                                  ),
                                );
                              }
                            }
                          } catch (e) {
                            debugPrint('[TableQrDownloadScreen] Pick image error: $e');
                          }
                        },
                        icon: const Icon(Icons.add_photo_alternate_rounded, size: 16),
                        label: const Text('Pick from Gallery', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _navyBrand,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Reset / Clear to Theme Gradient (Always clearly visible with high contrast)
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          await _updateStandeeBackground(null);
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Switched to Theme Gradient!'),
                                backgroundColor: _navyBrand,
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.palette_outlined, size: 16, color: Color(0xFF0F172A)),
                        label: const Text(
                          'Theme Color',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: Color(0xFF0F172A)),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFE2E8F0),
                          foregroundColor: const Color(0xFF0F172A),
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                const Text(
                  'OR CHOOSE CURATED RESTAURANT AMBIANCE',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: _textMuted,
                  ),
                ),
                const SizedBox(height: 12),

                // Curated Presets Grid
                Expanded(
                  child: ListView.separated(
                    itemCount: _ambiancePresets.length,
                    separatorBuilder: (context, index) => const SizedBox(height: 10),
                    itemBuilder: (ctx, idx) {
                      final preset = _ambiancePresets[idx];
                      final isSelected = _customStandeeBg == preset.imageUrl;

                      return InkWell(
                        onTap: () async {
                          await _updateStandeeBackground(preset.imageUrl);
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Applied "${preset.name}" background to all standees!'),
                                backgroundColor: const Color(0xFF10B981),
                              ),
                            );
                          }
                        },
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isSelected ? const Color(0xFFEFF6FF) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isSelected ? _blueBrand : const Color(0xFFE2E8F0),
                              width: isSelected ? 2.0 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              // Preset Thumbnail
                              ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: SizedBox(
                                  width: 64,
                                  height: 64,
                                  child: Image.network(
                                    preset.imageUrl,
                                    fit: BoxFit.cover,
                                    errorBuilder: (context, error, stackTrace) => Container(
                                      color: const Color(0xFF0F172A),
                                      child: const Icon(Icons.restaurant_rounded, color: Colors.white, size: 24),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),

                              // Info
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            preset.name,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w800,
                                              color: isSelected ? _blueBrand : _textDark,
                                            ),
                                          ),
                                        ),
                                        if (isSelected)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: _blueBrand,
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(Icons.check_rounded, color: Colors.white, size: 12),
                                                SizedBox(width: 3),
                                                Text(
                                                  'Active',
                                                  style: TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      preset.description,
                                      style: const TextStyle(fontSize: 11.5, color: _textMuted),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _initKeys();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Color(0xFFF6F9FF),
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Color(0xFFECF1FC),
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F6FD),
        body: Container(
          key: const ValueKey('table_qr_curved_sheet'),
          width: double.infinity,
          height: double.infinity,
          clipBehavior: Clip.antiAlias,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFFF6F9FF),
                Color(0xFFEEF3FD),
                Color(0xFFECF1FC),
              ],
            ),
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(32),
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildPinnedScenicHeader(),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 980),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildSearchAndDownloadRow(),
                            const SizedBox(height: 11),
                            _buildNeumorphicFilterAndThemeBar(),
                            const SizedBox(height: 16),
                            if (_filteredTables.isEmpty)
                              _buildEmptyState()
                            else
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final width = constraints.maxWidth;
                                  final crossAxisCount =
                                      width > 1000 ? 3 : (width > 640 ? 2 : 1);
                                  final itemWidth =
                                      (width - ((crossAxisCount - 1) * 16)) /
                                          crossAxisCount;

                                  return Wrap(
                                    spacing: 16,
                                    runSpacing: 24,
                                    children: _filteredTables.map((table) {
                                      return SizedBox(
                                        width: itemWidth,
                                        child: _buildDesignerTableCard(table),
                                      );
                                    }).toList(),
                                  );
                                },
                              ),
                            const SizedBox(height: 24),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPinnedScenicHeader() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFF6F9FF),
            Color(0xFFF1F5FE),
          ],
        ),
      ),
      clipBehavior: Clip.hardEdge,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              const Positioned(
                left: -16,
                right: -16,
                top: -6,
                height: 100,
                child: CustomPaint(painter: _HeaderSceneWavePainter()),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: _buildStandeeSubHeaderBar()),
                  const SizedBox(width: 8),
                  SizedBox(
                    key: const ValueKey('table_qr_header_art_box'),
                    width: 122,
                    height: 90,
                    child: Image.asset(
                      'assets/images/table_qr_cafe_cluster.png',
                      fit: BoxFit.contain,
                      alignment: Alignment.bottomRight,
                      filterQuality: FilterQuality.high,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchAndDownloadRow() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Container(
            key: const ValueKey('table_qr_search_field_box'),
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: const Color(0xFFE5ECF7),
                width: 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: TextField(
              onChanged: (v) => setState(() => _searchQuery = v),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: _textDark,
              ),
              decoration: InputDecoration(
                hintText: 'Search table (01, T5)...',
                hintStyle: const TextStyle(
                  fontSize: 12.2,
                  color: _textMuted,
                  fontWeight: FontWeight.w500,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: _textDark,
                ),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(
                          Icons.clear_rounded,
                          size: 16,
                          color: _textMuted,
                        ),
                        onPressed: () => setState(() => _searchQuery = ''),
                      )
                    : null,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        InkWell(
          key: const ValueKey('table_qr_download_all_btn'),
          onTap: _isDownloadingAll ? null : _downloadAllTableQrs,
          borderRadius: BorderRadius.circular(22),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1D6BFF), Color(0xFF0B4CE6)],
              ),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0057FF).withValues(alpha: 0.28),
                  offset: const Offset(0, 4),
                  blurRadius: 10,
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_isDownloadingAll)
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                else
                  const Icon(
                    Icons.file_download_outlined,
                    size: 17,
                    color: Colors.white,
                  ),
                const SizedBox(width: 5),
                Text(
                  _isDownloadingAll ? 'Saving...' : 'Download All',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStandeeSubHeaderBar() {
    return Row(
      children: [
        InkWell(
          onTap: () => Navigator.pop(context),
          borderRadius: BorderRadius.circular(20),
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFE6ECF7)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: const Icon(
              Icons.arrow_back_rounded,
              color: _textDark,
              size: 19,
            ),
          ),
        ),
        const SizedBox(width: 12),
        const Expanded(
          child: Text(
            'Table QR',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: _textDark,
              letterSpacing: -0.35,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  /// Filter, Standee Controls & Floor Selector matching the mockup pills cleanly
  Widget _buildNeumorphicFilterAndThemeBar() {
    final activeThemeConfig = _getThemeConfig(_currentTheme);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Two Equal Standee Customization Pill Buttons
        Row(
          children: [
            Expanded(
              child: InkWell(
                key: const ValueKey('table_qr_standee_bg_btn'),
                onTap: _showBackgroundSelectorModal,
                borderRadius: BorderRadius.circular(21),
                child: Container(
                  height: 41,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: _customStandeeBg != null
                        ? const Color(0xFF0F2B48)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(21),
                    border: Border.all(
                      color: _customStandeeBg != null
                          ? Colors.transparent
                          : const Color(0xFFE5ECF7),
                      width: 1.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.image_outlined,
                        size: 16.5,
                        color: _customStandeeBg != null
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFF1D6BFF),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _customStandeeBg != null
                                ? 'Custom Background'
                                : 'Standee Background',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 12.2,
                              fontWeight: FontWeight.w700,
                              color: _customStandeeBg != null
                                  ? Colors.white
                                  : _textDark,
                            ),
                          ),
                        ),
                      ),
                      if (_customStandeeBg != null) ...[
                        const SizedBox(width: 4),
                        GestureDetector(
                          onTap: () => _updateStandeeBackground(null),
                          child: const Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: InkWell(
                key: const ValueKey('table_qr_theme_btn'),
                onTap: _showThemeSelectorModal,
                borderRadius: BorderRadius.circular(21),
                child: Container(
                  height: 41,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(21),
                    border: Border.all(
                      color: const Color(0xFFE5ECF7),
                      width: 1.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: activeThemeConfig.buttonGradient,
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            activeThemeConfig.shortLabel,
                            maxLines: 1,
                            style: const TextStyle(
                              fontSize: 12.2,
                              fontWeight: FontWeight.w700,
                              color: _textDark,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 3),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: Color(0xFF475569),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 11),

        // 2. Floor Filter Pills Row
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: _floors.map((floor) {
              final isAll = floor == 'All';
              final isSelected = _selectedFloor == floor;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: () => setState(() => _selectedFloor = floor),
                  onLongPress: isAll ? _showEditTableCountDialog : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    height: 37,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      gradient: isSelected
                          ? const LinearGradient(
                              colors: [Color(0xFF1D6BFF), Color(0xFF0B4CE6)],
                            )
                          : null,
                      color: isSelected ? null : Colors.white,
                      borderRadius: BorderRadius.circular(19),
                      border: Border.all(
                        color: isSelected
                            ? Colors.transparent
                            : const Color(0xFFE5ECF7),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: isSelected
                              ? _blueBrand.withValues(alpha: 0.28)
                              : const Color(0xFF0F172A).withValues(alpha: 0.045),
                          offset: const Offset(0, 3),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isAll ? Icons.layers_rounded : Icons.apartment_rounded,
                          size: 15,
                          color:
                              isSelected ? Colors.white : const Color(0xFF334155),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isAll ? 'All Tables ($_maxTableCount)' : floor,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight:
                                isSelected ? FontWeight.w800 : FontWeight.w700,
                            color: isSelected ? Colors.white : _textDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  /// Designer Table Card + Equal Action Buttons matching the reference image
  Widget _buildDesignerTableCard(TableModel table) {
    final keyId = 'table_${table.id}_${table.tableNumber}';
    final cardKey = _cardKeys.putIfAbsent(keyId, () => GlobalKey());
    final directUrl = _buildTableDirectUrl(table.tableNumber);
    final tCode = _formatTableCode(table.tableNumber);
    final cfg = _getThemeConfig(_currentTheme);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. DESIGNER STAND CARD
        RepaintBoundary(
          key: cardKey,
          child: _buildDesignerStandWidget(table, tCode, directUrl, cfg),
        ),

        const SizedBox(height: 14),

        // 2. PRIMARY ACTION: DOWNLOAD QR
        Container(
          key: ValueKey('table_qr_download_btn_${table.tableNumber}'),
          height: 46,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: cfg.buttonGradient,
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            borderRadius: BorderRadius.circular(23),
            boxShadow: [
              BoxShadow(
                color: cfg.buttonGradient.first.withValues(alpha: 0.30),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(23),
              onTap: () => _downloadTableQrImage(table),
              child: const Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.download_rounded, color: Colors.white, size: 18),
                    SizedBox(width: 7),
                    Text(
                      'Download QR',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        const SizedBox(height: 10),

        // 3. TWO EQUAL SECONDARY CONTROLS (Share & Preview; long-press Share copies direct link)
        Row(
          children: [
            Expanded(
              child: Container(
                key: ValueKey('table_qr_share_btn_${table.tableNumber}'),
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(21),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(21),
                    onTap: () => _shareTableQr(table),
                    onLongPress: () => _copyToClipboard(directUrl, 'Table $tCode QR Link'),
                    child: const Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.share_rounded, size: 16, color: _navyBrand),
                          SizedBox(width: 6),
                          Text(
                            'Share',
                            style: TextStyle(
                              fontSize: 12.8,
                              fontWeight: FontWeight.w700,
                              color: _navyBrand,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                key: ValueKey('table_qr_preview_btn_${table.tableNumber}'),
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(21),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(21),
                    onTap: () => _openStorefrontPreview(table),
                    child: const Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.visibility_rounded, size: 16, color: Color(0xFF0D9488)),
                          SizedBox(width: 6),
                          Text(
                            'Preview',
                            style: TextStyle(
                              fontSize: 12.8,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0D9488),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Designer Standee Widget matching the reference image details
  Widget _buildDesignerStandWidget(
    TableModel table,
    String tCode,
    String directUrl,
    StandThemeConfig cfg,
  ) {
    final tableNumClean = table.tableNumber.toString().padLeft(2, '0');

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF051C48).withValues(alpha: 0.22),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // 1. Standee Background: Curated Image or Theme Gradient
            Positioned.fill(
              child: _buildStandeeBackground(cfg),
            ),

            // 2. Subtle geometric wave facets on gradient standee OR dark contrast scrim over photos
            if (_customStandeeBg == null)
              const Positioned.fill(
                child: CustomPaint(painter: _StandeeFacetPainter()),
              )
            else
              Positioned.fill(
                child: Container(
                  color: Colors.black.withValues(alpha: 0.42),
                ),
              ),

            // 3. Foreground Standee Content
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Top Capsule Badge: [storefront icon] TABLE 01
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.22),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.table_restaurant_rounded,
                          size: 15,
                          color: Color(0xFF0F172A),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'TABLE $tableNumClean',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.8,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // Circular Emblem with crisp white border ring
                  Container(
                    width: 62,
                    height: 62,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2.2),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.30),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: ClipOval(
                      child: _buildProfileLogoWidget(
                        size: 58,
                        borderColor: Colors.transparent,
                        borderWidth: 0,
                        isCircular: true,
                      ),
                    ),
                  ),

                  const SizedBox(height: 10),

                  // Restaurant Name
                  Text(
                    _restaurantName,
                    style: const TextStyle(
                      fontSize: 18.5,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: 0.2,
                      shadows: [
                        Shadow(color: Colors.black45, blurRadius: 6, offset: Offset(0, 1.5)),
                      ],
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),

                  const SizedBox(height: 8),

                  // Cutlery Divider Row: ──────── 🍴 ────────
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(
                      children: [
                        Expanded(
                          child: Container(
                            height: 1,
                            color: Colors.white.withValues(alpha: 0.30),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Icon(
                            Icons.restaurant_rounded,
                            size: 14,
                            color: Colors.white.withValues(alpha: 0.90),
                          ),
                        ),
                        Expanded(
                          child: Container(
                            height: 1,
                            color: Colors.white.withValues(alpha: 0.30),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // Pure White Card Holding Sharp QR Code
                  Center(
                    child: Container(
                      width: 196,
                      height: 196,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.25),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          QrImageView(
                            data: directUrl,
                            version: QrVersions.auto,
                            size: 168,
                            padding: EdgeInsets.zero,
                            gapless: true,
                            errorCorrectionLevel: QrErrorCorrectLevel.H,
                            eyeStyle: QrEyeStyle(
                              eyeShape: QrEyeShape.square,
                              color: cfg.qrEyeColor,
                            ),
                            dataModuleStyle: QrDataModuleStyle(
                              dataModuleShape: QrDataModuleShape.square,
                              color: cfg.qrDataColor,
                            ),
                          ),
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.22),
                                  blurRadius: 4,
                                  offset: const Offset(0, 1),
                                ),
                              ],
                            ),
                            padding: const EdgeInsets.all(2.5),
                            child: _buildProfileLogoWidget(
                              size: 33,
                              borderColor: cfg.qrEyeColor,
                              borderWidth: 1.2,
                              isCircular: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 18),

                  // [ SCAN FOR MENU ] with crisp viewfinder brackets
                  CustomPaint(
                    painter: const _ScanBracketPainter(),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                      child: Text(
                        'SCAN FOR MENU',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.6,
                          color: Colors.white,
                          shadows: [
                            Shadow(color: Colors.black45, blurRadius: 4, offset: Offset(0, 1)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      padding: const EdgeInsets.all(40),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: const Column(
        children: [
          Icon(Icons.table_restaurant_outlined, size: 48, color: _textMuted),
          SizedBox(height: 14),
          Text(
            'No Tables Found',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _textDark),
          ),
          SizedBox(height: 6),
          Text(
            'Try adjusting your search query or floor filter.',
            style: TextStyle(fontSize: 13, color: _textMuted),
          ),
        ],
      ),
    );
  }
}

class _HeaderSceneWavePainter extends CustomPainter {
  const _HeaderSceneWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final wavePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFFE3ECFC),
          Color(0x99E9F0FC),
          Color(0x00EEF3FD),
        ],
        stops: [0.0, 0.55, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final p = Path()
      ..moveTo(0, size.height * 0.72)
      ..cubicTo(
        size.width * 0.25,
        size.height * 0.82,
        size.width * 0.45,
        size.height * 0.30,
        size.width,
        size.height * 0.22,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(p, wavePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _StandeeFacetPainter extends CustomPainter {
  const _StandeeFacetPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Top-right glossy bright blue curved corner wave matching UI mockup
    final topRightRect = Rect.fromLTWH(
      size.width * 0.48,
      0,
      size.width * 0.52,
      size.height * 0.34,
    );
    final topRightPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [
          const Color(0xFF60A5FA).withValues(alpha: 0.55),
          const Color(0xFF2563EB).withValues(alpha: 0.25),
          Colors.transparent,
        ],
      ).createShader(topRightRect);

    final topWave = Path()
      ..moveTo(size.width * 0.56, 0)
      ..cubicTo(
        size.width * 0.72,
        size.height * 0.14,
        size.width * 0.80,
        size.height * 0.24,
        size.width,
        size.height * 0.26,
      )
      ..lineTo(size.width, 0)
      ..close();
    canvas.drawPath(topWave, topRightPaint);

    // 2. Subtle etched cloche food dome + steam curls on mid-left
    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final domeCenterX = size.width * 0.14;
    final domeBaseY = size.height * 0.34;
    final domeRadius = size.width * 0.085;
    // Tray base
    canvas.drawLine(
      Offset(domeCenterX - domeRadius * 1.15, domeBaseY),
      Offset(domeCenterX + domeRadius * 1.15, domeBaseY),
      linePaint,
    );
    // Cloche arc
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(domeCenterX, domeBaseY),
        width: domeRadius * 2,
        height: domeRadius * 1.8,
      ),
      3.14159,
      3.14159,
      false,
      linePaint,
    );
    // Top knob
    canvas.drawCircle(
      Offset(domeCenterX, domeBaseY - domeRadius * 0.96),
      2.3,
      linePaint,
    );
    // Two delicate steam wisps
    for (final dx in [-5.0, 5.0]) {
      final steam = Path()
        ..moveTo(domeCenterX + dx, domeBaseY - domeRadius * 1.16)
        ..quadraticBezierTo(
          domeCenterX + dx - 3,
          domeBaseY - domeRadius * 1.32,
          domeCenterX + dx + 1,
          domeBaseY - domeRadius * 1.48,
        );
      canvas.drawPath(steam, linePaint);
    }

    // 3. Soft lower-right ambient wave
    final bottomWave = Paint()
      ..color = const Color(0xFF38BDF8).withValues(alpha: 0.08)
      ..style = PaintingStyle.fill;

    final p2 = Path()
      ..moveTo(size.width * 0.15, size.height)
      ..quadraticBezierTo(
        size.width * 0.55,
        size.height * 0.72,
        size.width,
        size.height * 0.58,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(p2, bottomWave);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ScanBracketPainter extends CustomPainter {
  const _ScanBracketPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.75)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    const arm = 7.0;
    const r = 3.0;

    // Top-left & bottom-left bracket '['
    final left = Path()
      ..moveTo(arm, 0)
      ..lineTo(r, 0)
      ..quadraticBezierTo(0, 0, 0, r)
      ..lineTo(0, size.height - r)
      ..quadraticBezierTo(0, size.height, r, size.height)
      ..lineTo(arm, size.height);
    canvas.drawPath(left, paint);

    // Top-right & bottom-right bracket ']'
    final right = Path()
      ..moveTo(size.width - arm, 0)
      ..lineTo(size.width - r, 0)
      ..quadraticBezierTo(size.width, 0, size.width, r)
      ..lineTo(size.width, size.height - r)
      ..quadraticBezierTo(size.width, size.height, size.width - r, size.height)
      ..lineTo(size.width - arm, size.height);
    canvas.drawPath(right, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
