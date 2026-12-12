import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'core/widgets/chotu_activation_host.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme/glass_theme.dart';
import 'core/navigation/storefront_route.dart';
import 'core/navigation/merchant_section.dart';
import 'core/navigation/merchant_web_router.dart';
import 'core/database/database_service.dart';
import 'core/services/sound_service.dart';
import 'core/services/local_notification_service.dart';
import 'core/services/fcm_service.dart';
import 'core/network/api_endpoints.dart';
import 'core/widgets/sound_feedback_wrapper.dart';
import 'features/auth/splash_screen.dart';
import 'features/auth/get_started_screen.dart';
import 'features/auth/login_screen.dart';
import 'features/dashboard/main_layout.dart';
import 'features/auth/post_login_permission_observer.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'package:flutter/foundation.dart';
import 'package:video_player_win/video_player_win.dart';
import 'features/super_admin/screens/auth/super_admin_login_screen.dart';
import 'features/super_admin/widgets/super_admin_layout.dart';
import 'features/storefront/screens/customer_storefront_screen.dart';
import 'features/feedback/screens/customer_feedback_web_screen.dart';
import 'features/pos/widgets/chotu_assistant_overlay_screen.dart';

/// Resolve API base URL immediately and warm Firebase in background so public
/// Online Storefront and Table QR links render and fetch on frame 1.
Future<void> _initializePublicStorefrontServices() async {
  await ApiEndpoints.initialize().catchError((Object e) {
    debugPrint('Storefront ApiEndpoints init error: $e');
  });
  unawaited(
    Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    ).catchError((Object e) {
      debugPrint('Storefront background Firebase init info: $e');
      return Firebase.app();
    }),
  );
}

/// Restore the local session behind the already visible splash. Server probing,
/// audio and notifications do not hold up entry into an offline-ready POS.
Future<void> _initializeAppServices({bool waitForEndpoint = false}) async {
  final endpointReady = ApiEndpoints.initialize().catchError((e) {
    debugPrint('ApiEndpoints init error: $e');
  });
  unawaited(endpointReady);
  unawaited(
    SoundService().init().catchError((e) {
      debugPrint('SoundService init error: $e');
    }),
  );
  unawaited(
    LocalNotificationService().init().catchError((e) {
      debugPrint('LocalNotificationService init error: $e');
    }),
  );

  // The database's cloud listeners need Firebase configured, but no remote
  // session validation or server response is required to restore local data.
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint('Firebase.initializeApp warning/info: $e');
  }
  await DatabaseService().init().catchError((e) {
    debugPrint('DatabaseService init error: $e');
  });
  unawaited(
    FcmService().init().catchError((e) {
      debugPrint('FcmService init error: $e');
    }),
  );
  if (waitForEndpoint) await endpointReady;
}

/// Restore only the resources needed by the assistant, after its first frame.
Future<void> _initializeAssistantServices() async {
  unawaited(ApiEndpoints.initialize().catchError((Object error) {
    debugPrint('Assistant endpoint initialization: $error');
  }));
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await DatabaseService().init();
}

/// Dedicated Dart entry point for Chotu AI voice assistant when activated via
/// hardware button / Android Digital Assistant. Runs in a transparent activity
/// directly over the native Android home screen without touching SplashScreen,
/// MainLayout, or POS dashboard.
@pragma('vm:entry-point')
void chotuAssistMain() {
  WidgetsFlutterBinding.ensureInitialized();
  // Mount transparent UI on frame 1 immediately to avoid any starting window delay
  runApp(
    const ProviderScope(
      child: ChotuAssistantApp(),
    ),
  );
  // Initialize offline DB and printer in the background
  // The visible overlay initializes once, then checks restored session access.
}

class ChotuAssistantApp extends StatelessWidget {
  const ChotuAssistantApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chotu AI Assistant',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.light(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: Colors.transparent,
        canvasColor: Colors.transparent,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF225EC6)),
      ),
      home: ChotuAssistantOverlayScreen(prepare: _initializeAssistantServices),
    );
  }
}

void main() async {
  final entryUri = Uri.base;
  final feedbackToken = parseFeedbackRouteToken(entryUri, isWeb: kIsWeb);
  final webStoreParams =
      feedbackToken == null ? parseStorefrontRoute(entryUri, isWeb: kIsWeb) : null;
  // The first platform route read initializes web history for the document.
  if (kIsWeb && feedbackToken == null && webStoreParams == null && !_isAdminEntry(entryUri)) {
    usePathUrlStrategy();
  }
  WidgetsFlutterBinding.ensureInitialized();
  // Cap decoded image cache to prevent memory creep over long multi-hour POS shifts.
  PaintingBinding.instance.imageCache.maximumSize = 180;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 64 << 20;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    try {
      WindowsVideoPlayer.registerWith();
    } catch (e) {
      debugPrint('WindowsVideoPlayer.registerWith error: $e');
    }
  }

  // Check if this instance is running in ChotuAssistActivity (via MethodChannel or route)
  bool isAssistActivity = false;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      isAssistActivity = await const MethodChannel('com.apnapos.app/chotu_assist_overlay')
          .invokeMethod<bool>('isAssistActivity') ?? false;
    } catch (_) {}
  }

  final defaultPlatformRoute =
      WidgetsBinding.instance.platformDispatcher.defaultRouteName;
  final isChotuAssist = isAssistActivity ||
      (!kIsWeb &&
          (defaultPlatformRoute == '/chotu-assist' ||
              defaultPlatformRoute.contains('chotu')));

  if (isChotuAssist) {
    // Mount transparent UI on frame 1 immediately
    runApp(
      const ProviderScope(
        child: ChotuAssistantApp(),
      ),
    );
    // Preparation is owned by ChotuAssistantOverlayScreen after its first frame.
    return;
  }

  // Resolve public, admin, and merchant entry points before starting Flutter's
  // navigation. A protected merchant URL must never skip session restoration.
  Uri? merchantWebLocation;
  Widget initialHome;
    if (kIsWeb && feedbackToken != null && feedbackToken.isNotEmpty) {
      await _initializePublicStorefrontServices();
      initialHome = CustomerFeedbackWebScreen(token: feedbackToken);
    } else if (kIsWeb && webStoreParams != null && webStoreParams.slug.isNotEmpty) {
      await _initializePublicStorefrontServices();
      initialHome = CustomerStorefrontScreen(
        slug: webStoreParams.slug,
        tableCode: webStoreParams.tableCode,
        restaurantCode: webStoreParams.restaurantCode,
      );
    } else if (kIsWeb && _isAdminEntry(entryUri)) {
      await _initializeAppServices(waitForEndpoint: true);
      initialHome = const SuperAdminLoginScreen();
    } else {
      // Paint the branded first frame before any asynchronous service setup.
      if (kIsWeb) {
        merchantWebLocation = entryUri;
      }
      initialHome = SplashScreen(
        initialize: _initializeAppServices,
        openLoginWhenSignedOut:
            kIsWeb &&
            (MerchantSection.fromUri(entryUri) != null ||
                entryUri.path == '/login' || entryUri.path == '/log-in'),
      );
    }

  runApp(
    ProviderScope(
      child: ApnaPosApp(
        initialHome: initialHome,
        merchantWebLocation: merchantWebLocation,
      ),
    ),
  );
}

bool _isAdminEntry(Uri uri) {
  final segments = uri.pathSegments.where((segment) => segment.isNotEmpty);
  final namespace =
      segments.isNotEmpty && segments.first.toLowerCase() != 'index.html'
      ? segments.first
      : uri.fragment
            .replaceFirst(RegExp(r'^/+'), '')
            .split(RegExp(r'[/\?]'))
            .first;
  return const {
    'admin',
    'super',
    'superadmin',
    'super-admin',
  }.contains(namespace.toLowerCase());
}

class ApnaPosApp extends StatefulWidget {
  final Widget initialHome;
  final Uri? merchantWebLocation;

  const ApnaPosApp({
    super.key,
    required this.initialHome,
    this.merchantWebLocation,
  });

  @override
  State<ApnaPosApp> createState() => _ApnaPosAppState();
}

class _ApnaPosAppState extends State<ApnaPosApp> {
  final _permissionObserver = PostLoginPermissionObserver();
  MerchantWebRouterDelegate? _merchantRouter;
  PlatformRouteInformationProvider? _merchantRouteInformation;

  @override
  void initState() {
    super.initState();
    final location = widget.merchantWebLocation;
    if (location == null) return;
    final relative = MerchantRouteParser.relativeUri(location);
    _merchantRouteInformation = PlatformRouteInformationProvider(
      initialRouteInformation: RouteInformation(uri: relative),
    );
    _merchantRouter = MerchantWebRouterDelegate(
      navigatorKey: LocalNotificationService.navigatorKey,
      initialUri: relative,
      initialHome: widget.initialHome,
      onGenerateRoute: _onGenerateRoute,
      observers: [_permissionObserver, chotuRouteObserver],
    );
  }

  @override
  void dispose() {
    _merchantRouteInformation?.dispose();
    _merchantRouter?.dispose();
    super.dispose();
  }

  Route<dynamic>? _onGenerateRoute(RouteSettings settings) {
    final name = settings.name;
    final page = switch (name) {
      '/chotu-assist' => const ChotuAssistantOverlayScreen(),
      '/splash' => const SplashScreen(),
      '/login' || '/log-in' => const LoginScreen(),
      '/get-started' => const GetStartedScreen(),
      // Route names can also arrive from browser history. Never use them to
      // construct an authenticated shell without running the startup guard.
      '/dashboard' =>
        kIsWeb
            ? const SplashScreen(
                initialize: _initializeAppServices,
                openLoginWhenSignedOut: true,
              )
            : const MainLayout(),
      '/admin' => const SuperAdminLoginScreen(),
      '/admin/dashboard' =>
        _merchantRouter == null
            ? const SuperAdminLayout()
            : const SuperAdminLoginScreen(),
      _ => null,
    };
    if (page != null) {
      return MaterialPageRoute(builder: (_) => page, settings: settings);
    }
    if (!kIsWeb) {
      return MaterialPageRoute(
        builder: (_) => widget.initialHome,
        settings: settings,
      );
    }
    final uri = Uri.tryParse(name ?? '');
    final fbToken = uri == null
        ? null
        : parseFeedbackRouteToken(uri, isWeb: true);
    if (fbToken != null && fbToken.isNotEmpty) {
      return MaterialPageRoute(
        builder: (_) => CustomerFeedbackWebScreen(token: fbToken),
        settings: settings,
      );
    }
    final storefront = uri == null
        ? null
        : parseStorefrontRoute(uri, isWeb: true);
    if (storefront == null) return null;
    return MaterialPageRoute(
      builder: (_) => CustomerStorefrontScreen(
        slug: storefront.slug,
        restaurantCode: storefront.restaurantCode,
        tableCode: storefront.tableCode,
      ),
      settings: settings,
    );
  }

  Widget _wrapApp(BuildContext context, Widget? child) =>
      SoundFeedbackWrapper(child: child ?? const SizedBox.shrink());

  @override
  Widget build(BuildContext context) {
    final merchantRouter = _merchantRouter;
    if (merchantRouter != null) {
      return MaterialApp.router(
        routeInformationProvider: _merchantRouteInformation,
        routeInformationParser: const MerchantRouteParser(),
        routerDelegate: merchantRouter,
        title: 'Apna POS - Smart Restaurant Billing',
        debugShowCheckedModeBanner: false,
        theme: GlassTheme.themeData,
        builder: _wrapApp,
      );
    }
    return MaterialApp(
      navigatorKey: LocalNotificationService.navigatorKey,
      navigatorObservers: [_permissionObserver, chotuRouteObserver],
      title: 'Apna POS - Smart Restaurant Billing',
      debugShowCheckedModeBanner: false,
      theme: GlassTheme.themeData,
      builder: _wrapApp,
      // Native notification intents are consumed by LocalNotificationService.
      // Do not let a platform route bypass splash/session restoration.
      initialRoute: kIsWeb
          ? null
          : (WidgetsBinding.instance.platformDispatcher.defaultRouteName ==
                  '/chotu-assist'
              ? '/chotu-assist'
              : Navigator.defaultRouteName),
      home: widget.initialHome,
      onGenerateRoute: _onGenerateRoute,
    );
  }
}
