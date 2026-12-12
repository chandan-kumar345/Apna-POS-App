import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../../core/database/database_service.dart';
import '../../../core/models/coupon_model.dart';
import '../../../core/services/coupon_service.dart';
import '../../storefront/models/storefront_model.dart';
import '../../storefront/screens/customer_storefront_screen.dart';
import '../domain/banner_templates.dart';
import '../domain/coupon_engine.dart';
import '../widgets/offer_graphics.dart';
import 'coupon_redemption_report_screen.dart';
import 'create_banner_wizard_screen.dart';
import 'create_coupon_wizard_screen.dart';

class CouponManagementScreen extends StatefulWidget {
  final int initialTab;

  const CouponManagementScreen({super.key, this.initialTab = 0});

  @override
  State<CouponManagementScreen> createState() => _CouponManagementScreenState();
}

class _CouponManagementScreenState extends State<CouponManagementScreen> {
  static const Color _primaryBlue = OfferUiTokens.primaryBlue;
  static const Color _inkDark = OfferUiTokens.inkDark;
  static const Color _inkMuted = OfferUiTokens.inkMuted;
  static const Color _cardBorder = OfferUiTokens.pillBorder;

  static final DateFormat _shortDate = DateFormat('dd MMM');

  final _couponService = CouponService();
  final _db = DatabaseService();
  final _couponSearchCtrl = TextEditingController();
  final _bannerSearchCtrl = TextEditingController();

  late int _selectedMainTab; // 0: Coupons & Offers, 1: Profile Banners
  bool _isLoading = true;
  List<CouponModel> _coupons = [];

  // Coupons filters & sorting
  String _couponStatusFilter = 'all'; // 'all' | 'active' | 'scheduled' | 'expired' | 'paused'
  String _offerTypeFilter = 'all';
  String _channelFilter = 'all'; // 'all' | 'online' | 'table_qr' | 'pos'
  String _sortBy = 'newest'; // 'newest' | 'most_used' | 'highest_value'
  String _couponSearch = '';

  // Banner filters
  String _bannerStatusFilter = 'all'; // 'all' | 'active' | 'scheduled' | 'expired' | 'draft'
  String _bannerSearch = '';

  @override
  void initState() {
    super.initState();
    _selectedMainTab = widget.initialTab.clamp(0, 1);
    _coupons = List.from(_couponService.cachedCoupons);
    _isLoading = _coupons.isEmpty;
    _loadData();
  }

  @override
  void dispose() {
    _couponSearchCtrl.dispose();
    _bannerSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    if (_coupons.isEmpty) {
      setState(() => _isLoading = true);
    }
    try {
      _db.syncBannersFromCloud().then((_) {
        if (mounted) setState(() {});
      }).catchError((_) {});
      _db.syncRestaurantSettingsFromCloud().then((_) {
        if (mounted) setState(() {});
      }).catchError((_) {});

      final res = await _couponService.getCoupons(limit: 100);
      if (mounted) {
        setState(() {
          _coupons = res.coupons;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  OfferLifecycleStats get _couponStats =>
      CouponEngine.computeCouponStats(_coupons);

  OfferLifecycleStats get _bannerStats =>
      CouponEngine.computeBannerStats(_db.storefrontBanners);

  List<CouponModel> get _filteredCoupons {
    final q = _couponSearch.trim().toLowerCase();
    final filtered = _coupons.where((c) {
      final status = c.lifecycleStatus;
      if (_couponStatusFilter == 'active' && status != CouponLifecycleStatus.active) {
        return false;
      }
      if (_couponStatusFilter == 'scheduled' && status != CouponLifecycleStatus.scheduled) {
        return false;
      }
      if (_couponStatusFilter == 'expired' && status != CouponLifecycleStatus.expired) {
        return false;
      }
      if (_couponStatusFilter == 'paused' && status != CouponLifecycleStatus.paused) {
        return false;
      }

      if (_offerTypeFilter != 'all' && c.normalizedType != _offerTypeFilter) {
        return false;
      }
      if (_channelFilter == 'online' && !c.allowOnlineOrders) return false;
      if (_channelFilter == 'table_qr' && !c.allowTableQrOrders) return false;
      if (_channelFilter == 'pos' && !c.allowPosOrders) return false;

      if (q.isNotEmpty) {
        final matchCode = c.code.toLowerCase().contains(q);
        final matchTitle = c.title.toLowerCase().contains(q);
        final matchDesc = c.description.toLowerCase().contains(q);
        if (!matchCode && !matchTitle && !matchDesc) return false;
      }
      return true;
    }).toList();

    if (_sortBy == 'most_used') {
      filtered.sort((a, b) => b.totalTimesUsed.compareTo(a.totalTimesUsed));
    } else if (_sortBy == 'highest_value') {
      filtered.sort((a, b) => b.discountValue.compareTo(a.discountValue));
    }
    return filtered;
  }

  List<StorefrontBanner> get _filteredBanners {
    final q = _bannerSearch.trim().toLowerCase();
    return _db.storefrontBanners.where((b) {
      final status = b.lifecycleStatus;
      if (_bannerStatusFilter == 'active' && status != BannerLifecycleStatus.active) {
        return false;
      }
      if (_bannerStatusFilter == 'scheduled' && status != BannerLifecycleStatus.scheduled) {
        return false;
      }
      if (_bannerStatusFilter == 'expired' && status != BannerLifecycleStatus.expired) {
        return false;
      }
      if (_bannerStatusFilter == 'draft' && status != BannerLifecycleStatus.draft) {
        return false;
      }
      if (q.isNotEmpty) {
        final inHead = b.headline.toLowerCase().contains(q);
        final inSub = b.subtitle.toLowerCase().contains(q);
        final inDisc = (b.discountText ?? '').toLowerCase().contains(q);
        final inCode = (b.couponCode ?? '').toLowerCase().contains(q);
        if (!inHead && !inSub && !inDisc && !inCode) return false;
      }
      return true;
    }).toList();
  }

  void _openCouponWizard([CouponModel? coupon]) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CreateCouponWizardScreen(
          existingCoupon: coupon,
          onSaved: _loadData,
        ),
      ),
    );
  }

  void _openBannerWizard([StorefrontBanner? banner]) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CreateBannerWizardScreen(
          existingBanner: banner,
          availableCoupons: _coupons.where((c) => c.isCurrentlyActive).toList(),
          onSave: (savedBanner) async {
            await _db.saveStorefrontBanner(savedBanner);
            if (mounted) {
              setState(() {});
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Banner "${savedBanner.headline}" published!'),
                  backgroundColor: _primaryBlue,
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }
          },
        ),
      ),
    );
  }

  void _openStorefrontPreview({String? tableCode}) {
    final slug = _db.restaurant?.storefrontSlug.isNotEmpty == true
        ? _db.restaurant!.storefrontSlug
        : 'pizza-47';
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CustomerStorefrontScreen(
          slug: slug,
          isPreviewMode: true,
          tableCode: tableCode,
        ),
      ),
    );
  }

  Future<void> _toggleCouponStatus(CouponModel coupon) async {
    final prev = coupon.isActive;
    setState(() {
      final idx = _coupons.indexWhere((c) => c.id == coupon.id);
      if (idx != -1) {
        _coupons[idx] = _coupons[idx].copyWith(isActive: !prev);
      }
    });
    try {
      await _couponService.toggleCoupon(coupon.id);
    } catch (e) {
      if (mounted) {
        setState(() {
          final idx = _coupons.indexWhere((c) => c.id == coupon.id);
          if (idx != -1) {
            _coupons[idx] = _coupons[idx].copyWith(isActive: prev);
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error updating status: $e'), backgroundColor: Colors.red.shade700),
        );
      }
    }
  }

  Future<void> _deleteCoupon(CouponModel coupon) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => OfferThemeScope(
        child: AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text(
            'Delete Coupon',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _inkDark),
          ),
          content: Text(
            'Delete coupon "${coupon.code}" permanently?',
            style: const TextStyle(fontSize: 13, color: _inkMuted),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;

    final prev = List<CouponModel>.from(_coupons);
    setState(() => _coupons.removeWhere((c) => c.id == coupon.id));
    try {
      await _couponService.deleteCoupon(coupon.id);
    } catch (e) {
      if (mounted) {
        setState(() => _coupons = prev);
      }
    }
  }

  Future<void> _deleteBanner(StorefrontBanner banner) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => OfferThemeScope(
        child: AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text(
            'Delete Banner',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _inkDark),
          ),
          content: Text(
            'Remove banner "${banner.headline}"?',
            style: const TextStyle(fontSize: 13, color: _inkMuted),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await _db.deleteStorefrontBanner(banner.id);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBannersTab = _selectedMainTab == 1;

    return OfferThemeScope(
      child: Scaffold(
        backgroundColor: OfferUiTokens.pageBgTop,
        body: OfferResponsiveBody(
          maxWidth: 540,
          child: SafeArea(
            child: Column(
              children: [
                _buildTopBar(isBannersTab),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _loadData,
                    color: _primaryBlue,
                    child: CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      ),
                      slivers: [
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                            child: Column(
                              children: [
                                _buildBoostSalesHeroBanner(),
                                const SizedBox(height: 11),
                                _buildSegmentedSwitcher(),
                                const SizedBox(height: 11),
                              ],
                            ),
                          ),
                        ),
                        if (!isBannersTab)
                          ..._buildCouponsSlivers()
                        else
                          ..._buildBannersSlivers(),
                        const SliverToBoxAdapter(child: SizedBox(height: 24)),
                      ],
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

  // ===========================================================================
  // TOP HEADER BAR (Shared across Coupons & Offers + Profile Banners tabs)
  // ===========================================================================
  Widget _buildTopBar(bool isBannersTab) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Row(
        children: [
          OfferCircleHeaderButton(
            icon: Icons.arrow_back_rounded,
            onTap: () => Navigator.pop(context),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Coupons & Banners',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    color: _inkDark,
                    letterSpacing: -0.3,
                  ),
                ),
                Text(
                  'Manage offers & profile banners',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: _inkMuted,
                  ),
                ),
              ],
            ),
          ),
          Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              onTap: () {
                if (isBannersTab) {
                  _openBannerWizard();
                } else {
                  _openCouponWizard();
                }
              },
              customBorder: const CircleBorder(),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const RadialGradient(
                    center: Alignment(-0.3, -0.35),
                    radius: 0.9,
                    colors: [
                      Color(0xFF4CA1FF),
                      Color(0xFF1472FF),
                      Color(0xFF064ED6),
                    ],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.35),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: _primaryBlue.withValues(alpha: 0.38),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(Icons.add_rounded, color: Colors.white, size: 22),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // HERO BANNER CARD ("Boost Your Sales")
  // ===========================================================================
  Widget _buildBoostSalesHeroBanner() => const OfferHeroSalesBanner();

  // ===========================================================================
  // TOP SEGMENTED TABS (Coupons & Offers | Profile Banners)
  // ===========================================================================
  Widget _buildSegmentedSwitcher() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: OfferUiTokens.pillDecoration(radius: 28),
      child: Row(
        children: [
          Expanded(
            child: _buildTabPill(
              index: 0,
              icon: Icons.local_offer_outlined,
              label: 'Coupons & Offers',
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _buildTabPill(
              index: 1,
              icon: Icons.photo_library_outlined,
              label: 'Profile Banners',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabPill({
    required int index,
    required IconData icon,
    required String label,
  }) {
    final selected = _selectedMainTab == index;
    return InkWell(
      onTap: () => setState(() => _selectedMainTab = index),
      borderRadius: BorderRadius.circular(24),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 9.5, horizontal: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: selected ? OfferUiTokens.primaryCtaGradient : null,
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: _primaryBlue.withValues(alpha: 0.25),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
          color: selected ? null : Colors.transparent,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected ? Colors.white : const Color(0xFF475569),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: selected ? Colors.white : const Color(0xFF334155),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildKpiStatsRow({
    required OfferLifecycleStats stats,
    required String activeFilter,
    required ValueChanged<String> onSelect,
    required IconData totalIcon,
  }) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            _StatKpiTile(
              label: 'Total',
              value: stats.total,
              icon: totalIcon,
              haloColor: const Color(0xFFDCEBFF),
              badgeGradient: const [Color(0xFF2888FF), Color(0xFF0A5BE0)],
              iconColor: Colors.white,
              bgTint: Colors.white,
              borderTint: const Color(0xFFDCE6F5),
              selected: activeFilter == 'all',
              onTap: () => onSelect('all'),
            ),
            const SizedBox(width: 8),
            _StatKpiTile(
              label: 'Active',
              value: stats.active,
              icon: Icons.check_rounded,
              haloColor: const Color(0xFFD2F5E0),
              badgeGradient: const [Color(0xFF22C55E), Color(0xFF15803D)],
              iconColor: Colors.white,
              bgTint: const Color(0xFFF1FCF5),
              borderTint: const Color(0xFFD0F4DE),
              selected: activeFilter == 'active',
              onTap: () => onSelect('active'),
            ),
            const SizedBox(width: 8),
            _StatKpiTile(
              label: 'Scheduled',
              value: stats.scheduled,
              icon: Icons.calendar_today_rounded,
              haloColor: const Color(0xFFFFE6C2),
              badgeGradient: const [Color(0xFFFB923C), Color(0xFFEA580C)],
              iconColor: Colors.white,
              bgTint: const Color(0xFFFFF8ED),
              borderTint: const Color(0xFFFDE68A),
              selected: activeFilter == 'scheduled',
              onTap: () => onSelect('scheduled'),
            ),
            const SizedBox(width: 8),
            _StatKpiTile(
              label: 'Expired',
              value: stats.expired,
              icon: Icons.schedule_rounded,
              haloColor: const Color(0xFFFFD6DF),
              badgeGradient: const [Color(0xFFFB4D6A), Color(0xFFE11D48)],
              iconColor: Colors.white,
              bgTint: const Color(0xFFFFF2F5),
              borderTint: const Color(0xFFFECACA),
              selected: activeFilter == 'expired',
              onTap: () => onSelect('expired'),
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // TAB 0: COUPONS & OFFERS SLIVERS (Panel 1)
  // ===========================================================================
  List<Widget> _buildCouponsSlivers() {
    final stats = _couponStats;
    final filtered = _filteredCoupons;

    return [
      _buildKpiStatsRow(
        stats: stats,
        activeFilter: _couponStatusFilter,
        onSelect: (val) => setState(() => _couponStatusFilter = val),
        totalIcon: Icons.local_offer_rounded,
      ),

      // Search Bar + Filter Button + Filter Chips
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _SearchInputBar(
                      controller: _couponSearchCtrl,
                      hintText: 'Search by coupon code or title...',
                      onChanged: (v) => setState(() => _couponSearch = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _FilterIconButton(
                    hasActiveFilters: _offerTypeFilter != 'all' ||
                        _channelFilter != 'all' ||
                        _sortBy != 'newest',
                    onTap: _openCouponFilterSheet,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _buildStatusFilterBar([
                _FilterCountChip(
                  label: 'All (${stats.total})',
                  selected: _couponStatusFilter == 'all',
                  onTap: () => setState(() => _couponStatusFilter = 'all'),
                ),
                _FilterCountChip(
                  label: 'Active (${stats.active})',
                  selected: _couponStatusFilter == 'active',
                  onTap: () => setState(() => _couponStatusFilter = 'active'),
                ),
                _FilterCountChip(
                  label: 'Scheduled (${stats.scheduled})',
                  selected: _couponStatusFilter == 'scheduled',
                  onTap: () => setState(() => _couponStatusFilter = 'scheduled'),
                ),
                _FilterCountChip(
                  label: 'Expired (${stats.expired})',
                  selected: _couponStatusFilter == 'expired',
                  onTap: () => setState(() => _couponStatusFilter = 'expired'),
                ),
                if (stats.paused > 0)
                  _FilterCountChip(
                    label: 'Paused (${stats.paused})',
                    selected: _couponStatusFilter == 'paused',
                    onTap: () => setState(() => _couponStatusFilter = 'paused'),
                  ),
              ]),
            ],
          ),
        ),
      ),

      // Coupon Cards List / Empty State
      if (_isLoading)
        const SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CircularProgressIndicator(color: _primaryBlue)),
        )
      else if (filtered.isEmpty)
        SliverToBoxAdapter(
          child: _buildEmptyCouponsState(),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.separated(
            itemCount: filtered.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) => _buildCouponRowCard(filtered[index]),
          ),
        ),
    ];
  }

  Widget _buildCouponRowCard(CouponModel coupon) {
    final status = coupon.lifecycleStatus;
    final titleText = coupon.title.trim().isNotEmpty
        ? coupon.title.trim()
        : coupon.formattedDiscount;
    final subtitleText = coupon.description.trim().isNotEmpty
        ? coupon.description.trim()
        : 'Use code ${coupon.code}';
    final dateText = _formatDateRange(coupon.startDate, coupon.endDate);

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: () => _openCouponDetailSheet(coupon),
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: OfferUiTokens.pillDecoration(radius: 18),
          child: Row(
            children: [
              OfferListIconBadge(
                offerType: coupon.discountType,
                size: 52,
              ),
              const SizedBox(width: 12),

              // Details Column
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            titleText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: _inkDark,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        OfferStatusPill.fromCoupon(status),
                      ],
                    ),
                    if (coupon.isFeedbackExclusive) ...[
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEAF2FF),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF9AC5FF)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.verified_user_rounded, size: 10.5, color: _primaryBlue),
                            SizedBox(width: 4),
                            Text(
                              'Feedback & Review Only',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: _primaryBlue,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 2.5),
                    Text(
                      subtitleText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: _inkMuted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 7,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.calendar_today_rounded,
                              size: 11.5,
                              color: _inkMuted,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              dateText,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: _inkMuted,
                              ),
                            ),
                          ],
                        ),
                        InkWell(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: coupon.code));
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Copied code ${coupon.code}'),
                                duration: const Duration(seconds: 1),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          },
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEEF4FF),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              coupon.code,
                              style: const TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: _primaryBlue,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 3),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFF94A3B8), size: 20),
            ],
          ),
        ),
      ),
    );
  }

  /// Renders status filter pills on one non-wrapping horizontal row.
  Widget _buildStatusFilterBar(List<Widget> chips) {
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < chips.length; i++) ...[
              if (i > 0) const SizedBox(width: 5),
              chips[i],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyOfferState({
    required String assetPath,
    required double assetHeight,
    required IconData fallbackIcon,
    required String title,
    required String subtitle,
    required String ctaLabel,
    required VoidCallback onCtaTap,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          Image.asset(
            assetPath,
            height: assetHeight,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => Icon(
              fallbackIcon,
              size: 46,
              color: _primaryBlue,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _inkDark),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11.5, color: _inkMuted),
          ),
          const SizedBox(height: 11),
          ElevatedButton.icon(
            onPressed: onCtaTap,
            icon: const Icon(Icons.add_rounded, size: 16, color: Colors.white),
            label: Text(
              ctaLabel,
              style: const TextStyle(fontSize: 12.5, color: Colors.white, fontWeight: FontWeight.w800),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: _primaryBlue,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyCouponsState() {
    return _buildEmptyOfferState(
      assetPath: BannerTemplateCatalog.storefront3dAsset,
      assetHeight: 74,
      fallbackIcon: Icons.local_offer_outlined,
      title: 'No coupons matching this filter',
      subtitle: 'Create percentage, flat, BOGO, free gift, or custom offers to boost sales.',
      ctaLabel: 'Create First Coupon',
      onCtaTap: () => _openCouponWizard(),
    );
  }

  // ===========================================================================
  // TAB 1: PROFILE BANNERS SLIVERS (Shown inline in lower section)
  // ===========================================================================
  List<Widget> _buildBannersSlivers() {
    final stats = _bannerStats;
    final banners = _filteredBanners;

    return [
      _buildKpiStatsRow(
        stats: stats,
        activeFilter: _bannerStatusFilter,
        onSelect: (val) => setState(() => _bannerStatusFilter = val),
        totalIcon: Icons.photo_library_rounded,
      ),

      // Search + Inline Preview + Status Filter Chips
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _SearchInputBar(
                      controller: _bannerSearchCtrl,
                      hintText: 'Search banners by title or coupon...',
                      onChanged: (v) => setState(() => _bannerSearch = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Tooltip(
                    message: 'Preview Profile',
                    child: Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        onTap: _openStorefrontPreview,
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: OfferUiTokens.pillDecoration(radius: 14),
                          child: const Icon(
                            Icons.remove_red_eye_rounded,
                            size: 19,
                            color: _primaryBlue,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _buildStatusFilterBar([
                _FilterCountChip(
                  label: 'All (${stats.total})',
                  selected: _bannerStatusFilter == 'all',
                  onTap: () => setState(() => _bannerStatusFilter = 'all'),
                ),
                _FilterCountChip(
                  label: 'Active (${stats.active})',
                  selected: _bannerStatusFilter == 'active',
                  onTap: () => setState(() => _bannerStatusFilter = 'active'),
                ),
                _FilterCountChip(
                  label: 'Scheduled (${stats.scheduled})',
                  selected: _bannerStatusFilter == 'scheduled',
                  onTap: () => setState(() => _bannerStatusFilter = 'scheduled'),
                ),
                _FilterCountChip(
                  label: 'Expired (${stats.expired})',
                  selected: _bannerStatusFilter == 'expired',
                  onTap: () => setState(() => _bannerStatusFilter = 'expired'),
                ),
                if (stats.paused > 0)
                  _FilterCountChip(
                    label: 'Drafts (${stats.paused})',
                    selected: _bannerStatusFilter == 'draft',
                    onTap: () => setState(() => _bannerStatusFilter = 'draft'),
                  ),
              ]),
            ],
          ),
        ),
      ),

      // Banner List
      if (banners.isEmpty)
        SliverToBoxAdapter(
          child: _buildEmptyBannersState(),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.separated(
            itemCount: banners.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) => _buildProfileBannerCard(banners[index]),
          ),
        ),
    ];
  }

  Widget _buildProfileBannerCard(StorefrontBanner banner) {
    final status = banner.lifecycleStatus;
    final dateText = _formatDateRange(banner.startDate, banner.endDate);

    return Container(
      padding: const EdgeInsets.all(9),
      decoration: OfferUiTokens.pillDecoration(radius: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Left: Visual Banner Card with real food graphic
          Expanded(
            flex: 12,
            child: BannerArtworkCard(
              banner: banner,
              height: 78,
              borderRadius: 13,
              compact: true,
              onTap: () => _openBannerWizard(banner),
            ),
          ),
          const SizedBox(width: 9),

          // Right: Status + Menu + Date Range
          Expanded(
            flex: 8,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(child: OfferStatusPill.fromBanner(status)),
                    Theme(
                      data: Theme.of(context).copyWith(
                        cardColor: Colors.white,
                        canvasColor: Colors.white,
                      ),
                      child: PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 150),
                        color: Colors.white,
                        elevation: 8,
                        icon: const Icon(Icons.more_vert_rounded, size: 17, color: _inkMuted),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                          side: const BorderSide(color: _cardBorder),
                        ),
                        onSelected: (action) async {
                          if (action == 'edit') {
                            _openBannerWizard(banner);
                          } else if (action == 'preview') {
                            _openStorefrontPreview();
                          } else if (action == 'preview_table_qr') {
                            _openStorefrontPreview(tableCode: 'T01');
                          } else if (action == 'toggle') {
                            await _db.toggleStorefrontBanner(banner.id);
                            if (mounted) setState(() {});
                          } else if (action == 'delete') {
                            await _deleteBanner(banner);
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'edit',
                            child: Text(
                              'Edit Banner',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _inkDark),
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'preview',
                            child: Text(
                              'Preview Online Store',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _inkDark),
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'preview_table_qr',
                            child: Text(
                              'Preview Table QR Profile',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _inkDark),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'toggle',
                            child: Text(
                              banner.isActive ? 'Move to Draft' : 'Publish Live',
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _inkDark),
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'delete',
                            child: Text(
                              'Delete',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFFDC2626)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(Icons.calendar_today_rounded, size: 11, color: _inkMuted),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        dateText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: _inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    if (banner.showInOnlineStore)
                      _buildBannerProfilePill(
                        Icons.storefront_rounded,
                        'Online Store',
                      ),
                    if (banner.showInTableQr)
                      _buildBannerProfilePill(
                        Icons.qr_code_2_rounded,
                        'Table QR',
                      ),
                    if ((banner.couponCode ?? '').isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF4FF),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          banner.couponCode!,
                          style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            color: _primaryBlue,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBannerProfilePill(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 9.5, color: _inkMuted),
          const SizedBox(width: 3),
          Text(
            label,
            style: const TextStyle(
              fontSize: 8.5,
              fontWeight: FontWeight.w700,
              color: _inkMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyBannersState() {
    return _buildEmptyOfferState(
      assetPath: BannerTemplateCatalog.gift3dAsset,
      assetHeight: 70,
      fallbackIcon: Icons.view_carousel_rounded,
      title: 'No promotional banners yet',
      subtitle: 'Pick a studio template and publish rich visual promotions to your Business Profile.',
      ctaLabel: 'Create First Banner',
      onCtaTap: () => _openBannerWizard(),
    );
  }

  // ===========================================================================
  // COUPON DETAIL & FILTER BOTTOM SHEETS
  // ===========================================================================
  void _openCouponDetailSheet(CouponModel coupon) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return OfferThemeScope(
          child: StatefulBuilder(
            builder: (ctx, setSheetState) {
              final current = _coupons.firstWhere(
                (c) => c.id == coupon.id,
                orElse: () => coupon,
              );
              return SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: const Color(0xFFCBD5E1),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          OfferListIconBadge(offerType: current.discountType, size: 46),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        current.title.isNotEmpty
                                            ? current.title
                                            : current.formattedDiscount,
                                        style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w800,
                                          color: _inkDark,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    OfferStatusPill.fromCoupon(current.lifecycleStatus),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  current.description.isNotEmpty
                                      ? current.description
                                      : current.formattedDiscount,
                                  style: const TextStyle(fontSize: 11.5, color: _inkMuted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          _DetailBadge(Icons.confirmation_number_rounded, 'Code: ${current.code}'),
                          _DetailBadge(
                            Icons.redeem_rounded,
                            'Used: ${current.totalTimesUsed} / ${current.totalUsageLimit > 0 ? current.totalUsageLimit : "∞"}',
                          ),
                          if (current.minCartAmount > 0)
                            _DetailBadge(
                              Icons.shopping_bag_outlined,
                              'Min Cart: ₹${current.minCartAmount.toStringAsFixed(0)}',
                            ),
                          _DetailBadge(
                            Icons.calendar_today_rounded,
                            _formatDateRange(current.startDate, current.endDate),
                          ),
                          if (current.isFeedbackExclusive)
                            const _DetailBadge(
                              Icons.verified_user_rounded,
                              'Feedback & Review Only (Hidden Publicly)',
                            )
                          else if (current.showInProfile)
                            _DetailBadge(
                              Icons.visibility_rounded,
                              current.displayPosition == 'top_banner'
                                  ? 'Profile: Top Highlight'
                                  : 'Profile: Offers Section',
                            ),
                          if (current.allowOnlineOrders)
                            const _DetailBadge(Icons.shopping_cart_outlined, 'Online Orders'),
                          if (current.allowTableQrOrders)
                            const _DetailBadge(Icons.qr_code_2_rounded, 'Table QR'),
                        ],
                      ),
                      const SizedBox(height: 14),

                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFE),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: _cardBorder),
                        ),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Coupon Enabled',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _inkDark),
                              ),
                            ),
                            CupertinoSwitch(
                              value: current.isActive,
                              activeTrackColor: _primaryBlue,
                              onChanged: (_) async {
                                await _toggleCouponStatus(current);
                                setSheetState(() {});
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => CouponRedemptionReportScreen(coupon: current),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.analytics_outlined, size: 16, color: _primaryBlue),
                              label: const Text(
                                'Redemptions',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _primaryBlue),
                              ),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: _cardBorder),
                                padding: const EdgeInsets.symmetric(vertical: 11),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                _openCouponWizard(current);
                              },
                              icon: const Icon(Icons.edit_rounded, size: 16, color: Colors.white),
                              label: const Text(
                                'Edit',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.white),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _primaryBlue,
                                padding: const EdgeInsets.symmetric(vertical: 11),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Delete Coupon',
                            icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
                            onPressed: () {
                              Navigator.pop(ctx);
                              _deleteCoupon(current);
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  void _openCouponFilterSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return OfferThemeScope(
          child: StatefulBuilder(
            builder: (ctx, setSheetState) {
              Widget chipPill(String label, bool sel, VoidCallback onTap) {
                return InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(20),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: sel ? _primaryBlue : Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: sel ? _primaryBlue : _cardBorder),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x080F172A),
                          blurRadius: 6,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: sel ? Colors.white : _inkDark,
                      ),
                    ),
                  ),
                );
              }

              return SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: const Color(0xFFCBD5E1),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Filter & Sort Offers',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _inkDark),
                          ),
                          TextButton(
                            onPressed: () {
                              setState(() {
                                _offerTypeFilter = 'all';
                                _channelFilter = 'all';
                                _sortBy = 'newest';
                              });
                              Navigator.pop(ctx);
                            },
                            child: const Text(
                              'Reset',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _primaryBlue),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text('Offer Type', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _inkMuted)),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final t in const [
                            ('all', 'All Types'),
                            ('percentage', 'Percentage'),
                            ('flat', 'Flat'),
                            ('free_gift', 'Free Gift'),
                            ('bogo', 'BOGO'),
                            ('promotional', 'Promotional'),
                            ('custom', 'Custom'),
                          ])
                            chipPill(t.$2, _offerTypeFilter == t.$1, () {
                              setState(() => _offerTypeFilter = t.$1);
                              setSheetState(() {});
                            }),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text('Order Channel', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _inkMuted)),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final ch in const [
                            ('all', 'All Channels'),
                            ('online', 'Online Orders'),
                            ('table_qr', 'Table QR'),
                            ('pos', 'POS Counter'),
                          ])
                            chipPill(ch.$2, _channelFilter == ch.$1, () {
                              setState(() => _channelFilter = ch.$1);
                              setSheetState(() {});
                            }),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text('Sort By', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _inkMuted)),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final s in const [
                            ('newest', 'Newest'),
                            ('most_used', 'Most Redeemed'),
                            ('highest_value', 'Highest Discount'),
                          ])
                            chipPill(s.$2, _sortBy == s.$1, () {
                              setState(() => _sortBy = s.$1);
                              setSheetState(() {});
                            }),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  String _formatDateRange(DateTime? start, DateTime? end) {
    if (start == null && end == null) return 'No Expiry';
    if (start != null && end != null) {
      return '${_shortDate.format(start)} - ${_shortDate.format(end)}';
    }
    if (end != null) return 'Till ${_shortDate.format(end)}';
    return 'From ${_shortDate.format(start!)}';
  }
}

class _StatKpiTile extends StatelessWidget {
  final String label;
  final int value;
  final IconData icon;
  final Color haloColor;
  final List<Color> badgeGradient;
  final Color iconColor;
  final Color bgTint;
  final Color borderTint;
  final bool selected;
  final VoidCallback onTap;

  const _StatKpiTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.haloColor,
    required this.badgeGradient,
    required this.iconColor,
    required this.bgTint,
    required this.borderTint,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
          decoration: BoxDecoration(
            color: bgTint,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? OfferUiTokens.primaryBlue : borderTint,
              width: selected ? 1.6 : 1.0,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0B0F172A),
                blurRadius: 10,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Double-ring glossy 3D badge matching HD reference
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: haloColor,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: badgeGradient,
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.45),
                        width: 0.9,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: badgeGradient.last.withValues(alpha: 0.30),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Icon(icon, color: iconColor, size: 14),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$value',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: OfferUiTokens.inkDark,
                  height: 1.0,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: OfferUiTokens.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchInputBar extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;

  const _SearchInputBar({
    required this.controller,
    required this.hintText,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      decoration: OfferUiTokens.pillDecoration(radius: 22),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        style: OfferUiTokens.inputTextStyle(fontSize: 12),
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: const TextStyle(
            fontSize: 12,
            color: Color(0xFF94A3B8),
            fontWeight: FontWeight.w500,
          ),
          prefixIcon: const Icon(Icons.search_rounded, size: 19, color: Color(0xFF475569)),
          suffixIcon: controller.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close_rounded, size: 16, color: Color(0xFF64748B)),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                )
              : null,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        ),
      ),
    );
  }
}

class _FilterIconButton extends StatelessWidget {
  final bool hasActiveFilters;
  final VoidCallback onTap;

  const _FilterIconButton({required this.hasActiveFilters, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 44,
          height: 44,
          decoration: OfferUiTokens.pillDecoration(
            radius: 14,
            borderColor: hasActiveFilters ? OfferUiTokens.primaryBlue : OfferUiTokens.pillBorder,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Icon(Icons.filter_alt_outlined, size: 18, color: OfferUiTokens.primaryBlue),
              if (hasActiveFilters)
                Positioned(
                  top: 7,
                  right: 7,
                  child: Container(
                    width: 6.5,
                    height: 6.5,
                    decoration: const BoxDecoration(
                      color: Color(0xFFEF4444),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterCountChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterCountChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 9.5, vertical: 5.5),
        decoration: BoxDecoration(
          color: selected ? OfferUiTokens.primaryBlue : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? OfferUiTokens.primaryBlue : OfferUiTokens.pillBorder,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x060F172A),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            fontSize: 10.0,
            fontWeight: FontWeight.w800,
            color: selected ? Colors.white : const Color(0xFF334155),
          ),
        ),
      ),
    );
  }
}

class _DetailBadge extends StatelessWidget {
  final IconData icon;
  final String text;

  const _DetailBadge(this.icon, this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: const Color(0xFF475569)),
          const SizedBox(width: 4),
          Text(
            text,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF334155),
            ),
          ),
        ],
      ),
    );
  }
}
