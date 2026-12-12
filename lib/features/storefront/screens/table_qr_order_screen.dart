import 'dart:async';
import 'dart:convert';

import '../../../core/network/api_exception.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/models/menu_item_model.dart';
import '../../../core/models/order_model.dart';
import '../../../core/utils/payment_settings_resolver.dart';
import '../../coupon/widgets/offer_graphics.dart';
import '../models/customer_order_status.dart';
import '../models/customer_storefront_flow_models.dart';
import '../models/storefront_model.dart';
import '../models/table_qr_bill.dart';
import '../services/customer_storefront_api_service.dart';
import '../services/table_qr_phone_auth.dart';
import '../widgets/online_order_flow_widgets.dart';
import '../widgets/storefront_home_categories_grid.dart';
import '../widgets/storefront_product_detail_sheet.dart';
import '../widgets/storefront_upi_dialog.dart';
import 'customer_my_orders_screen.dart';
import '../../pos/widgets/pos_product_media_box.dart';

enum _Page { home, menu, cart, orders, login }

class TableQrOrderScreen extends StatefulWidget {
  final StorefrontData data;
  final String tableCode;
  final bool preview;
  final Future<void> Function() onRefresh;
  final Widget Function(String? logo, String name, double size) avatar;

  const TableQrOrderScreen({
    super.key,
    required this.data,
    required this.tableCode,
    required this.onRefresh,
    required this.avatar,
    this.preview = false,
  });

  @override
  State<TableQrOrderScreen> createState() => _TableQrOrderScreenState();
}

class _TableQrOrderScreenState extends State<TableQrOrderScreen> {
  static const _blue = Color(0xFF064CF5);
  static const _ink = Color(0xFF101625);
  static const _muted = Color(0xFF526075);
  static const _border = Color(0xFFD7DFEB);
  static const _tint = Color(0xFFE6EEFF);
  final _search = TextEditingController();
  final _note = TextEditingController();
  final _phone = TextEditingController();
  final _code = TextEditingController();
  late final _auth = TableQrPhoneAuth(restaurantId: _data.restaurant.id);
  final _otpName = TextEditingController();
  final _bannerController = PageController();
  final _cart = <StorefrontCartItem>[];
  Timer? _bannerTimer;
  int _activeBannerIndex = 0;
  _Page _page = _Page.home;
  _Page _loginBack = _Page.home;
  String _category = '';
  bool _vegOnly = false;
  bool _favorite = false;
  bool _checkoutLogin = false;
  bool _authBusy = false;
  bool _submitting = false;
  bool _loadingOrders = false;
  bool _guestPromptOpen = false;
  int _lineSequence = 0;
  String? _error;
  String? _orderError;
  CustomerProfileModel? _customer;
  CustomerOrderTrackingModel? _receipt;
  CustomerOrderTrackingModel? _appendToOrder;
  List<CustomerOrderTrackingModel> _orders = const [];
  ConfirmTablePhone? _verify;
  String? _selectedTablePayment;

  StorefrontData get _data => widget.data;
  bool get _valid =>
      _data.tableInfo?.isValid == true &&
      _data.tableInfo!.tableCode.trim() == widget.tableCode.trim();
  bool get _canOrder => _valid && _data.isOnline && !_submitting;
  bool get _busy => _submitting || _authBusy;
  int get _count => _cart.fold(0, (sum, line) => sum + line.quantity);
  CustomerOrderTrackingModel? get _activeTableOrder {
    final latestById = <String, CustomerOrderTrackingModel>{};
    for (final candidate in <CustomerOrderTrackingModel>[
      ?_receipt,
      ?_appendToOrder,
      ..._orders.reversed,
    ]) {
      final existing = latestById[candidate.orderId];
      if (existing == null) {
        latestById[candidate.orderId] = candidate;
        continue;
      }
      final existingTerminal = CustomerOrderStatus.resolve({'status': existing.status});
      final candidateTerminal = CustomerOrderStatus.resolve({'status': candidate.status});
      final isCandidateDone = candidateTerminal == CustomerOrderStatus.completed ||
          candidateTerminal == CustomerOrderStatus.cancelled ||
          candidate.paymentStatus.trim().toLowerCase() == 'paid';
      final isExistingDone = existingTerminal == CustomerOrderStatus.completed ||
          existingTerminal == CustomerOrderStatus.cancelled ||
          existing.paymentStatus.trim().toLowerCase() == 'paid';
      if (isExistingDone && !isCandidateDone) continue;
      final candidateQty = candidate.items.fold<int>(0, (s, i) => s + i.quantity);
      final existingQty = existing.items.fold<int>(0, (s, i) => s + i.quantity);
      if (isCandidateDone ||
          candidate.items.length > existing.items.length ||
          candidateQty > existingQty ||
          candidate.grandTotal > existing.grandTotal + 0.01) {
        latestById[candidate.orderId] = candidate;
      }
    }
    for (final order in latestById.values.toList().reversed) {
      final status = CustomerOrderStatus.resolve({'status': order.status});
      final isActive = status != CustomerOrderStatus.completed &&
          status != CustomerOrderStatus.cancelled;
      final isUnpaid = order.paymentStatus.trim().toLowerCase() != 'paid';
      if (isActive && isUnpaid) {
        return order;
      }
    }
    return null;
  }

  TableQrBill get _bill => TableQrBill.calculate(_cart, _data.restaurant);
  ResolvedCheckoutPayments get _tablePayments =>
      PaymentSettingsResolver.resolveCheckoutOptions(
        _data.restaurant,
        channel: 'table_qr',
        orderType: 'dineIn',
        subtotal: _bill.subtotal,
      );
  String get _effectiveTablePayment {
    final resolved = _tablePayments;
    if (!resolved.configured) return 'Pay at Counter / Table';
    final chosen = _selectedTablePayment;
    if (chosen != null && resolved.findByValue(chosen)?.eligible == true) {
      return chosen;
    }
    return resolved.defaultMethodValue;
  }
  double get _tableCodCharge =>
      _tablePayments.codChargeFor(_effectiveTablePayment);
  double get _tableGrandTotal => _bill.total + _tableCodCharge;
  String get _favoriteKey => 'qr_favorite_${_data.restaurant.id}';
  String get _guestKey => 'qr_guest_${_data.restaurant.id}';
  String _money(double value) =>
      '${_data.restaurant.currencySymbol}${value.toStringAsFixed(value == value.truncateToDouble() ? 0 : 2)}';

  List<StorefrontBanner> get _activeTableBanners {
    final list = _data.banners
        .where((b) => b.isVisibleForChannel(isTableQr: true))
        .toList()
      ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    return list;
  }

  void _syncBannerAutoPlay() {
    _bannerTimer?.cancel();
    _bannerTimer = null;
    final banners = _activeTableBanners;
    if (_activeBannerIndex >= banners.length) {
      _activeBannerIndex = 0;
    }
    if (banners.length <= 1) return;
    _bannerTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !_bannerController.hasClients) return;
      final current = _activeTableBanners;
      if (current.length <= 1) return;
      final next = (_activeBannerIndex + 1) % current.length;
      _bannerController.animateToPage(
        next,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeInOut,
      );
    });
  }

  void _handleBannerTap(StorefrontBanner banner) {
    if (banner.redirectType == 'category' &&
        (banner.redirectTarget ?? '').trim().isNotEmpty) {
      setState(() => _category = banner.redirectTarget!.trim());
      _go(_Page.menu);
      return;
    }
    if (banner.redirectType == 'coupon' &&
        (banner.couponCode ?? '').trim().isNotEmpty) {
      final code = banner.couponCode!.trim();
      unawaited(Clipboard.setData(ClipboardData(text: code)));
      _go(_Page.menu);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Coupon "$code" copied — apply in cart!'),
        ),
      );
      return;
    }
    _go(_Page.menu);
  }

  @override
  void initState() {
    super.initState();
    _syncBannerAutoPlay();
    unawaited(_restore());
  }

  @override
  void didUpdateWidget(covariant TableQrOrderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) {
      _syncBannerAutoPlay();
    }
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) {
        final raw = prefs.getString(_guestKey);
        CustomerProfileModel? guest;
        if (raw != null) {
          final profile = CustomerProfileModel.fromJson(jsonDecode(raw));
          if (profile.name.trim().isNotEmpty &&
              RegExp(r'^[6-9][0-9]{9}$').hasMatch(profile.phone)) {
            guest = profile;
          }
        }
        setState(() {
          _favorite = prefs.getBool(_favoriteKey) ?? false;
          _customer = guest;
        });
      }
    } catch (_) {}
    try {
      final history = await CustomerStorefrontApiService().orderHistory(
        _data.restaurant.id,
      );
      if (mounted && history.isNotEmpty) {
        setState(() {
          _orders = history;
          _receipt = history.first;
        });
      }
    } catch (_) {}
    if (widget.preview || !mounted) return;
    try {
      final customer = await _auth.restore();
      if (mounted &&
          _page != _Page.login &&
          (_customer == null || _customer?.id == 'guest') &&
          customer != null) {
        setState(() => _customer = customer);
      }
    } catch (_) {
      // Firebase availability never blocks a table guest from ordering.
    }
  }

  @override
  void dispose() {
    _bannerTimer?.cancel();
    _bannerController.dispose();
    _search.dispose();
    _note.dispose();
    _phone.dispose();
    _code.dispose();
    _otpName.dispose();
    super.dispose();
  }

  int get _navIndex => switch (_page) {
    _Page.home => 0,
    _Page.menu => 1,
    _Page.cart => 2,
    _Page.orders => 3,
    _Page.login => 4,
  };

  void _onBottomTabSelected(int index) {
    if (_busy) return;
    final target = switch (index) {
      0 => _Page.home,
      1 => _Page.menu,
      2 => _Page.cart,
      3 => _Page.orders,
      _ => _Page.login,
    };
    _go(target);
    if (target == _Page.orders) {
      unawaited(_loadOrders());
    }
  }

  void _go(_Page page) {
    if (_busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      if (page == _Page.login && _page != _Page.login) {
        _loginBack = _page;
        _checkoutLogin = false;
      } else if (page != _Page.login) {
        _checkoutLogin = false;
      }
      _page = page;
      _error = null;
    });
  }

  void _back() {
    if (_busy) return;
    _go(switch (_page) {
      _Page.login => _loginBack,
      _Page.cart => _Page.menu,
      _Page.orders => _Page.home,
      _ => _Page.home,
    });
  }

  bool _available(MenuItemModel item) => item.isAvailable && !item.isOutOfStock;

  StorefrontCartItem? _plainLine(MenuItemModel item) {
    for (final line in _cart) {
      if (line.item.id == item.id &&
          line.selectedSize == null &&
          line.selectedAddons.isEmpty &&
          line.instructions.isEmpty) {
        return line;
      }
    }
    return null;
  }

  void _quantity(StorefrontCartItem line, int delta) {
    if (_busy || (delta > 0 && (!_canOrder || !_available(line.item)))) return;
    setState(() {
      line.quantity += delta;
      if (line.quantity <= 0) _cart.remove(line);
      _orderError = null;
    });
  }

  void _add(StorefrontCartItem choice) {
    if (!_canOrder || !_available(choice.item)) return;
    final addons = choice.selectedAddons
        .where((a) => a.isSelected)
        .map((a) => a.id)
        .toSet();
    setState(() {
      for (final line in _cart) {
        final current = line.selectedAddons
            .where((a) => a.isSelected)
            .map((a) => a.id)
            .toSet();
        if (line.item.id == choice.item.id &&
            line.selectedSize?.id == choice.selectedSize?.id &&
            line.instructions.trim() == choice.instructions.trim() &&
            current.length == addons.length &&
            current.containsAll(addons)) {
          line.quantity += choice.quantity;
          _orderError = null;
          return;
        }
      }
      _cart.add(
        StorefrontCartItem(
          uid: 'qr_${_lineSequence++}',
          item: choice.item,
          selectedSize: choice.selectedSize,
          selectedAddons: choice.selectedAddons,
          instructions: choice.instructions,
          quantity: choice.quantity,
        ),
      );
      _orderError = null;
    });
  }

  void _choose(MenuItemModel item) {
    if (!_canOrder || !_available(item)) return;
    if (item.variants.isEmpty) {
      _add(StorefrontCartItem(uid: '', item: item));
      return;
    }
    _showDetails(item);
  }

  void _showDetails(MenuItemModel item) {
    if (_busy) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StorefrontProductDetailSheet(
        item: item,
        themeColor: _blue,
        isOnline: _canOrder,
        availableAddons: _data.addOns,
        onAddToCart: (choice, {bool openCartImmediately = false}) {
          _add(choice);
          if (openCartImmediately) _go(_Page.cart);
        },
      ),
    );
  }

  Future<void> _toggleFavorite() async {
    setState(() => _favorite = !_favorite);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_favoriteKey, _favorite);
  }

  Future<void> _startCheckout() async {
    if (!_canOrder || _cart.isEmpty || _busy) return;
    if (widget.preview) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Preview only. Scan the table QR to order.'),
        ),
      );
      return;
    }
    if (_customer != null) {
      await _placeOrder(_customer);
      return;
    }
    _go(_Page.login);
    setState(() => _checkoutLogin = true);
  }

  Future<void> _finishLogin(CustomerProfileModel? customer) async {
    if (_busy || _guestPromptOpen) return;
    customer ??= _customer;
    if (customer == null) {
      _guestPromptOpen = true;
      try {
        customer = await _guestDetails();
      } finally {
        _guestPromptOpen = false;
      }
      if (!mounted || customer == null) return;
      setState(() => _customer = customer);
    }
    final checkout = _checkoutLogin;
    final back = _loginBack;
    _go(back);
    if (checkout) await _placeOrder(customer);
  }

  Future<CustomerProfileModel?> _guestDetails() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final form = GlobalKey<FormState>();
    final result = await showModalBottomSheet<CustomerProfileModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Theme(
        data: ThemeData.light(
          useMaterial3: true,
        ).copyWith(colorScheme: ColorScheme.fromSeed(seedColor: _blue)),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.viewInsetsOf(ctx).bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Your details',
                  style: TextStyle(
                    color: _ink,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Form(
                  key: form,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'So the restaurant can identify and contact you about your order.',
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const ValueKey('qr-guest-name'),
                        controller: name,
                        textCapitalization: TextCapitalization.words,
                        maxLength: 80,
                        decoration: _input('Your name'),
                        validator: (value) => (value?.trim().length ?? 0) < 2
                            ? 'Enter your name'
                            : null,
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        key: const ValueKey('qr-guest-phone'),
                        controller: phone,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(10),
                        ],
                        decoration: _input('10-digit mobile number'),
                        validator: (value) =>
                            RegExp(r'^[6-9][0-9]{9}$').hasMatch(value ?? '')
                            ? null
                            : 'Enter a valid mobile number',
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'We’ll remember these details on this device. No OTP is needed for guest orders.',
                        style: TextStyle(color: _muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () {
                        if (!form.currentState!.validate()) return;
                        Navigator.pop(
                          ctx,
                          CustomerProfileModel(
                            id: 'guest',
                            name: name.text.trim(),
                            phone: phone.text,
                          ),
                        );
                      },
                      child: const Text('Continue'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_guestKey, jsonEncode(result.toJson()));
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
    name.dispose();
    phone.dispose();
    return result;
  }

  Future<void> _placeOrder(CustomerProfileModel? customer) async {
    if (!_canOrder || _cart.isEmpty || widget.preview) return;
    final bill = _bill;
    setState(() {
      _submitting = true;
      _orderError = null;
    });
    CustomerOrderTrackingModel? order;
    String? apiError;
    final lowerPay = _effectiveTablePayment.trim().toLowerCase();
    final isUpiPayment = lowerPay == 'upi' ||
        (lowerPay.contains('upi') && !lowerPay.contains('pay at'));
    final resolvedCustomer = customer ??
        const CustomerProfileModel(id: 'guest', phone: '', name: 'Guest');
    final tableAddress = CustomerAddressModel(
      id: widget.tableCode,
      label: 'Dining table',
      fullAddress: 'Table ${widget.tableCode}',
    );
    final appendTarget = isUpiPayment ? null : _activeTableOrder;
    try {
      if (isUpiPayment) {
        order = await CustomerStorefrontApiService().payAndPlaceUpiOrder(
          restaurant: _data.restaurant,
          customer: resolvedCustomer,
          selectedAddress: tableAddress,
          cartItems: List.unmodifiable(_cart),
          subtotal: bill.subtotal,
          deliveryFee: 0,
          tax: bill.tax,
          grandTotal: _tableGrandTotal,
          deliveryInstructions: _note.text.trim(),
          tableNumber: widget.tableCode,
          orderType: OrderType.dineIn,
          presentUpi: StorefrontUpiDialog.presenter(context),
        );
      } else {
        order = await CustomerStorefrontApiService().placeCustomerOrder(
          restaurant: _data.restaurant,
          customer: resolvedCustomer,
          selectedAddress: tableAddress,
          cartItems: List.unmodifiable(_cart),
          paymentMethod: _effectiveTablePayment,
          subtotal: bill.subtotal,
          deliveryFee: 0,
          tax: bill.tax,
          grandTotal: _tableGrandTotal,
          deliveryInstructions: _note.text.trim(),
          tableNumber: widget.tableCode,
          orderType: OrderType.dineIn,
          codCharge: _tableCodCharge,
          existingOrder: appendTarget,
        );
      }
    } on ApiException catch (err) {
      apiError = err.message;
    } catch (_) {
      // Preserve the cart and let the same order request be retried.
    }
    if (!mounted) return;
    setState(() {
      _submitting = false;
      if (order == null) {
        _orderError = apiError ??
            'The restaurant hasn’t confirmed this order. Your cart is saved here. Please try again.';
      } else {
        _receipt = order;
        _appendToOrder = order.paymentStatus.trim().toLowerCase() == 'paid' ? null : order;
        _orders = [
          order,
          ..._orders.where((existing) => existing.orderId != order!.orderId),
        ];
        _cart.clear();
        _note.clear();
        _page = _Page.menu;
      }
    });
    if (order != null) _track(order);
  }

  void _track(CustomerOrderTrackingModel order) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CustomerMyOrdersScreen(
          order: order,
          restaurant: _data.restaurant,
          tableCode: widget.tableCode,
          themeColor: _blue,
          onAddNewItem: (activeOrder) {
            if (!mounted) return;
            setState(() {
              _appendToOrder = activeOrder;
              _receipt = activeOrder;
              _page = _Page.menu;
            });
          },
        ),
      ),
    ).then((_) {
      if (mounted) unawaited(_loadOrders());
    });
  }

  Future<void> _sendCode() async {
    if (_busy) return;
    if (!RegExp(r'^[6-9][0-9]{9}$').hasMatch(_phone.text)) {
      setState(() => _error = 'Enter a valid 10-digit Indian mobile number.');
      return;
    }
    var sent = false;
    await _authorize(() async {
      final challenge = await _auth.send('+91${_phone.text}');
      if (!mounted) return;
      sent = true;
      setState(() {
        _verify = challenge.confirm;
        if (challenge.verified != null) _customer = challenge.verified;
      });
    });
    if (mounted && sent && _verify != null) await _showOtpSheet();
  }

  Future<void> _showOtpSheet() async {
    _code.clear();
    _otpName.clear();
    var working = false;
    String? error;
    final verified = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Theme(
        data: ThemeData.light(useMaterial3: true),
        child: StatefulBuilder(
          builder: (ctx, update) {
            Future<void> submit() async {
              if (working || _verify == null) return;
              if (!RegExp(r'^\d{6}$').hasMatch(_code.text)) {
                update(() => error = 'Enter the six-digit WhatsApp code.');
                return;
              }
              update(() {
                working = true;
                error = null;
              });
              try {
                final customer = await _verify!(
                  _code.text,
                  name: _otpName.text,
                );
                if (!mounted) return;
                setState(() {
                  _customer = customer;
                  _verify = null;
                  _error = null;
                });
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (e) {
                if (ctx.mounted) {
                  update(() {
                    working = false;
                    error = e is ApiException
                        ? e.message
                        : 'Unable to verify the code. Please try again.';
                  });
                }
              }
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                MediaQuery.viewInsetsOf(ctx).bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Verify your number',
                            style: TextStyle(
                              color: _ink,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: working ? null : () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close, color: _muted),
                        ),
                      ],
                    ),
                    Text(
                      'Enter the WhatsApp code sent to +91 ${_phone.text}.',
                      style: const TextStyle(color: _muted, height: 1.4),
                    ),
                    const SizedBox(height: 18),
                    TextField(
                      key: const ValueKey('table-otp'),
                      controller: _code,
                      enabled: !working,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      textInputAction: TextInputAction.next,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(6),
                      ],
                      style: const TextStyle(
                        color: _ink,
                        fontSize: 20,
                        letterSpacing: 5,
                      ),
                      decoration: _input('6-digit code'),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      key: const ValueKey('table-customer-name'),
                      controller: _otpName,
                      enabled: !working,
                      maxLength: 80,
                      textCapitalization: TextCapitalization.words,
                      style: const TextStyle(color: _ink),
                      decoration: _input('Your name (optional)'),
                      onSubmitted: (_) => submit(),
                    ),
                    const Text(
                      'You can leave your name blank. We’ll save it as Valued Customer.',
                      style: TextStyle(color: _muted, fontSize: 12),
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          error!,
                          style: const TextStyle(color: Color(0xFFB42318)),
                        ),
                      ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: working ? null : submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: _blue,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(working ? 'Verifying…' : 'Continue'),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    if (mounted && verified == true) {
      await _finishLogin(_customer);
      final history = await CustomerStorefrontApiService().orderHistory(
        _data.restaurant.id,
      );
      if (mounted && history.isNotEmpty) {
        setState(() {
          _orders = history;
          _receipt = history.first;
        });
      }
    }
  }

  Future<void> _authorize(Future<void> Function() action) async {
    setState(() {
      _authBusy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'WhatsApp verification is unavailable right now. You can continue as a guest.',
        );
      }
    } finally {
      if (mounted) setState(() => _authBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: _page == _Page.home && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Theme(
        data: theme.copyWith(
          colorScheme: const ColorScheme.light(primary: _blue, onSurface: _ink),
          textTheme: theme.textTheme.apply(bodyColor: _ink, displayColor: _ink),
        ),
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor: const Color(0xFFEDF3FD),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 510),
                child: ColoredBox(
                  color: Colors.white,
                  child: Column(
                    children: [
                      Expanded(
                        child: switch (_page) {
                          _Page.home => _home(),
                          _Page.menu => _menu(),
                          _Page.cart => _cartPage(),
                          _Page.orders => _ordersPage(),
                          _Page.login => _login(),
                        },
                      ),
                      if (_page == _Page.menu && _count > 0) _cartBar(),
                      if (_page == _Page.cart && _cart.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                          child: _primary(
                            _submitting
                                ? 'Placing order…'
                                : 'Place order • ${_money(_bill.total)}',
                            _canOrder ? _startCheckout : null,
                          ),
                        ),
                      OnlineStorefrontBottomBar(
                        currentIndex: _navIndex,
                        cartCount: _count,
                        activeColor: _blue,
                        onTabSelected: _onBottomTabSelected,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // 01 / Table home
  Widget _buildHomeHeroBannerSection(
    List<StorefrontBanner> banners,
    List<MenuItemModel> popular,
  ) {
    if (banners.isEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 151,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (popular.isNotEmpty && _productImage(popular.first).isNotEmpty)
                _image(_productImage(popular.first))
              else
                Image.asset(
                  'assets/images/restaurant_cooking_pan.jpg',
                  fit: BoxFit.cover,
                ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xE51D140D), Color(0x001D140D)],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text(
                      'Freshly made.\nMade for you.',
                      style: TextStyle(
                        fontSize: 23,
                        height: 1.1,
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 9),
                    Container(
                      width: 32,
                      height: 4,
                      decoration: BoxDecoration(
                        color: _blue,
                        borderRadius: BorderRadius.circular(8),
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

    return ClipRRect(
      key: const ValueKey('table_qr_banner_carousel'),
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: 151,
        child: Stack(
          children: [
            PageView.builder(
              controller: _bannerController,
              itemCount: banners.length,
              onPageChanged: (idx) {
                if (mounted) {
                  setState(() => _activeBannerIndex = idx);
                }
              },
              itemBuilder: (context, index) {
                final banner = banners[index];
                return BannerArtworkCard(
                  banner: banner,
                  height: 151,
                  borderRadius: 0,
                  onTap: () => _handleBannerTap(banner),
                );
              },
            ),
            if (banners.length > 1)
              Positioned(
                left: 0,
                right: 0,
                bottom: 8,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(banners.length, (i) {
                    final active = i == (_activeBannerIndex % banners.length);
                    return Container(
                      width: active ? 9 : 6,
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: active
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.52),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    );
                  }),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _home() {
    final restaurant = _data.restaurant;
    final featuredItems = _data.menuItems.where(_available).toList();
    final banners = _activeTableBanners;
    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              widget.avatar(restaurant.logoUrl, restaurant.name, 66),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _title(restaurant.name, 23),
                    Text(
                      restaurant.cuisineType.trim().isEmpty
                          ? 'Restaurant'
                          : restaurant.cuisineType,
                      style: const TextStyle(color: _muted),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: _data.isOnline
                            ? const Color(0xFFD9F7E5)
                            : const Color(0xFFFFEAE8),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        _data.isOnline ? 'Open' : 'Closed',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: _data.isOnline
                              ? const Color(0xFF006929)
                              : const Color(0xFF982923),
                        ),
                      ),
                    ),
                    if (restaurant.openingTime.isNotEmpty &&
                        restaurant.closingTime.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '${restaurant.openingTime} – ${restaurant.closingTime}',
                          style: const TextStyle(color: _muted, fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ),
              IconButton.outlined(
                tooltip: _favorite ? 'Remove favourite' : 'Save favourite',
                onPressed: _toggleFavorite,
                icon: Icon(
                  _favorite ? Icons.favorite : Icons.favorite_border,
                  color: _favorite ? Colors.red : _ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildHomeHeroBannerSection(banners, featuredItems),
          const SizedBox(height: 14),
          _title(
            _valid
                ? 'Welcome to Table ${widget.tableCode}'
                : 'Check your table QR',
            24,
          ),
          const SizedBox(height: 4),
          Text(
            _valid
                ? 'Dine-in • Order from your table'
                : 'Scan the QR code on your table or ask a member of staff.',
            style: const TextStyle(color: _muted),
          ),
          const SizedBox(height: 16),
          StorefrontExploreMenuButton(
            label: 'Explore menu',
            accentColor: _blue,
            onPressed: () {
              setState(() => _category = '');
              _go(_Page.menu);
            },
          ),
          const SizedBox(height: 18),
          StorefrontHomeCategoriesGrid(
            categories: _data.categories,
            menuItems: _data.menuItems,
            selectedCategory: _category,
            accentColor: _blue,
            onlyWithItems: true,
            onSelectCategory: (cat) {
              setState(() => _category = cat);
              _go(_Page.menu);
            },
          ),
          const SizedBox(height: 16),
          const Center(
            child: Text.rich(
              TextSpan(
                text: 'Powered by ',
                style: TextStyle(color: _muted, fontSize: 12),
                children: [
                  TextSpan(
                    text: 'Apna POS',
                    style: TextStyle(color: _blue, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 02 / Menu catalog
  Widget _menu() {
    final categories = _data.menuItems
        .map((item) => item.category.trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList();
    final query = _search.text.trim().toLowerCase();
    final results = _data.menuItems
        .where(
          (item) =>
              (_category.isEmpty || item.category.trim() == _category) &&
              (!_vegOnly || item.isVeg) &&
              (query.isEmpty ||
                  '${item.name} ${item.category} ${item.description}'
                      .toLowerCase()
                      .contains(query)),
        )
        .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(color: _ink, fontSize: 14),
            decoration:
                _input(
                  'Search pizzas, sides & drinks',
                  prefix: const Icon(
                    Icons.search_rounded,
                    size: 21,
                    color: _muted,
                  ),
                  filled: true,
                ).copyWith(
                  fillColor: const Color(0xFFF2F5FA),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: Color(0xFFDCE4EE)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: Color(0xFFDCE4EE)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: _blue, width: 1.5),
                  ),
                ),
          ),
        ),
        SizedBox(
          height: 53,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 9, 16, 0),
            children: [
              for (final category in ['', ...categories])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    avatar: category.isEmpty
                        ? null
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(7),
                            child: SizedBox(
                              width: 26,
                              height: 26,
                              child: _image(
                                _productImage(
                                  _data.menuItems.firstWhere(
                                    (item) =>
                                        item.category.trim() == category &&
                                        _productImage(item).isNotEmpty,
                                    orElse: () => _data.menuItems.firstWhere(
                                      (item) => item.category.trim() == category,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                    label: Text(category.isEmpty ? 'All' : category),
                    selected: _category == category,
                    onSelected: (_) => setState(() => _category = category),
                    showCheckmark: false,
                    selectedColor: _blue,
                    labelStyle: TextStyle(
                      color: _category == category ? Colors.white : _ink,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                    shape: const StadiumBorder(),
                    side: BorderSide(
                      color: _category == category ? _blue : _border,
                    ),
                    backgroundColor: Colors.white,
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              const Text(
                'Veg only',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 7),
              Transform.scale(
                scale: 0.78,
                child: Switch(
                  value: _vegOnly,
                  inactiveThumbColor: Colors.white,
                  inactiveTrackColor: const Color(0xFFD1D8E1),
                  trackOutlineColor: const WidgetStatePropertyAll(
                    Colors.transparent,
                  ),
                  onChanged: (value) => setState(() => _vegOnly = value),
                ),
              ),
            ],
          ),
        ),
        if (_activeTableOrder != null && _valid && _data.isOnline)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
            child: _notice(
              'Adding items to Table ${widget.tableCode} • ${_activeTableOrder!.orderNumber}',
              icon: Icons.add_shopping_cart_rounded,
            ),
          ),
        if (!_valid || !_data.isOnline)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _notice(
              !_valid
                  ? 'Scan a valid table QR to order.'
                  : 'The restaurant isn’t accepting orders right now.',
            ),
          ),
        if (!_valid)
          TextButton(
            onPressed: widget.onRefresh,
            child: const Text('Retry table check'),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 9),
          child: Row(
            children: [
              Expanded(
                child: _title(
                  _category.isEmpty
                      ? (categories.length == 1 ? categories.single : 'Menu')
                      : _category,
                  20,
                ),
              ),
              Text(
                '${results.length} ${results.length == 1 ? 'item' : 'items'}',
                style: const TextStyle(color: _muted),
              ),
            ],
          ),
        ),
        Expanded(
          child: results.isEmpty
              ? const Center(child: Text('No matching items.'))
              : RefreshIndicator(
                  onRefresh: widget.onRefresh,
                  child: ListView.separated(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                    itemCount: results.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, index) => _menuCard(results[index]),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _menuCard(MenuItemModel item) {
    final variantCount = item.variants
        .where((v) => v.name.trim().isNotEmpty)
        .length;
    return _card(
      onTap: () => _showDetails(item),
      padding: const EdgeInsets.all(8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 86, height: 86, child: _photo(item, 12)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _itemTitle(item, maxLines: 2),
                if (variantCount > 0) ...[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: _tint,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _blue.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.tune_rounded,
                            size: 11.5,
                            color: _blue,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            variantCount == 1
                                ? '1 Variant'
                                : '$variantCount Variants',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: _blue,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    _title(_money(item.effectivePrice), 16),
                    _addControl(item),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 03 / Cart and pay at counter
  Widget _cartPage() => ListView(
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
    children: [
            _notice(
              'Table ${widget.tableCode} • Dine-in',
              icon: Icons.table_restaurant_outlined,
            ),
            if (_activeTableOrder != null) ...[
              const SizedBox(height: 8),
              _notice(
                'Items will be added to Table ${widget.tableCode} order ${_activeTableOrder!.orderNumber}',
                icon: Icons.add_circle_outline_rounded,
              ),
            ],
            const SizedBox(height: 10),
            if (_orderError != null)
              _notice(_orderError!, icon: Icons.error_outline),
            if (_cart.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text('Your cart is empty.')),
              ),
            for (final line in _cart) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 62,
                      height: 62,
                      child: _photo(line.item, 9),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _itemTitle(line.item, maxLines: 2),
                          if (line.selectedSize != null ||
                              line.selectedAddons.isNotEmpty ||
                              line.instructions.isNotEmpty)
                            Text(
                              [
                                if (line.selectedSize != null)
                                  line.selectedSize!.name,
                                ...line.selectedAddons
                                    .where((a) => a.isSelected)
                                    .map((a) => a.name),
                                if (line.instructions.isNotEmpty)
                                  line.instructions,
                              ].join(' • '),
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 12,
                              ),
                            ),
                          const SizedBox(height: 4),
                          _title(_money(line.totalPrice), 16),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    _stepper(line),
                  ],
                ),
              ),
              const Divider(height: 1, color: _border),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _busy ? null : () => _go(_Page.menu),
                child: const Text('+ Add more items'),
              ),
            ),
            if (_cart.isNotEmpty) ...[
              TextField(
                controller: _note,
                enabled: !_busy,
                maxLength: 250,
                maxLines: 2,
                decoration: _input(
                  'Add cooking instructions\n(e.g., less spicy, extra cheese)',
                  prefix: const Icon(Icons.edit_outlined),
                ).copyWith(counterText: ''),
              ),
              const SizedBox(height: 6),
              _title('Bill summary', 17),
              const SizedBox(height: 8),
              _amount('Subtotal', _bill.subtotal),
              _amount('Taxes', _bill.tax),
              if (_tableCodCharge > 0) _amount('COD charges', _tableCodCharge),
              const Divider(color: _border),
              _amount('Total', _tableGrandTotal, bold: true),
              const SizedBox(height: 18),
              _title('Payment method', 17),
              const SizedBox(height: 8),
              if (!_tablePayments.configured)
                _card(
                  padding: EdgeInsets.zero,
                  child: Material(
                    type: MaterialType.transparency,
                    borderRadius: BorderRadius.circular(13),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      dense: true,
                      leading: const Icon(
                        Icons.payments_outlined,
                        color: Color(0xFF087D46),
                      ),
                      title: const Text(
                        'Pay at counter',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _busy
                          ? null
                          : () => showDialog<void>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('Pay at counter'),
                                content: const Text(
                                  'Pay the restaurant directly at the counter. No online payment will be taken.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx),
                                    child: const Text('Done'),
                                  ),
                                ],
                              ),
                            ),
                    ),
                  ),
                )
              else if (_tablePayments.showOptionsMode == 'dropdown')
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: _blue, width: 1.4),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _effectiveTablePayment,
                      isExpanded: true,
                      items: _tablePayments.options
                          .map(
                            (opt) => DropdownMenuItem<String>(
                              value: opt.value,
                              enabled: opt.eligible,
                              child: Text(
                                opt.ineligibleReason ?? opt.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: _busy
                          ? null
                          : (next) {
                              if (next == null) return;
                              setState(() => _selectedTablePayment = next);
                            },
                    ),
                  ),
                )
              else
                Column(
                  children: _tablePayments.options.map((opt) {
                    final selected = opt.eligible && _effectiveTablePayment == opt.value;
                    final optIcon = switch (opt.id) {
                      'upi' => Icons.qr_code_rounded,
                      'cards' => Icons.credit_card_rounded,
                      'net_banking' => Icons.account_balance_rounded,
                      'wallets' => Icons.account_balance_wallet_rounded,
                      _ => Icons.payments_outlined,
                    };
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        onTap: _busy || !opt.eligible
                            ? null
                            : () => setState(() => _selectedTablePayment = opt.value),
                        borderRadius: BorderRadius.circular(13),
                        child: Opacity(
                          opacity: opt.eligible ? 1.0 : 0.55,
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: selected ? _blue : _border,
                                width: selected ? 1.8 : 1.0,
                              ),
                            ),
                            child: ListTile(
                              dense: true,
                              leading: Icon(
                                optIcon,
                                color: selected ? _blue : const Color(0xFF087D46),
                              ),
                              title: Text(
                                opt.title,
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                opt.ineligibleReason ?? opt.subtitle,
                                style: const TextStyle(fontSize: 11.5, color: _muted),
                              ),
                              trailing: Icon(
                                selected
                                    ? Icons.check_circle_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                color: selected ? _blue : _muted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              const SizedBox(height: 15),
              const Row(
                children: [
                  Icon(Icons.info_outline, color: _muted, size: 18),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Your order will be sent to the kitchen.',
                      style: TextStyle(color: _muted, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ],
          ],
        );

  // Customer identity remains separate from merchant login and guest checkout.
  Widget _login() {
    final restaurant = _data.restaurant;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(17, 16, 17, 16),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: _border),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0C064CF5),
                      blurRadius: 24,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: widget.avatar(
                        restaurant.logoUrl,
                        restaurant.name,
                        76,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Center(child: _PhoneIllustration()),
                    const SizedBox(height: 20),
                    _title(
                      _customer == null
                          ? 'Welcome to ${restaurant.name}'
                          : 'Your profile',
                      23,
                      centered: true,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Log in to track your orders and save your favourites.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _muted,
                        height: 1.4,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (_customer != null) ...[
                      _notice(
                        '${_customer!.name} • ${_customer!.phone}',
                        icon: Icons.verified_user_outlined,
                      ),
                      const SizedBox(height: 16),
                      _primary(
                        'My orders',
                        _busy ? null : _myOrders,
                        icon: Icons.receipt_long_outlined,
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => _authorize(() async {
                                if (_customer?.id != 'guest') {
                                  await _auth.signOut();
                                }
                                final prefs =
                                    await SharedPreferences.getInstance();
                                await prefs.remove(_guestKey);
                                if (mounted) {
                                  setState(() {
                                    _customer = null;
                                    _receipt = null;
                                    _appendToOrder = null;
                                    _orders = const [];
                                    _verify = null;
                                  });
                                }
                              }),
                        child: const Text('Sign out'),
                      ),
                    ] else ...[
                      const Text(
                        'Mobile number',
                        style: TextStyle(
                          color: _ink,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('table-phone'),
                        controller: _phone,
                        enabled: !_busy,
                        keyboardType: TextInputType.phone,
                        autofillHints: const [
                          AutofillHints.telephoneNumberNational,
                        ],
                        style: const TextStyle(color: _ink, fontSize: 14),
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(10),
                        ],
                        onChanged: (_) {
                          if (_verify != null) setState(() => _verify = null);
                        },
                        onSubmitted: (_) => _sendCode(),
                        decoration: _input(
                          'Enter mobile number',
                          prefix: const _IndiaDialCode(),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _primary(
                        _authBusy
                            ? 'Sending…'
                            : _verify == null
                            ? 'Send OTP'
                            : 'Enter OTP',
                        _busy || widget.preview
                            ? null
                            : _verify == null
                            ? _sendCode
                            : _showOtpSheet,
                        icon: Icons.arrow_forward_rounded,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'We’ll send a six-digit code on WhatsApp.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _muted, fontSize: 12),
                      ),
                      const SizedBox(height: 8),
                      if (_verify != null)
                        TextButton(
                          onPressed: _busy ? null : _sendCode,
                          child: const Text('Resend code'),
                        ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Color(0xFFB42318)),
                          ),
                        ),
                      const SizedBox(height: 18),
                      OutlinedButton(
                        onPressed: _busy ? null : () => _finishLogin(null),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _blue,
                          side: const BorderSide(color: _blue),
                          minimumSize: const Size.fromHeight(46),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('Continue as guest'),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: _notice(
            'Your table: ${widget.tableCode}',
            icon: Icons.table_restaurant_outlined,
          ),
        ),
      ],
    );
  }

  Future<void> _myOrders() async {
    final history = await CustomerStorefrontApiService().orderHistory(
      _data.restaurant.id,
    );
    if (!mounted) return;
    if (history.isNotEmpty) {
      _track(history.first);
      return;
    }
    if (_receipt != null) {
      _track(_receipt!);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'No orders yet. Explore the menu to place your first order.',
        ),
      ),
    );
  }

  Future<void> _loadOrders() async {
    if (_loadingOrders) return;
    setState(() => _loadingOrders = true);
    try {
      final api = CustomerStorefrontApiService();
      final history = await api.orderHistory(
        _data.restaurant.id,
      );
      if (!mounted) return;
      final candidates = history.isNotEmpty
          ? List<CustomerOrderTrackingModel>.from(history)
          : <CustomerOrderTrackingModel>[?_receipt];
      for (int i = 0; i < candidates.length; i++) {
        final item = candidates[i];
        final st = CustomerOrderStatus.resolve({'status': item.status});
        final isOpen = st != CustomerOrderStatus.completed &&
            st != CustomerOrderStatus.cancelled;
        if (isOpen && item.orderId.isNotEmpty) {
          final live = await api.refreshOrderTracking(item, _data.restaurant);
          if (live != null) {
            candidates[i] = live;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        if (candidates.isNotEmpty) {
          _orders = candidates;
          _receipt = candidates.first;
          if (_appendToOrder != null) {
            final updatedAppend = candidates
                .where((o) => o.orderId == _appendToOrder!.orderId)
                .firstOrNull;
            if (updatedAppend != null) {
              final s = CustomerOrderStatus.resolve({'status': updatedAppend.status});
              final done = s == CustomerOrderStatus.completed ||
                  s == CustomerOrderStatus.cancelled ||
                  updatedAppend.paymentStatus.trim().toLowerCase() == 'paid';
              _appendToOrder = done ? null : updatedAppend;
            }
          }
        }
      });
    } catch (_) {
      // Keep locally tracked orders when offline.
    } finally {
      if (mounted) setState(() => _loadingOrders = false);
    }
  }

  Widget _ordersPage() {
    final orders = _orders.isNotEmpty
        ? _orders
        : (_receipt != null ? [_receipt!] : const <CustomerOrderTrackingModel>[]);

    if (_loadingOrders && orders.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (orders.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.receipt_long_outlined,
                size: 46,
                color: _muted,
              ),
              const SizedBox(height: 12),
              _title('No orders yet', 17, centered: true),
              const SizedBox(height: 6),
              const Text(
                'Your placed table orders and live kitchen status will appear here.',
                textAlign: TextAlign.center,
                style: TextStyle(color: _muted, fontSize: 12.5),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: 190,
                child: _primary(
                  'Explore menu',
                  () => _go(_Page.menu),
                  icon: Icons.restaurant,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadOrders,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        itemCount: orders.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, index) {
          final order = orders[index];
          final resolved = CustomerOrderStatus.resolve({
            'status': order.status,
          });
          final totalQty = order.items.fold<int>(
            0,
            (sum, item) => sum + item.quantity,
          );
          final isCancelled = resolved == CustomerOrderStatus.cancelled;
          return _card(
            onTap: () => _track(order),
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        order.orderNumber,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: _ink,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isCancelled
                            ? const Color(0xFFFEE2E2)
                            : const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        resolved.label,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: isCancelled
                              ? const Color(0xFF991B1B)
                              : const Color(0xFF14532D),
                        ),
                      ),
                    ),
                  ],
                ),
                if (order.items.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    order.items
                        .map((i) => '${i.quantity}x ${i.name}')
                        .join(', '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: _muted,
                    ),
                  ),
                ],
                const Divider(height: 16, color: _border),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        '$totalQty ${totalQty == 1 ? 'item' : 'items'} • ${order.paymentMethod}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: _ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _money(order.grandTotal),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: _blue,
                      ),
                    ),
                  ],
                ),
                if (!isCancelled &&
                    resolved != CustomerOrderStatus.completed &&
                    order.paymentStatus.trim().toLowerCase() != 'paid') ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _track(order),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _ink,
                            side: const BorderSide(color: _border),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text(
                            'Track Order',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            setState(() {
                              _appendToOrder = order;
                              _receipt = order;
                              _page = _Page.menu;
                            });
                          },
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: const Text(
                            'Add New Item',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: _blue,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _cartBar() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 3, 12, 8),
    child: FilledButton(
      onPressed: () => _go(_Page.cart),
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      ),
      child: Row(
        children: [
          const Icon(Icons.shopping_cart_outlined, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$_count ${_count == 1 ? 'item' : 'items'} • ${_money(_bill.subtotal)}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const Text(
            'View cart',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 5),
          const Icon(Icons.arrow_forward, size: 17),
        ],
      ),
    ),
  );

  Widget _addControl(MenuItemModel item) {
    final line = _plainLine(item);
    if (line != null) return _stepper(line);
    return OutlinedButton(
      onPressed: _canOrder && _available(item) ? () => _choose(item) : null,
      style: OutlinedButton.styleFrom(
        side: const BorderSide(color: _blue),
        minimumSize: const Size(60, 33),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
      child: Text(
        _available(item) ? '+ ADD' : 'Sold out',
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11),
      ),
    );
  }

  Widget _stepper(StorefrontCartItem line) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xFFF6F8FE),
      border: Border.all(color: _border),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _stepButton(
          Icons.remove,
          'Remove one ${line.item.name}',
          _busy ? null : () => _quantity(line, -1),
        ),
        Text(
          '${line.quantity}',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        _stepButton(
          Icons.add,
          'Add one ${line.item.name}',
          _canOrder ? () => _quantity(line, 1) : null,
        ),
      ],
    ),
  );

  Widget _stepButton(IconData icon, String tooltip, VoidCallback? onTap) =>
      IconButton(
        onPressed: onTap,
        tooltip: tooltip,
        icon: Icon(icon, size: 16),
        color: _blue,
        style: IconButton.styleFrom(
          backgroundColor: const Color(0xFFE6EEFF),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
        constraints: const BoxConstraints.tightFor(width: 31, height: 36),
        padding: EdgeInsets.zero,
      );

  Widget _itemTitle(MenuItemModel item, {required int maxLines}) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (item.itemType.toLowerCase() != 'beverage') ...[
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: _DietaryMark(item),
        ),
        const SizedBox(width: 5),
      ],
      Expanded(
        child: Text(
          item.name,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800, height: 1.18),
        ),
      ),
    ],
  );

  Widget _amount(String label, double value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(child: bold ? _title(label, 19) : Text(label)),
        if (bold) _title(_money(value), 19) else Text(_money(value)),
      ],
    ),
  );

  Widget _title(String text, double size, {bool centered = false}) => Text(
    text,
    textAlign: centered ? TextAlign.center : null,
    style: TextStyle(
      fontSize: size,
      height: 1.14,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.35,
    ),
  );

  Widget _notice(String text, {IconData icon = Icons.info_outline}) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        decoration: BoxDecoration(
          color: _tint,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: _blue),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _primary(
    String label,
    VoidCallback? onPressed, {
    IconData? icon,
  }) => SizedBox(
    width: double.infinity,
    height: 46,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 7)],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ),
          if (icon != null) ...[
            const SizedBox(width: 7),
            const Icon(Icons.chevron_right, size: 20),
          ],
        ],
      ),
    ),
  );

  Widget _card({
    required Widget child,
    required EdgeInsetsGeometry padding,
    VoidCallback? onTap,
  }) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(13),
      border: Border.all(color: const Color(0xFFE8EDF4)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x080F172A),
          blurRadius: 6,
          offset: Offset(0, 2),
        ),
      ],
    ),
    child: Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: child),
    ),
  );

  InputDecoration _input(String hint, {Widget? prefix, bool filled = false}) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: _border),
    );
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: _muted, fontSize: 13),
      prefixIcon: prefix,
      fillColor: const Color(0xFFF1F4F8),
      filled: filled,
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
      border: border,
      enabledBorder: border,
    );
  }

  String _productImage(MenuItemModel item) => item.imageUrl.trim().isNotEmpty
      ? item.imageUrl
      : (item.images.isEmpty ? '' : item.images.first);

  Widget _photo(MenuItemModel item, double radius) => PosProductMediaBox(
    key: ValueKey('qr-media-${item.id}'),
    item: item,
    borderRadius: BorderRadius.circular(radius),
    autoPlayVideo: _page == _Page.menu || _page == _Page.home,
    autoSlide: true,
    showDots: item.videoUrl.trim().isNotEmpty,
    isMini: false,
    independentPlayback: true,
    onTap: () => _showDetails(item),
  );

  Widget _image(String path) {
    const fallback = ColoredBox(
      color: Color(0xFFEDF2F8),
      child: Center(child: Icon(Icons.restaurant, color: _muted)),
    );
    if (path.trim().isEmpty) return fallback;
    return BannerResolvedImage(
      imageUrl: path,
      fallback: fallback,
      fit: BoxFit.cover,
    );
  }
}

class _DietaryMark extends StatelessWidget {
  final MenuItemModel item;
  const _DietaryMark(this.item);

  @override
  Widget build(BuildContext context) {
    final color = item.isVeg
        ? const Color(0xFF087D46)
        : const Color(0xFFC82E38);
    return Semantics(
      label: item.itemType,
      child: Container(
        width: 12,
        height: 12,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: color),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
      ),
    );
  }
}

class _IndiaDialCode extends StatelessWidget {
  const _IndiaDialCode();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(horizontal: 12),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 19,
          height: 12,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: ColoredBox(color: Color(0xFFFF9A38))),
                  Expanded(child: ColoredBox(color: Color(0xFFFFFFFF))),
                  Expanded(child: ColoredBox(color: Color(0xFF138808))),
                ],
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0xFF223B78),
                  shape: BoxShape.circle,
                ),
                child: SizedBox(width: 3, height: 3),
              ),
            ],
          ),
        ),
        SizedBox(width: 7),
        Text('+91', style: TextStyle(fontWeight: FontWeight.w700)),
        SizedBox(width: 9),
        SizedBox(
          height: 20,
          width: 1,
          child: ColoredBox(color: Color(0xFFD7DFEB)),
        ),
      ],
    ),
  );
}

class _PhoneIllustration extends StatelessWidget {
  const _PhoneIllustration();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 162,
    height: 121,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Align(
          alignment: const Alignment(0, 0.8),
          child: Container(
            width: 157,
            height: 62,
            decoration: BoxDecoration(
              color: const Color(0xFFE6EEFF),
              borderRadius: BorderRadius.circular(38),
            ),
          ),
        ),
        Transform.rotate(
          angle: 0.17,
          child: Container(
            width: 63,
            height: 108,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: const Color(0xFF064CF5), width: 3),
              borderRadius: BorderRadius.circular(13),
              boxShadow: const [
                BoxShadow(color: Color(0x33064CF5), offset: Offset(4, 2)),
              ],
            ),
            child: const Center(
              child: CircleAvatar(
                backgroundColor: Color(0xFF064CF5),
                child: Icon(Icons.check_rounded, color: Colors.white),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
