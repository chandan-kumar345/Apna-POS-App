import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/database/database_service.dart';
import '../../../core/models/menu_item_model.dart';
import '../../../core/models/order_model.dart';
import '../../../core/network/api_endpoints.dart';
import '../models/storefront_model.dart';
import '../models/customer_storefront_flow_models.dart';
import '../services/storefront_service.dart';
import '../services/customer_storefront_api_service.dart';
import '../widgets/storefront_product_detail_sheet.dart';
import '../widgets/storefront_menu_view.dart';
import '../widgets/customer_storefront_controls_card.dart';
import '../widgets/online_order_flow_widgets.dart';
import '../widgets/storefront_upi_dialog.dart';
import '../../../core/models/restaurant_model.dart';
import '../../../core/utils/delivery_calculator.dart';
import '../widgets/storefront_checkout_flow_sheet.dart';
import 'table_qr_order_screen.dart';

class CustomerStorefrontScreen extends StatefulWidget {
  final String slug;
  final bool isPreviewMode;
  final bool showOwnerControls;
  final String? tableCode;
  final String? restaurantCode;
  final String? businessCategory;

  const CustomerStorefrontScreen({
    super.key,
    required this.slug,
    this.isPreviewMode = false,
    this.showOwnerControls = false,
    this.tableCode,
    this.restaurantCode,
    this.businessCategory,
  });

  @override
  State<CustomerStorefrontScreen> createState() =>
      _CustomerStorefrontScreenState();
}

class _CustomerStorefrontScreenState extends State<CustomerStorefrontScreen> {
  final StorefrontService _service = StorefrontService();
  final CustomerStorefrontApiService _customerService =
      CustomerStorefrontApiService();
  CustomerProfileModel? _currentCustomer;
  final TextEditingController _searchController = TextEditingController();
  final PageController _bannerController = PageController();
  final FocusNode _searchFocusNode = FocusNode();

  bool _isLoading = true;
  StorefrontData? _data;
  String _selectedCategory = 'All';
  String _searchQuery = '';
  OrderType _orderType = OrderType.delivery;
  String _deliveryAddress = '';
  CustomerAddressModel? _selectedAddressModel;
  String? _loadError;
  int _loadGeneration = 0;
  RestaurantModel? _loadingRestaurant;
  bool _isFavorite = false;
  int _activeBannerIndex = 0;
  Timer? _bannerTimer;
  String? _activeTableCode;
  String? _slugOverride;
  String get _activeSlug => _slugOverride ?? widget.slug;
  bool _isTableValid = true;

  // In-memory cart
  final List<StorefrontCartItem> _cartItems = [];
  static final Map<String, Uint8List> _avatarBytesCache = {};
  bool get _isTableSession =>
      _activeTableCode != null && _activeTableCode!.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _activeTableCode = widget.tableCode;
    if (widget.tableCode != null && widget.tableCode!.trim().isNotEmpty) {
      _orderType = OrderType.dineIn;
    }
    _loadData();
    _startBannerTimer();
  }

  Future<void> _loadCustomerSession({String? restaurantId}) async {
    try {
      final c = await _customerService.getCurrentCustomer(
        restaurantId: restaurantId,
      );
      if (c != null && mounted) {
        setState(() {
          _currentCustomer = c;
          if (c.addresses.isNotEmpty && _deliveryAddress.isEmpty) {
            _deliveryAddress = c.addresses
                .firstWhere(
                  (a) => a.isDefault,
                  orElse: () => c.addresses.first,
                )
                .fullAddress;
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _loadFavoriteState(String restaurantId) async {
    if (restaurantId.trim().isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final fav = prefs.getBool('storefront_fav_$restaurantId') ?? false;
      final savedAddr = prefs.getString('storefront_addr_$restaurantId') ?? '';
      if (mounted) {
        setState(() {
          _isFavorite = fav;
          if (_deliveryAddress.isEmpty && savedAddr.isNotEmpty) {
            _deliveryAddress = savedAddr;
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _toggleFavorite() async {
    final next = !_isFavorite;
    setState(() => _isFavorite = next);
    final restId = _data?.restaurant.id ?? '';
    if (restId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('storefront_fav_$restId', next);
    } catch (_) {}
  }

  @override
  void dispose() {
    _bannerTimer?.cancel();
    _bannerController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _startBannerTimer() {
    _bannerTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_bannerController.hasClients && (_data?.banners.length ?? 0) > 1) {
        final next = (_activeBannerIndex + 1) % _data!.banners.length;
        _bannerController.animateToPage(
          next,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  @override
  void didUpdateWidget(covariant CustomerStorefrontScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slug != widget.slug ||
        oldWidget.tableCode != widget.tableCode ||
        oldWidget.restaurantCode != widget.restaurantCode ||
        oldWidget.isPreviewMode != widget.isPreviewMode) {
      _loadGeneration++;
      _data = null;
      _loadingRestaurant = null;
      _currentCustomer = null;
      _slugOverride = null;
      _activeTableCode = widget.tableCode;
      _cartItems.clear();
      _selectedCategory = 'All';
      _searchController.clear();
      _searchQuery = '';
      _deliveryAddress = '';
      _selectedAddressModel = null;
      _isFavorite = false;
      _orderType = _isTableSession ? OrderType.dineIn : OrderType.delivery;
      _isTableValid = !_isTableSession;
      _activeBannerIndex = 0;
      _loadData();
    }
  }

  String _resolveEffectiveSlug(RestaurantModel? local) {
    final active = _activeSlug.trim();
    if (active.isNotEmpty) return active;
    if (!widget.isPreviewMode) return '';
    if (local != null && local.storefrontSlug.trim().isNotEmpty) {
      return local.storefrontSlug.trim();
    }
    final userBrand = DatabaseService().currentUser?.companyName ??
        DatabaseService().currentUser?.name ??
        '';
    final fromUser = RestaurantModel.slugify(userBrand);
    return fromUser.isNotEmpty ? fromUser : 'preview';
  }

  Future<void> _loadData() async {
    final generation = ++_loadGeneration;
    final local = DatabaseService().restaurant;
    final effectiveSlug = _resolveEffectiveSlug(local);
    final memCached = _service.cachedStorefront(
      effectiveSlug,
      isTableQr: _isTableSession,
    );
    _loadingRestaurant = memCached?.restaurant;
    if (widget.isPreviewMode && local != null) {
      _loadingRestaurant = local;
    } else if (local != null &&
        (effectiveSlug == 'preview' ||
            effectiveSlug.toLowerCase() == local.storefrontSlug.toLowerCase() ||
            effectiveSlug.toLowerCase() ==
                local.name
                    .toLowerCase()
                    .replaceAll(RegExp(r'[^a-z0-9]+'), '-'))) {
      _loadingRestaurant = local;
    }

    if (_data == null && !widget.isPreviewMode && memCached != null && !_isTableSession) {
      setState(() {
        _data = memCached;
        _isLoading = false;
        _loadError = null;
      });
    } else {
      setState(() {
        _isLoading = _data == null;
        _loadError = null;
      });
    }

    // Fire the primary storefront request immediately so cold loads never wait behind snapshot/branding I/O.
    final liveLoadFuture = _service.loadStorefront(
      effectiveSlug,
      tableCode: widget.tableCode ?? _activeTableCode,
      restaurantCode: widget.restaurantCode,
      preview: widget.isPreviewMode,
    );

    if (_data == null && !widget.isPreviewMode && _loadingRestaurant == null) {
      final diskSnapshot = await _service.loadPersistentSnapshot(
        effectiveSlug,
        isTableQr: _isTableSession,
      );
      if (!mounted || generation != _loadGeneration) return;
      if (diskSnapshot != null && _data == null) {
        if (!_isTableSession) {
          setState(() {
            _loadingRestaurant = diskSnapshot.restaurant;
            _data = diskSnapshot;
            _isLoading = false;
          });
        } else {
          setState(() => _loadingRestaurant = diskSnapshot.restaurant);
        }
      } else if (_loadingRestaurant == null && _data == null) {
        unawaited(
          _service
              .loadBranding(effectiveSlug)
              .then((restaurant) {
                if (mounted && generation == _loadGeneration && _data == null) {
                  setState(() => _loadingRestaurant = restaurant);
                }
              })
              .catchError((Object error) {}),
        );
      }
    }
    try {
      final data = await liveLoadFuture;
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _data = data;
        _isLoading = false;
        final table = data.tableInfo;
        _isTableValid = _isTableSession
            ? table?.isValid == true && table!.tableCode.trim().isNotEmpty
            : true;
        if (_isTableSession && _isTableValid && table != null) {
          _activeTableCode = table.tableCode;
          _orderType = OrderType.dineIn;
        } else if (!_isTableSession) {
          final services = data.restaurant.services;
          if (_orderType == OrderType.delivery &&
              !services.contains('Delivery')) {
            _orderType = services.contains('Takeaway')
                ? OrderType.takeaway
                : OrderType.dineIn;
          }
          if (_orderType == OrderType.takeaway &&
              !services.contains('Takeaway')) {
            _orderType = services.contains('Delivery')
                ? OrderType.delivery
                : OrderType.dineIn;
          }
        }
        if (!data.categories.contains(_selectedCategory)) {
          _selectedCategory = 'All';
        }
        if (_activeBannerIndex >= data.banners.length) _activeBannerIndex = 0;
      });
      unawaited(_loadCustomerSession(restaurantId: data.restaurant.id));
      unawaited(_loadFavoriteState(data.restaurant.id));
    } catch (error, stackTrace) {
      debugPrint(
        '[CustomerStorefrontScreen] _loadData failed (slug=$effectiveSlug, preview=${widget.isPreviewMode}): $error\n$stackTrace',
      );
      if (mounted && generation == _loadGeneration && _data == null) {
        setState(() {
          _isLoading = false;
          _loadError = 'We could not load this restaurant. Please try again.';
        });
      }
    }
  }

  void _showSelectValidTableDialog() {
    final total = _data?.tableInfo?.totalTables ?? 0;
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Select Your Dining Table',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 16),
              if (total == 0)
                const Text(
                  'No dining tables are available for this restaurant.',
                ),
              Flexible(
                child: GridView.builder(
                  shrinkWrap: true,
                  itemCount: total,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  itemBuilder: (_, i) => OutlinedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      setState(() {
                        _activeTableCode =
                            'T${(i + 1).toString().padLeft(2, '0')}';
                        _isTableValid = false;
                      });
                      _loadData();
                    },
                    child: Text('T${(i + 1).toString().padLeft(2, '0')}'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<MenuItemModel> get _filteredItems {
    if (_data == null) return [];
    var list = _data!.menuItems;

    // Filter by Category
    if (_selectedCategory != 'All') {
      list = list.where((item) {
        final cat = item.category.trim().toLowerCase();
        final sel = _selectedCategory.trim().toLowerCase();
        return cat == sel || cat.contains(sel) || sel.contains(cat);
      }).toList();
    }

    // Filter by Search Query
    if (_searchQuery.trim().isNotEmpty) {
      final q = _searchQuery.trim().toLowerCase();
      list = list.where((item) {
        return item.name.toLowerCase().contains(q) ||
            item.description.toLowerCase().contains(q) ||
            item.category.toLowerCase().contains(q);
      }).toList();
    }

    return list;
  }

  int get _totalCartCount => _cartItems.fold(0, (sum, i) => sum + i.quantity);
  double get _totalCartAmount =>
      _cartItems.fold(0.0, (sum, i) => sum + i.totalPrice);
  Color get _themeColor => Color(
    _data?.themeColorHex ??
        _loadingRestaurant?.storefrontThemeColor ??
        0xFFE65100,
  );
  Color? get _themeColorEnd =>
      _data?.themeColorEndHex != null ? Color(_data!.themeColorEndHex!) : null;
  bool get _isStoreOnline =>
      (_data?.isOnline ?? false) &&
      (_isTableSession || (_data?.restaurant.services.isNotEmpty ?? false));

  double _calculateDeliveryFee(
    RestaurantModel restaurant,
    double subtotal, {
    CustomerAddressModel? address,
  }) {
    if (_orderType != OrderType.delivery || subtotal <= 0) return 0.0;
    final chosen = address ?? _selectedAddressModel;
    return DeliveryCalculator.calculateQuote(
      restaurant,
      subtotal: subtotal,
      isDeliveryOrder: true,
      customerLat: chosen?.latitude,
      customerLng: chosen?.longitude,
    ).deliveryFee;
  }

  double _calculateTaxAmount(RestaurantModel restaurant, double subtotal) {
    if (subtotal <= 0 || restaurant.billingType == 'Non-GST') return 0.0;
    final rate = restaurant.taxRate;
    if (rate <= 0) return 0.0;
    return subtotal * (rate / 100.0);
  }

  void _openCustomizationModal(MenuItemModel item) {
    const deliveryBlue = Color(0xFF2563EB);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StorefrontProductDetailSheet(
        item: item,
        themeColor: deliveryBlue,
        themeColorEnd: _themeColorEnd,
        isOnline: _isStoreOnline,
        availableAddons: _data?.addOns,
        onAddToCart: (cartItem, {bool openCartImmediately = false}) {
          final incomingAddons = cartItem.selectedAddons
              .where((a) => a.isSelected)
              .map((a) => a.id)
              .toSet();
          setState(() {
            final existingIdx = _cartItems.indexWhere((c) {
              final existingAddons = c.selectedAddons
                  .where((a) => a.isSelected)
                  .map((a) => a.id)
                  .toSet();
              return c.item.id == cartItem.item.id &&
                  c.selectedSize?.id == cartItem.selectedSize?.id &&
                  c.instructions == cartItem.instructions &&
                  existingAddons.length == incomingAddons.length &&
                  existingAddons.containsAll(incomingAddons);
            });
            if (existingIdx >= 0) {
              _cartItems[existingIdx].quantity += cartItem.quantity;
            } else {
              _cartItems.add(cartItem);
            }
          });

          if (openCartImmediately) {
            _openCartModal();
          }
        },
      ),
    );
  }

  void _openCartModal({int initialStep = 3}) {
    if (_data == null) return;
    if (_orderType == OrderType.dineIn && !_isTableValid) {
      _showSelectValidTableDialog();
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StorefrontCheckoutFlowSheet(
        orderType: _orderType,
        restaurant: _data!.restaurant,
        cartItems: _cartItems,
        allMenuItems: _data!.menuItems,
        initialStep: initialStep,
        themeColor: _themeColor,
        themeColorEnd: _themeColorEnd,
        tableCode: (_orderType == OrderType.dineIn && _isTableValid)
            ? _activeTableCode
            : null,
        restaurantCode: widget.restaurantCode,
        onUpdateQuantity: (item, newQty) {
          setState(() {
            if (newQty <= 0) {
              _cartItems.removeWhere((i) => i.uid == item.uid);
            } else {
              item.quantity = newQty;
            }
          });
        },
        onAddCrossSellItem: (item) {
          setState(() {
            _cartItems.add(
              StorefrontCartItem(
                uid: 'cart_cross_${DateTime.now().millisecondsSinceEpoch}',
                item: item,
                quantity: 1,
              ),
            );
          });
        },
        onClearCart: () {
          setState(() {
            _cartItems.clear();
          });
        },
      ),
    );
  }

  void _showChangeLocationDialog() {
    final controller = TextEditingController(text: _deliveryAddress);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Change Delivery Location',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            hintText: 'Enter area or city',
            prefixIcon: Icon(Icons.location_on_rounded, color: _themeColor),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                setState(() => _deliveryAddress = controller.text.trim());
              }
              Navigator.pop(ctx);
            },
            style: ElevatedButton.styleFrom(backgroundColor: _themeColor),
            child: const Text('Confirm', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showRestaurantInfo() {
    final restaurant = _data?.restaurant;
    if (restaurant == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _buildRestaurantAvatar(
                    restaurant.logoUrl,
                    restaurant.name,
                    size: 50,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      restaurant.name,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              if (restaurant.tagline.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(restaurant.tagline),
                ),
              if (restaurant.address.isNotEmpty)
                _buildInfoRow(Icons.location_on_outlined, restaurant.address),
              if (restaurant.phone.isNotEmpty)
                _buildInfoRow(Icons.phone_outlined, restaurant.phone),
              if (restaurant.openingTime.isNotEmpty &&
                  restaurant.closingTime.isNotEmpty)
                _buildInfoRow(
                  Icons.schedule,
                  '${restaurant.openingTime} - ${restaurant.closingTime}',
                ),
              const SizedBox(height: 14),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: _themeColor),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: Color(0xFF0F172A),
              height: 1.4,
            ),
            softWrap: true,
          ),
        ),
      ],
    );
  }

  Widget _buildRestaurantAvatar(String? logo, String name, {double size = 50}) {
    final effectiveLogo = (logo != null && logo.trim().isNotEmpty)
        ? logo.trim()
        : null;

    return RepaintBoundary(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(
            color: const Color(0xFF2563EB).withValues(alpha: 0.35),
            width: 1.5,
          ),
          boxShadow: [
            const BoxShadow(
              color: Colors.white,
              offset: Offset(-2, -2),
              blurRadius: 4,
            ),
            BoxShadow(
              color: const Color(0xFF94A3B8).withValues(alpha: 0.25),
              offset: const Offset(2, 2.5),
              blurRadius: 5,
            ),
          ],
        ),
        child: ClipOval(child: _buildAvatarImage(effectiveLogo, name, size)),
      ),
    );
  }

  Widget _buildAvatarImage(String? path, String name, double size) {
    if (path?.startsWith('/uploads/') == true) {
      path = ApiEndpoints.resolveMediaUrl(path!);
    }
    if (path != null && path.isNotEmpty) {
      // 1. Data URI / Base64 image
      if (path.startsWith('data:image') ||
          path.startsWith('data:') ||
          (path.length > 80 &&
              !path.startsWith('http') &&
              !path.startsWith('assets/'))) {
        try {
          final clean = path.contains(',') ? path.split(',').last : path;
          final normalized = clean
              .replaceAll('\n', '')
              .replaceAll('\r', '')
              .trim();
          Uint8List? bytes = _avatarBytesCache[normalized];
          if (bytes == null) {
            bytes = base64Decode(normalized);
            _avatarBytesCache[normalized] = bytes;
          }
          return Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (context, error, stackTrace) =>
                _buildFallbackImage(name, size),
          );
        } catch (_) {}
      } else if (path.startsWith('http://') ||
          path.startsWith('https://') ||
          path.startsWith('/uploads/')) {
        return Image.network(
          ApiEndpoints.resolveMediaUrl(path),
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          gaplessPlayback: true,
          errorBuilder: (context, error, stackTrace) =>
              _buildFallbackImage(name, size),
        );
      } else if (path.startsWith('assets/')) {
        return Image.asset(
          path,
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          gaplessPlayback: true,
          errorBuilder: (context, error, stackTrace) =>
              _buildFallbackImage(name, size),
        );
      } else if (!kIsWeb) {
        try {
          final file = File(path);
          if (file.existsSync()) {
            return Image.file(
              file,
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (context, error, stackTrace) =>
                  _buildFallbackImage(name, size),
            );
          }
        } catch (_) {}
      }
    }
    return _buildFallbackImage(name, size);
  }

  Widget _buildFallbackImage(String name, double size) {
    return _buildEmblemLogo(name, size);
  }

  Widget _buildEmblemLogo(String name, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFF59E0B), width: 1.5),
      ),
      child: Center(
        child: Text(
          name.trim().length >= 2
              ? name.trim().substring(0, 2).toUpperCase()
              : (name.trim().isNotEmpty ? name.trim().toUpperCase() : 'POS'),
          style: TextStyle(
            color: const Color(0xFFFACC15),
            fontSize: size * 0.36,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_data == null) {
      if (_loadError != null) {
        return StorefrontViewportFrame(
          child: Scaffold(
            backgroundColor: storefrontBackground,
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.storefront_outlined,
                        size: 40,
                        color: Color(0xFF475569),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        _loadError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFF334155),
                          fontSize: 13,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: _loadData,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0F172A),
                          foregroundColor: Colors.white,
                        ),
                        child: const Text(
                          'Try again',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }
      return StorefrontMenuLoading(
        restaurant: _loadingRestaurant,
        avatar: (logo, name, size) =>
            _buildRestaurantAvatar(logo, name, size: size),
      );
    }
    if (_isTableSession) {
      return TableQrOrderScreen(
        key: ValueKey((
          _activeSlug,
          _activeTableCode,
          widget.restaurantCode,
          widget.isPreviewMode,
        )),
        data: _data!,
        tableCode: _activeTableCode!,
        preview: widget.isPreviewMode,
        onRefresh: _loadData,
        avatar: (logo, name, size) =>
            _buildRestaurantAvatar(logo, name, size: size),
      );
    }
    return Theme(
      data: storefrontLightTheme(context),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: StorefrontMenuView(
        data: _data!,
        items: _filteredItems,
        orderType: _orderType,
        category: _selectedCategory,
        deliveryAddress: _deliveryAddress,
        favorite: _isFavorite,
        preview: widget.isPreviewMode,
        tableSession: _isTableSession,
        tableCode: _activeTableCode,
        refreshing: _isLoading,
        refreshError: _loadError,
        topOwnerCard: (widget.isPreviewMode && widget.showOwnerControls)
            ? RepaintBoundary(
                child: CustomerStorefrontControlsCard(
                  restaurant: DatabaseService().restaurant ?? _data?.restaurant,
                  onOpenCustomerPreview: () {
                    final previewSlug = [
                      DatabaseService().restaurant?.storefrontSlug,
                      _data?.restaurant.storefrontSlug,
                      _activeSlug,
                    ].firstWhere(
                      (s) => s != null && s.trim().isNotEmpty,
                      orElse: () => 'preview',
                    )!
                        .trim();
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CustomerStorefrontScreen(
                          slug: previewSlug,
                          isPreviewMode: true,
                          showOwnerControls: false,
                        ),
                      ),
                    );
                  },
                  onSlugUpdated: (newSlug) {
                    setState(() => _slugOverride = newSlug);
                    unawaited(_loadData());
                  },
                  onStorefrontChanged: () {
                    unawaited(_loadData());
                  },
                ),
              )
            : null,
        searchController: _searchController,
        bannerController: _bannerController,
        bannerIndex: _activeBannerIndex,
        cartCount: _totalCartCount,
        cartTotal: _totalCartAmount,
        onRefresh: _loadData,
        onOrderType: (type) => setState(() => _orderType = type),
        onCategory: (category) => setState(() => _selectedCategory = category),
        onSearch: (query) => setState(() => _searchQuery = query),
        onBannerChanged: (index) => setState(() => _activeBannerIndex = index),
        onBanner: (banner) {
          if (banner.couponCode?.isNotEmpty == true) {
            Clipboard.setData(ClipboardData(text: banner.couponCode!));
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Coupon ${banner.couponCode} copied')),
            );
          }
        },
        onProduct: _openCustomizationModal,
        onFavorite: _toggleFavorite,
        onInfo: _showRestaurantInfo,
        onLocation: _showChangeLocationDialog,
        onCart: () => _openCartModal(),
        onExitPreview: () => Navigator.maybePop(context),
        avatar: (logo, name, size) =>
            _buildRestaurantAvatar(logo, name, size: size),
        cartItems: _cartItems,
        onAddToCart: (item) {
          setState(() {
            final existingIdx = _cartItems.indexWhere(
              (c) =>
                  c.item.id == item.id &&
                  c.selectedSize == null &&
                  c.selectedAddons.isEmpty &&
                  c.instructions.isEmpty,
            );
            if (existingIdx >= 0) {
              _cartItems[existingIdx].quantity += 1;
            } else {
              _cartItems.add(
                StorefrontCartItem(
                  uid:
                      'cart_${DateTime.now().millisecondsSinceEpoch}_${item.id}',
                  item: item,
                  quantity: 1,
                ),
              );
            }
          });
        },
        onUpdateQuantity: (cartItem, newQty) {
          setState(() {
            if (newQty <= 0) {
              _cartItems.removeWhere((i) => i.uid == cartItem.uid);
            } else {
              cartItem.quantity = newQty;
            }
          });
        },
        onClearCart: () {
          setState(() => _cartItems.clear());
        },
        onPlaceOrderWithReceipt: ({
          required String paymentMethod,
          required String address,
          required String instructions,
          double discount = 0.0,
          String? couponCode,
          CustomerProfileModel? customerOverride,
          CustomerAddressModel? selectedAddress,
          PresentUpiPayment? presentUpi,
        }) async {
          final restaurant = _data!.restaurant;
          final subtotal = _totalCartAmount;
          final tax = _calculateTaxAmount(restaurant, subtotal);
          final addr =
              selectedAddress ??
              _selectedAddressModel ??
              CustomerAddressModel(
                id: 'addr_${DateTime.now().millisecondsSinceEpoch}',
                label: 'Delivery',
                fullAddress: address,
                isDefault: true,
              );
          final deliveryFee = _calculateDeliveryFee(
            restaurant,
            subtotal,
            address: addr,
          );
          final grandTotal = (subtotal + tax + deliveryFee - discount).clamp(
            0.0,
            double.infinity,
          );

          final customer = customerOverride ?? _currentCustomer;
          if (customer == null) return null;

          final isUpiPayment = paymentMethod.trim().toLowerCase() == 'upi' ||
              (paymentMethod.trim().toLowerCase().contains('upi') &&
                  !paymentMethod.trim().toLowerCase().contains('pay at'));
          if (isUpiPayment && !widget.isPreviewMode && presentUpi != null) {
            return _customerService.payAndPlaceUpiOrder(
              restaurant: restaurant,
              customer: customer,
              selectedAddress: addr,
              cartItems: List.of(_cartItems),
              subtotal: subtotal,
              deliveryFee: deliveryFee,
              tax: tax,
              grandTotal: grandTotal,
              discount: discount,
              couponCode: couponCode,
              deliveryInstructions: instructions,
              orderType: _orderType,
              presentUpi: presentUpi,
            );
          }

          return _customerService.placeCustomerOrder(
            restaurant: restaurant,
            customer: customer,
            selectedAddress: addr,
            cartItems: List.of(_cartItems),
            paymentMethod: paymentMethod,
            subtotal: subtotal,
            deliveryFee: deliveryFee,
            tax: tax,
            grandTotal: grandTotal,
            discount: discount,
            couponCode: couponCode,
            deliveryInstructions: instructions,
            orderType: _orderType,
          );
        },
        customer: _currentCustomer,
        onUpdateCustomer: (cust) {
          setState(() => _currentCustomer = cust);
          if (cust != null &&
              cust.addresses.isNotEmpty &&
              _deliveryAddress.isEmpty) {
            setState(() {
              _selectedAddressModel = cust.addresses.first;
              _deliveryAddress = cust.addresses.first.fullAddress;
            });
          }
        },
        onUpdateDeliveryAddress: (addr) async {
          setState(() {
            _selectedAddressModel = addr;
            _deliveryAddress = addr.fullAddress;
          });
          try {
            final prefs = await SharedPreferences.getInstance();
            final restId = _data?.restaurant.id ?? '';
            if (restId.isNotEmpty) {
              await prefs.setString('storefront_addr_$restId', addr.fullAddress);
            }
          } catch (_) {}
        },
        ),
      ),
    );
  }
}
