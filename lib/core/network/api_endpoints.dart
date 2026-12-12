import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiEndpoints {
  /// Current local development LAN IP (auto-updated to your machine's IP)
  static const String defaultLanIp = '172.16.2.5';
  static const int defaultPort = 5000;

  /// Compile-time environment variable support e.g. flutter run --dart-define=API_URL=https://api.apnapos.com/api/v1
  static const String envApiUrl = String.fromEnvironment('API_URL', defaultValue: '');

  /// Default production cloud URL (deployed to Render 24/7)
  static const String productionApiUrl = 'https://apna-pos-app.onrender.com/api/v1';

  /// Cloudflare Tunnel URL (connects local server to Cloudflare edge)
  static const String cloudflareTunnelUrl = 'https://apna-pos-tunnel.trycloudflare.com/api/v1';

  /// Public Tunnel URL (bypasses Windows Firewall and works on Public/Private Wi-Fi & 4G/5G)
  static const String publicTunnelUrl = 'https://apna-pos-backend.loca.lt/api/v1';

  static String? _resolvedBaseUrl;

  /// Explicitly set custom backend base URL (e.g. https://apna-pos-app.onrender.com/api/v1 or http://172.16.2.3:5000/api/v1)
  static Future<void> setCustomBaseUrl(String url) async {
    if (url.trim().isNotEmpty) {
      var clean = url.trim();
      if (!clean.startsWith('http://') && !clean.startsWith('https://')) {
        clean = 'http://$clean';
      }
      if (!clean.endsWith('/api/v1')) {
        if (clean.endsWith('/')) {
          clean = '${clean}api/v1';
        } else {
          clean = '$clean/api/v1';
        }
      }
      _resolvedBaseUrl = clean;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('custom_backend_base_url', clean);
      } catch (_) {}
    }
  }

  static Future<void> resetBaseUrl() async {
    _resolvedBaseUrl = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('custom_backend_base_url');
    } catch (_) {}
  }

  /// Initialize and auto-discover reachable backend server endpoint
  static Future<void> initialize({bool forceRecheck = false}) async {
    // 0. If already resolved and not forced, verify health quickly
    if (!forceRecheck && _resolvedBaseUrl != null && _resolvedBaseUrl!.isNotEmpty) {
      return;
    }

    // 1. Check compile-time environment variable
    if (envApiUrl.isNotEmpty) {
      _resolvedBaseUrl = envApiUrl;
      debugPrint('[ApiEndpoints] Using environment API_URL: $_resolvedBaseUrl');
      return;
    }

    // 2. Fast-path HTTPS / live public web hosts before reading prefs or health-probing
    if (kIsWeb) {
      final isLocalWeb = Uri.base.host.isEmpty ||
          Uri.base.host == 'localhost' ||
          Uri.base.host == '127.0.0.1' ||
          Uri.base.host.startsWith('192.168.') ||
          Uri.base.host.startsWith('172.');
      final isHttps = Uri.base.scheme == 'https';

      // Live production web host (Vercel, custom domain) over HTTPS:
      // In modern browsers, probing http:// URLs from an https:// host triggers Mixed Content blocks.
      // Prioritize and pin the production Render cloud backend directly.
      if (isHttps || !isLocalWeb) {
        _resolvedBaseUrl = productionApiUrl;
        debugPrint('[ApiEndpoints] Web HTTPS production host detected: $productionApiUrl');
        return;
      }
    }

    // 3. Check saved user preference
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUrl = prefs.getString('custom_backend_base_url');
      if (savedUrl != null && savedUrl.isNotEmpty) {
        final isCustomAlive = await _pingHealth(savedUrl, timeoutMs: 1200);
        if (isCustomAlive) {
          _resolvedBaseUrl = savedUrl;
          debugPrint('[ApiEndpoints] Using saved custom backend URL: $_resolvedBaseUrl');
          return;
        }
      }
    } catch (_) {}

    // 4. Local web platform dynamic auto-discovery
    if (kIsWeb) {

      final webCandidates = <String>[
        'http://127.0.0.1:$defaultPort/api/v1',
        'http://localhost:$defaultPort/api/v1',
        'http://$defaultLanIp:$defaultPort/api/v1',
        'http://172.16.2.2:$defaultPort/api/v1',
        'http://172.16.2.3:$defaultPort/api/v1',
        productionApiUrl,
        cloudflareTunnelUrl,
        publicTunnelUrl,
      ];

      final activeWeb = await _scanCandidatesParallel(webCandidates, timeoutMs: 1200);
      if (activeWeb != null) {
        _resolvedBaseUrl = activeWeb;
        debugPrint('[ApiEndpoints] Web auto-discovered active backend at: $activeWeb');
        return;
      }

      // Default Web Fallback
      if (Uri.base.host.isNotEmpty &&
          (Uri.base.host == 'localhost' || Uri.base.host == '127.0.0.1')) {
        _resolvedBaseUrl = 'http://127.0.0.1:$defaultPort/api/v1';
      } else if (Uri.base.host.isNotEmpty &&
          (Uri.base.host.startsWith('192.168.') || Uri.base.host.startsWith('172.'))) {
        _resolvedBaseUrl = 'http://${Uri.base.host}:$defaultPort/api/v1';
      } else {
        _resolvedBaseUrl = productionApiUrl;
      }
      debugPrint('[ApiEndpoints] Web fallback base URL: $_resolvedBaseUrl');
      return;
    }

    final bool isDesktop = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.linux);
    final localCandidates = [
      'http://$defaultLanIp:$defaultPort/api/v1',
      'http://172.16.2.4:$defaultPort/api/v1',
      'http://172.16.2.2:$defaultPort/api/v1',
      'http://172.16.2.3:$defaultPort/api/v1',
      if (isDesktop) 'http://127.0.0.1:$defaultPort/api/v1',
      if (isDesktop) 'http://localhost:$defaultPort/api/v1',
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
        'http://10.0.2.2:$defaultPort/api/v1',
      'http://127.0.0.1:$defaultPort/api/v1',
      'http://localhost:$defaultPort/api/v1',
    ];

    // Prefer reachable local/LAN dev backend first so local updates win over remote cloud
    final activeLocal = await _scanCandidatesParallel(
      localCandidates,
      timeoutMs: 650,
    );
    if (activeLocal != null) {
      _resolvedBaseUrl = activeLocal;
      debugPrint('[ApiEndpoints] Connected to local backend at: $activeLocal');
      return;
    }

    final remoteCandidates = [
      productionApiUrl,
      cloudflareTunnelUrl,
      publicTunnelUrl,
    ];

    // Fast parallel probe across remote cloud/tunnel candidates
    final activeRemote = await _scanCandidatesParallel(
      remoteCandidates,
      timeoutMs: 1200,
    );
    if (activeRemote != null) {
      _resolvedBaseUrl = activeRemote;
      debugPrint('[ApiEndpoints] Connected to active backend at: $activeRemote');
      return;
    }

    // 5. Dynamic Subnet Auto-Discovery (if primary candidates failed)
    if (!kIsWeb) {
      final subnetCandidates = _generateSubnetCandidates();
      final dynamicResolved = await _scanCandidatesParallel(subnetCandidates, timeoutMs: 600);
      if (dynamicResolved != null) {
        _resolvedBaseUrl = dynamicResolved;
        debugPrint('[ApiEndpoints] Auto-discovered backend on subnet: $dynamicResolved');
        return;
      }
    }

    // 6. Default fallback: Live production cloud backend (Render 24/7)
    _resolvedBaseUrl = productionApiUrl;
    debugPrint('[ApiEndpoints] Candidate probes finished. Active cloud base URL: $_resolvedBaseUrl');
  }

  /// Fast parallel ping across candidate endpoints
  static Future<String?> _scanCandidatesParallel(List<String> urls, {int timeoutMs = 400}) async {
    final completer = Completer<String?>();
    int pending = urls.length;
    if (urls.isEmpty) return null;

    for (final url in urls) {
      _pingHealth(url, timeoutMs: timeoutMs).then((isHealthy) {
        if (isHealthy && !completer.isCompleted) {
          completer.complete(url);
        } else {
          pending--;
          if (pending <= 0 && !completer.isCompleted) {
            completer.complete(null);
          }
        }
      }).catchError((_) {
        pending--;
        if (pending <= 0 && !completer.isCompleted) {
          completer.complete(null);
        }
      });
    }

    return completer.future.timeout(
      const Duration(milliseconds: 1500),
      onTimeout: () => null,
    );
  }

  /// Generate likely DHCP IP addresses on local Wi-Fi subnets
  static List<String> _generateSubnetCandidates() {
    final list = <String>[];
    // Subnet variations based on defaultLanIp (172.16.2.x)
    final parts = defaultLanIp.split('.');
    if (parts.length == 4) {
      final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
      for (int i = 1; i <= 25; i++) {
        final ip = '$prefix.$i';
        if (ip != defaultLanIp) {
          list.add('http://$ip:$defaultPort/api/v1');
        }
      }
    }
    // Also add common 192.168.1.x and 192.168.0.x candidates
    for (int i = 1; i <= 20; i++) {
      list.add('http://192.168.1.$i:$defaultPort/api/v1');
      list.add('http://192.168.0.$i:$defaultPort/api/v1');
      list.add('http://192.168.29.$i:$defaultPort/api/v1');
    }
    return list;
  }

  /// Quick health check ping
  static Future<bool> _pingHealth(String candidateUrl, {int timeoutMs = 700}) async {
    try {
      final uri = Uri.parse('$candidateUrl/health');
      final response = await http.get(
        uri,
        headers: {
          'Bypass-Tunnel-Reminder': 'true',
          'Accept': 'application/json',
        },
      ).timeout(Duration(milliseconds: timeoutMs));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Public method to test health of any URL
  static Future<bool> testConnection(String url) async {
    var clean = url.trim();
    if (!clean.startsWith('http://') && !clean.startsWith('https://')) {
      clean = 'http://$clean';
    }
    if (!clean.endsWith('/api/v1')) {
      if (clean.endsWith('/')) {
        clean = '${clean}api/v1';
      } else {
        clean = '$clean/api/v1';
      }
    }
    return _pingHealth(clean, timeoutMs: 1500);
  }

  /// Active Base URL
  static String get baseUrl {
    if (_resolvedBaseUrl != null && _resolvedBaseUrl!.isNotEmpty) {
      return _resolvedBaseUrl!;
    }
    if (kIsWeb) {
      final isLocalWeb = Uri.base.host.isEmpty ||
          Uri.base.host == 'localhost' ||
          Uri.base.host == '127.0.0.1' ||
          Uri.base.host.startsWith('192.168.') ||
          Uri.base.host.startsWith('172.');
      final isHttps = Uri.base.scheme == 'https';
      if (isHttps || !isLocalWeb) {
        return productionApiUrl;
      }
      return 'http://127.0.0.1:$defaultPort/api/v1';
    }
    return productionApiUrl;
  }

  /// Resolve relative, asset, or local media URL (image / video) into a playable/renderable path or absolute URL
  static String resolveMediaUrl(String? url) {
    if (url == null || url.trim().isEmpty) return '';
    var trimmed = url.trim();

    // 0. Base64 Data URI or raw Base64 string
    if (trimmed.startsWith('data:') || trimmed.startsWith('data:image')) {
      return trimmed;
    }

    // 1. Asset path
    if (trimmed.startsWith('assets/')) {
      return trimmed;
    }

    // 2. file:// URI
    if (trimmed.startsWith('file://')) {
      try {
        final uri = Uri.parse(trimmed);
        trimmed = uri.toFilePath();
      } catch (_) {
        trimmed = trimmed.replaceFirst('file://', '');
      }
    }

    // 3. Local disk file path (Windows drive letter e.g. C:\, D:\ or Unix /data/, /storage/, /var/mobile/)
    final bool isWindowsAbsolute = RegExp(r'^[a-zA-Z]:[/\\]').hasMatch(trimmed);
    final bool isMobileAbsolute = trimmed.startsWith('/data/') ||
        trimmed.startsWith('/storage/') ||
        trimmed.startsWith('/private/') ||
        trimmed.startsWith('/var/mobile/');

    if (isWindowsAbsolute || isMobileAbsolute) {
      return trimmed;
    }

    // 4. Remote HTTP/HTTPS URL
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      // Prevent Mixed Content on Web HTTPS for remote image URLs
      if (kIsWeb && Uri.base.scheme == 'https' && trimmed.startsWith('http://')) {
        trimmed = trimmed.replaceFirst('http://', 'https://');
      }
      // Dynamic host rewrite: if URL points to localhost:5000 or 127.0.0.1:5000 but running on Android device or other LAN IP,
      // rewrite to active baseUrl server host so image can actually be fetched
      final serverBase = baseUrl.replaceAll('/api/v1', '').replaceAll(RegExp(r'/+$'), '');
      if (trimmed.contains('localhost:$defaultPort') || trimmed.contains('127.0.0.1:$defaultPort')) {
        if (!serverBase.contains('localhost') && !serverBase.contains('127.0.0.1')) {
          return trimmed
              .replaceAll('http://localhost:$defaultPort', serverBase)
              .replaceAll('http://127.0.0.1:$defaultPort', serverBase);
        }
      }
      return trimmed;
    }

    // 5. Existing local file check
    if (!kIsWeb) {
      try {
        if (File(trimmed).existsSync()) {
          return trimmed;
        }
      } catch (_) {}
    }

    // 6. Server relative path (e.g. /uploads/products/123.jpg or uploads/products/123.jpg)
    final serverBase = baseUrl.replaceAll('/api/v1', '').replaceAll(RegExp(r'/+$'), '');
    final path = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    return '$serverBase$path';
  }

  // Auth endpoints
  static const String checkUser = '/auth/check-user';
  static const String register = '/auth/register';
  static const String login = '/auth/login';
  static const String staffLogin = '/auth/staff-login';
  static const String sendWhatsappOtp = '/auth/send-whatsapp-otp';
  static const String verifyWhatsappOtp = '/auth/verify-whatsapp-otp';
  static const String sendEmailOtp = '/auth/send-email-otp';
  static const String verifyEmailOtp = '/auth/verify-email-otp';
  static const String resetPassword = '/auth/reset-password';
  static const String refresh = '/auth/refresh';
  static const String logout = '/auth/logout';
  static const String me = '/auth/me';

  // Onboarding endpoints
  static const String onboardingProfile = '/onboarding/profile';
  static const String onboardingBusiness = '/onboarding/business';
  static const String onboardingAddress = '/onboarding/address';
  static const String onboardingOrderSettings = '/onboarding/order-settings';
  static const String onboardingStatus = '/onboarding/status';
  static const String onboardingComplete = '/onboarding/complete';

  // Product & Category endpoints
  static const String products = '/products';
  static const String productsPos = '/products/pos';
  static const String categories = '/products/categories';
  static const String productsBulk = '/products/bulk';

  // Order & POS endpoints
  static const String orders = '/orders';
  static const String orderSaveAndPrint = '/orders/save-and-print';
  static const String orderTable = '/orders/table';
  static String orderCompletePaid(String orderId) => '/orders/$orderId/complete-paid';
  static const String paymentMethods = '/payment-methods';
  static const String payments = '/payments';
  static const String createPaymentQr = '/payments/create-qr';
  static const String paymentStatus = '/payments/status';
  static const String printLogs = '/print-logs';

  // eBill & WhatsApp endpoints
  static const String ebillSend = '/ebill/send';
  static String ebillEligibility(String billId) => '/ebill/eligibility?billId=$billId';
  static String ebillStatus(String ebillId) => '/ebill/$ebillId/status';
  static const String whatsappChats = '/whatsapp/chats';
  static const String whatsappTemplates = '/whatsapp/chats/templates';
  static String whatsappChatMessages(String chatId) => '/whatsapp/chats/$chatId/messages';
  static String whatsappSendMessage(String chatId) => '/whatsapp/chats/$chatId/messages';
  static String whatsappSendTemplate(String chatId) => '/whatsapp/chats/$chatId/template';
  static const String whatsappNewChat = '/whatsapp/chats/new';
  static const String whatsappConnect = '/whatsapp/chats/connect';
  static const String whatsappConnectionStatus = '/whatsapp/chats/connection';
  static String whatsappMarkChatRead(String chatId) => '/whatsapp/chats/$chatId/read';
  static String whatsappSyncChatDp(String chatId) => '/whatsapp/chats/$chatId/sync-dp';
  static String whatsappUpdateChatAvatar(String chatId) => '/whatsapp/chats/$chatId/avatar';
  static const String whatsappAiAgent = '/whatsapp/chats/ai-agent';
  static const String whatsappAiAgentSimulate = '/whatsapp/chats/ai-agent/simulate';

  // Meta Partner Channel endpoints
  static const String metaPartnerStatus = '/meta-partner/status';
  static const String metaPartnerConnect = '/meta-partner/connect';
  static const String metaPartnerProfile = '/meta-partner/profile';
  static const String metaPartnerCoManage = '/meta-partner/co-manage';
  static const String metaPartnerDisconnect = '/meta-partner/disconnect';
  static const String metaPartnerTestMessage = '/meta-partner/test-message';
  static const String metaPartnerTemplates = '/meta-partner/templates';
  static const String metaPartnerTemplatesSync = '/meta-partner/templates/sync';
  static const String metaPartnerAnalytics = '/meta-partner/analytics';
  static const String metaPartnerOAuthExchange = '/meta-partner/oauth/exchange';
  static const String metaPartnerChannels = '/meta-partner/channels';

  // Business Wallet endpoints
  static const String walletBalance = '/wallet/balance';
  static const String walletRecharge = '/wallet/recharge';
  static const String walletTransactions = '/wallet/transactions';

  // Campaign endpoints
  static const String campaigns = '/campaigns';
  static const String campaignStats = '/campaigns/stats';
  static const String campaignCategories = '/campaigns/categories';
  static const String campaignTemplates = '/campaigns/templates';
  static const String campaignTemplateSubmitApproval = '/campaigns/templates/submit-approval';
  static String campaignTemplateStatus(String id) => '/campaigns/templates/$id/status';
  static String campaignTemplateApprove(String id) => '/campaigns/templates/$id/approve';
  static const String campaignChannels = '/campaigns/channels';
  static const String campaignAudienceGroups = '/campaigns/groups';
  static const String campaignGroups = '/campaigns/groups';
  static const String campaignGroupGrab = '/campaigns/groups/grab';
  static String campaignGroupById(String id) => '/campaigns/groups/$id';
  static const String autoCampaigns = '/campaigns/auto';
  static String campaignById(String id) => '/campaigns/$id';
  static String pauseCampaign(String id) => '/campaigns/$id/pause';
  static String resumeCampaign(String id) => '/campaigns/$id/resume';
  static String toggleAutoCampaign(String id) => '/campaigns/auto/$id/toggle';

  // Customer Feedback & Automated Review endpoints
  static const String feedbackOverview = '/feedback/overview';
  static const String feedbackCampaigns = '/feedback/campaigns';
  static String feedbackCampaignById(String id) => '/feedback/campaigns/$id';
  static String feedbackCampaignStatus(String id) => '/feedback/campaigns/$id/status';
  static const String feedbackTemplateStatus = '/feedback/whatsapp-template/status';
  static const String feedbackTemplateSubmit = '/feedback/whatsapp-template/submit';
  static const String feedbackGoogleLookup = '/feedback/google-review/lookup';
  static const String feedbackPerformance = '/feedback/performance';
  static const String feedbackSummary = '/feedback/summary';
  static const String feedbackResponses = '/feedback/responses';
  static String feedbackResponseAiReply(String id) => '/feedback/responses/$id/ai-reply';
  static String feedbackResponseReply(String id) => '/feedback/responses/$id/reply';
  static const String feedbackExport = '/feedback/export';
  static String feedbackPublicForm(String token) => '/feedback/public/$token';
  static String feedbackPublicSubmit(String token) => '/feedback/public/$token/submit';
  static String feedbackPublicGoogleClaim(String token) => '/feedback/public/$token/google-claim';

  // Sales & Reports endpoints

  static const String sales = '/sales';
  static const String salesSummary = '/sales/summary';
  static const String salesReport = '/sales/report';
  static const String topProducts = '/sales/top-products';

  // Dashboard endpoints
  static const String dashboardOverview = '/dashboard/overview';
  static const String dashboardSummary = '/dashboard/summary';
  static const String dashboardOrderTypes = '/dashboard/order-types';
  static const String dashboardProductSales = '/dashboard/product-sales';
  static const String dashboardCustomers = '/dashboard/customers';
  static const String dashboardPaymentMethods = '/dashboard/payment-methods';
  static const String dashboardTaxes = '/dashboard/taxes';
  static const String dashboardOrderStats = '/dashboard/order-stats';
  static const String dashboardChart = '/dashboard/chart';

  // CRM endpoints
  static const String crmLeads = '/crm/leads';
  static const String crmStats = '/crm/stats';
  static const String crmExport = '/crm/export';
  static const String crmImport = '/crm/import';

  // Tables endpoints
  static const String tables = '/tables';

  // Customers endpoints
  static const String customers = '/customers';

  // Inventory endpoints
  static const String inventory = '/inventory';

  // Profile & Business Settings endpoints
  static const String profile = '/profile';
  static const String profileUpdate = '/profile/profile';
  static const String profileHistory = '/profile/history';
  static const String posSettings = '/profile/pos-settings';
  static const String profileSettings = '/profile/settings';
  static const String deliverySettings = '/delivery-settings';
  static const String deliverySettingsQuote = '/delivery-settings/quote';
  static const String paymentSettings = '/payment-settings';
  static const String paymentSettingsQuote = '/payment-settings/quote';
  static const String paymentSettingsValidateUpi = '/payment-settings/validate-upi';
  static const String paymentSettingsPaytm = '/payment-settings/paytm';

  // Printer Settings & Queue endpoints
  static const String printerSettings = '/printer-settings';
  static const String printerDevices = '/printer-settings/devices';
  static String printerDeviceById(String id) => '/printer-settings/devices/$id';
  static const String printerAssignments = '/printer-settings/assignments';
  static const String printerTestPrint = '/printer-settings/test-print';
  static const String printerQueue = '/printer-settings/queue';
  static const String printerQueueRetry = '/printer-settings/queue/retry';

  // Public Storefront endpoints
  static String storefront(String slug) => '/storefront/$slug';
  static String storefrontDeliveryQuote(String slug) => '/storefront/$slug/delivery-quote';
  static String storefrontPaymentQuote(String slug) => '/storefront/$slug/payment-quote';
  static String storefrontOrder(String slug) => '/storefront/$slug/order';
  static String storefrontUpiCheckout(String slug) => '/storefront/$slug/upi-checkout';
  static String storefrontUpiCheckoutVerify(String slug, String checkoutId) =>
      '/storefront/$slug/upi-checkout/$checkoutId/verify';

  // Cart endpoints
  static const String cart = '/cart';
  static const String cartAdd = '/cart/add';
  static const String cartReduce = '/cart/reduce';
  static const String cartRemove = '/cart/remove';
  static const String cartSync = '/cart/sync';
  static const String cartClear = '/cart/clear';

  // Extras & Coupons endpoints
  static const String extras = '/extras';
  static const String validateCoupon = '/extras/validate-coupon';

  // Upload endpoints
  static const String uploadImage = '/upload/image';
  static const String uploadVideo = '/upload/video';

  // Loyalty endpoints
  static const String loyaltyChannels = '/loyalty/channels';
  static const String loyaltyPrograms = '/loyalty/programs';
  static const String loyaltyConfig = '/loyalty/config';
  static const String loyaltyPerformance = '/loyalty/performance';
  static const String loyaltyCustomer = '/loyalty/customer';
  static const String loyaltyNotifications = '/loyalty/notifications';
  static String loyaltyRetryNotification(String transactionId) =>
      '/loyalty/transactions/$transactionId/retry-notification';
  static const String loyaltySendOtp = '/loyalty/send-otp';
  static const String loyaltyVerifyOtp = '/loyalty/verify-otp';
  static const String loyaltyRedeem = '/loyalty/redeem';

  // Notification endpoints
  static const String notifications = '/notifications';
  static const String notificationsUnreadCount = '/notifications/unread-count';
  static String notificationRead(String id) => '/notifications/$id/read';
  static const String notificationsReadAll = '/notifications/read-all';
  static String notificationDelete(String id) => '/notifications/$id';
  static const String notificationsClearAll = '/notifications/clear-all';
  static const String registerDeviceToken = '/notifications/device-token';
  static const String triggerDailySummary = '/notifications/trigger-daily-summary';
  static const String notificationSettings = '/notifications/settings';
  static const String uploadRingtone = '/notifications/upload-ringtone';
  static String deleteCustomRingtone(String id) => '/notifications/custom-ringtone/$id';

  // Subscription & Lead endpoints
  static const String subscriptionPlans = '/subscription/plans';
  static const String subscriptionLead = '/subscription/lead';
  static const String subscriptionLeads = '/subscription/leads';
  static const String subscriptionStatus = '/subscription/status';
  static const String subscriptionActivate = '/subscription/activate';
  static const String subscriptionVerify = '/subscription/verify';

  // Chotu AI Voice endpoints
  static const String chotu = '/chotu';
  static const String chotuTranscribe = '/chotu/transcribe';
  static const String chotuParse = '/chotu/parse';

  // Staff Management endpoints
  static const String staff = '/staff';
  static const String staffStats = '/staff/stats';
  static String staffById(String id) => '/staff/$id';
  static String staffStatus(String id) => '/staff/$id/status';
  static const String chotuExecute = '/chotu/execute';
  static const String chotuAgentTurn = '/chotu/agent/turn';
  static const String chotuHealth = '/chotu/health';
  static const String chotuLogs = '/chotu/logs';

  /// Show Developer / Admin Server Configuration Sheet
  static void showServerConfigSheet(BuildContext context, {VoidCallback? onUrlChanged}) {
    final controller = TextEditingController(text: baseUrl);
    bool testing = false;
    String? testResult;
    bool isSuccess = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            return AnimatedPadding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(modalCtx).bottom,
              ),
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              child: Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0284C7).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.dns_rounded, color: Color(0xFF0284C7), size: 20),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Server Connection Settings',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Configure your Node.js backend server URL or test connectivity for local Wi-Fi and production cloud hosting.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF64748B), height: 1.4),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: controller,
                      scrollPadding: const EdgeInsets.only(bottom: 90),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
                      decoration: InputDecoration(
                        labelText: 'Backend Base URL',
                        labelStyle: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                        hintText: 'e.g. http://172.16.2.3:5000/api/v1',
                        prefixIcon: const Icon(Icons.link_rounded, size: 18, color: Color(0xFF0284C7)),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: Colors.grey.shade300),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFF0284C7), width: 1.8),
                        ),
                        filled: true,
                        fillColor: const Color(0xFFF8FAFC),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                    ),
                    if (testResult != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: isSuccess ? const Color(0xFFF0FDF4) : const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSuccess ? const Color(0xFF86EFAC) : const Color(0xFFFCA5A5),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isSuccess ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                              color: isSuccess ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                              size: 16,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                testResult!,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: isSuccess ? const Color(0xFF15803D) : const Color(0xFFB91C1C),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        // Test Ping Button
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: testing
                                ? null
                                : () async {
                                    setModalState(() {
                                      testing = true;
                                      testResult = null;
                                    });
                                    final success = await testConnection(controller.text);
                                    setModalState(() {
                                      testing = false;
                                      isSuccess = success;
                                      testResult = success
                                          ? 'Connected! Server is online.'
                                          : 'Cannot reach server at this URL.';
                                    });
                                  },
                            icon: testing
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.network_ping_rounded, size: 16),
                            label: Text(testing ? 'Testing...' : 'Test Ping'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF0284C7),
                              side: const BorderSide(color: Color(0xFF0284C7)),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        // Save & Apply Button
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () async {
                              await setCustomBaseUrl(controller.text);
                              if (ctx.mounted) {
                                Navigator.pop(ctx);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Connected backend URL: ${ApiEndpoints.baseUrl}'),
                                    backgroundColor: const Color(0xFF16A34A),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                                onUrlChanged?.call();
                              }
                            },
                            icon: const Icon(Icons.check_rounded, size: 16),
                            label: const Text('Save & Use'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0284C7),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Center(
                      child: TextButton(
                        onPressed: () async {
                          await resetBaseUrl();
                          await initialize();
                          setModalState(() {
                            controller.text = baseUrl;
                            testResult = 'Reset to default auto-detected URL';
                            isSuccess = true;
                          });
                        },
                        child: const Text(
                          'Reset to Auto-Detect Default',
                          style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() => controller.dispose());
  }
}
