import 'dart:io' show File;
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart' show Color;
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import '../models/order_model.dart';
import '../models/restaurant_model.dart';
import '../models/user_model.dart';
import '../models/staff_model.dart';
import '../models/printer_settings_model.dart';
import '../network/api_endpoints.dart';
import '../database/database_service.dart';
import 'printer_settings_service.dart';
import 'windows_printer_service.dart';

class BluetoothPrinterService {
  static final BluetoothPrinterService _instance = BluetoothPrinterService._internal();
  factory BluetoothPrinterService() => _instance;
  BluetoothPrinterService._internal();

  BluetoothInfo? _selectedDevice;
  BluetoothInfo? get selectedDevice => _selectedDevice;

  bool _isConnecting = false;
  final Set<String> _inFlightAutoKotKeys = {};
  bool get isConnecting => _isConnecting;

  /// Optional test overrides for verifying connected vs disconnected auto-KOT printing
  @visibleForTesting
  Future<bool> Function()? testAutoPrintIsConnected;

  @visibleForTesting
  Future<bool> Function(OrderModel order, RestaurantModel? restaurant, String? kotNumber)?
      testAutoPrintKot;

  /// Returns `null` when no test connection override is installed.
  Future<bool?> checkConnectedTestOverride() async {
    if (testAutoPrintIsConnected == null) return null;
    return testAutoPrintIsConnected!();
  }

  /// Dispatches via installed test KOT overrides if active; returns `null` otherwise.
  Future<bool?> dispatchTestKotOverride({
    required OrderModel order,
    RestaurantModel? restaurant,
    String? kotNumber,
  }) async {
    if (testAutoPrintIsConnected == null) return null;
    final connected = await testAutoPrintIsConnected!();
    if (!connected) return false;
    if (testAutoPrintKot != null) {
      return testAutoPrintKot!(order, restaurant, kotNumber);
    }
    return true;
  }

  static const List<String> _virtualWindowsPrinterKeywords = [
    'microsoft print to pdf',
    'microsoft xps document writer',
    'onenote',
    'fax',
    'adobe pdf',
    'foxit',
    'cutepdf',
  ];

  bool _isVirtualWindowsPrinter(WindowsPrinterInfo printer) {
    final lower = printer.name.toLowerCase();
    return _virtualWindowsPrinterKeywords.any(lower.contains);
  }

  // In-Memory Fast Cache for instant UI loading
  List<BluetoothInfo>? _cachedBondedDevices;
  Map<String, String?>? _cachedSavedPrinter;
  CapabilityProfile? _cachedProfile;

  // In-Memory Pre-Processed Logo Cache (eliminates 200-800ms resizing loop on every print)
  img.Image? _cachedFormattedLogo;
  String? _cachedLogoKey;

  bool get hasCachedData => _cachedBondedDevices != null || _cachedSavedPrinter != null;
  List<BluetoothInfo> get cachedBondedDevices => _cachedBondedDevices ?? [];
  Map<String, String?> get cachedSavedPrinter => _cachedSavedPrinter ?? {};

  static const String _prefKeyPrinterAddress = 'saved_printer_mac_address';
  static const String _prefKeyPrinterName = 'saved_printer_name';

  /// Invalidate cached logo when user profile photo changes
  void invalidateLogoCache() {
    _cachedFormattedLogo = null;
    _cachedLogoKey = null;
  }

  /// Pre-warm and cache company logo in background for 0ms print execution
  Future<void> warmupLogo({UserModel? user, RestaurantModel? restaurant}) async {
    try {
      await _loadCompanyLogo(user: user, restaurant: restaurant);
    } catch (_) {}
  }

  /// Get or load POS CapabilityProfile with in-memory caching for zero-delay printing
  Future<CapabilityProfile> getCapabilityProfile() async {
    try {
      _cachedProfile ??= await CapabilityProfile.load();
      return _cachedProfile!;
    } catch (_) {
      return await CapabilityProfile.load();
    }
  }

  /// Check Bluetooth access only when looking up or connecting to a printer.
  Future<void> requestPermissions() async {
    if (kIsWeb) return;
    try {
      final permissions = switch (defaultTargetPlatform) {
        TargetPlatform.android => [Permission.bluetoothConnect, Permission.bluetoothScan],
        TargetPlatform.iOS => [Permission.bluetooth],
        _ => <Permission>[],
      };
      final pending = <Permission>[];
      for (final permission in permissions) {
        if ((await permission.status).isDenied) pending.add(permission);
      }
      if (pending.isNotEmpty) await pending.request();
    } catch (e) {
      if (kDebugMode) print('Error requesting permissions: $e');
    }
  }

  /// Check if Bluetooth is powered ON on the mobile device with quick timeout
  Future<bool> isBluetoothOn() async {
    if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.linux)) {
      return true;
    }
    try {
      final bool enabled = await PrintBluetoothThermal.bluetoothEnabled
          .timeout(const Duration(milliseconds: 1500), onTimeout: () => true);
      return enabled;
    } catch (e) {
      if (kDebugMode) print('Error checking if bluetooth is enabled: $e');
      return false;
    }
  }

  /// Check if any configured LAN or native Bluetooth/Windows printer is currently connected
  Future<bool> isConnected() async {
    await PrinterSettingsService().ensureInitialized();
    final hasConnectedNetworkPrinter = PrinterSettingsService()
        .connectedPrinters
        .any((p) => p.transport == PrinterTransport.network);
    if (hasConnectedNetworkPrinter) {
      return true;
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      final defaultPrinter = await WindowsPrinterService().getActiveDefaultPrinter();
      return defaultPrinter != null;
    }
    if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.linux)) {
      return false;
    }
    try {
      final bool connected = await PrintBluetoothThermal.connectionStatus
          .timeout(const Duration(milliseconds: 1500), onTimeout: () => false);
      return connected;
    } catch (e) {
      if (kDebugMode) print('Error checking bluetooth connection status: $e');
      return false;
    }
  }

  /// Get saved printer details with in-memory cache support
  Future<Map<String, String?>> getSavedPrinter({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedSavedPrinter != null) {
      return _cachedSavedPrinter!;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final result = {
        'address': prefs.getString(_prefKeyPrinterAddress),
        'name': prefs.getString(_prefKeyPrinterName),
      };
      _cachedSavedPrinter = result;
      return result;
    } catch (e) {
      return _cachedSavedPrinter ?? {'address': null, 'name': null};
    }
  }

  /// Get list of paired Bluetooth devices on the mobile device with caching & timeout protection
  Future<List<BluetoothInfo>> getBondedDevices({bool forceRefresh = false}) async {
    if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.linux)) {
      return [];
    }
    if (!forceRefresh && _cachedBondedDevices != null) {
      return _cachedBondedDevices!;
    }
    try {
      await requestPermissions();
      final List<BluetoothInfo> devices = await PrintBluetoothThermal.pairedBluetooths
          .timeout(const Duration(milliseconds: 2500), onTimeout: () => _cachedBondedDevices ?? []);
      _cachedBondedDevices = devices;
      return devices;
    } catch (e) {
      if (kDebugMode) print('Error getting bonded bluetooth devices: $e');
      return _cachedBondedDevices ?? [];
    }
  }

  /// Auto-reconnect to saved printer if available
  Future<bool> autoConnectSavedPrinter({bool forceScan = false}) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      final defaultPrinter = await WindowsPrinterService().getActiveDefaultPrinter();
      return defaultPrinter != null;
    }

    final connected = await isConnected();
    if (connected) return true;

    final saved = await getSavedPrinter();
    final savedAddress = saved['address'];

    if (savedAddress != null && savedAddress.isNotEmpty) {
      final devices = await getBondedDevices(forceRefresh: forceScan);
      BluetoothInfo? targetDevice;

      for (var device in devices) {
        if (device.macAdress.toLowerCase().trim() == savedAddress.toLowerCase().trim()) {
          targetDevice = device;
          break;
        }
      }

      if (targetDevice != null) {
        return await connect(targetDevice);
      } else {
        // Create fallback device with saved MAC address
        final fallbackDevice = BluetoothInfo(
          name: saved['name'] ?? 'Saved Printer',
          macAdress: savedAddress,
        );
        return await connect(fallbackDevice);
      }
    }
    return false;
  }

  /// Connect to a specific Bluetooth printer device
  Future<bool> connect(BluetoothInfo device) async {
    try {
      _isConnecting = true;

      await requestPermissions();

      // Disconnect any existing socket connection to free the RFCOMM channel
      try {
        await PrintBluetoothThermal.disconnect;
      } catch (_) {}
      await Future.delayed(const Duration(milliseconds: 150));

      final String macAddress = device.macAdress.trim();
      final String deviceName = device.name.trim().isNotEmpty ? device.name.trim() : 'Thermal Printer';

      // Attempt 1: Initial connection
      bool success = await PrintBluetoothThermal.connect(macPrinterAddress: macAddress)
          .timeout(const Duration(seconds: 4), onTimeout: () => false);

      // Attempt 2: Quick retry if attempt 1 returned false
      if (!success) {
        await Future.delayed(const Duration(milliseconds: 300));
        success = await PrintBluetoothThermal.connect(macPrinterAddress: macAddress)
            .timeout(const Duration(seconds: 3), onTimeout: () => false);
      }

      if (success) {
        _selectedDevice = BluetoothInfo(name: deviceName, macAdress: macAddress);

        // Save preference and update cache
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_prefKeyPrinterAddress, macAddress);
        await prefs.setString(_prefKeyPrinterName, deviceName);
        _cachedSavedPrinter = {'address': macAddress, 'name': deviceName};
      }

      _isConnecting = false;
      return success;
    } catch (e) {
      _isConnecting = false;
      if (kDebugMode) print('Failed to connect to printer: $e');
      return false;
    }
  }

  /// Disconnect current printer
  Future<bool> disconnect() async {
    try {
      final bool result = await PrintBluetoothThermal.disconnect;
      _selectedDevice = null;
      return result;
    } catch (e) {
      if (kDebugMode) print('Error disconnecting printer: $e');
      return false;
    }
  }

  /// Print test receipt (Bill or KOT sample)
  Future<bool> printTestReceipt({RestaurantModel? restaurant, bool isKot = false, WindowsPrinterInfo? windowsPrinter}) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      final target = windowsPrinter ?? await WindowsPrinterService().getActiveDefaultPrinter();
      if (target == null) return false;

      try {
        final profile = await getCapabilityProfile();
        final generator = Generator(PaperSize.mm58, profile);
        List<int> bytes = [];
        final restName = restaurant?.name.isNotEmpty == true ? restaurant!.name : 'Apna POS Outlet';

        if (isKot) {
          bytes += generator.text(
            'KOT TEST',
            styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size2, width: PosTextSize.size1),
          );
          bytes += generator.text(restName, styles: const PosStyles(align: PosAlign.center, bold: true));
          bytes += generator.text('Dine In-Table 01', styles: const PosStyles(align: PosAlign.center, bold: true));
          bytes += generator.text(DateFormat('dd-MM-yyyy,hh:mm:ss a').format(DateTime.now()).toLowerCase(), styles: const PosStyles(align: PosAlign.center));
          bytes += generator.hr(ch: '-');
          bytes += generator.row([
            PosColumn(text: 'Sn', width: 2, styles: const PosStyles(bold: true, align: PosAlign.left)),
            PosColumn(text: 'Items', width: 8, styles: const PosStyles(bold: true, align: PosAlign.left)),
            PosColumn(text: 'Qty', width: 2, styles: const PosStyles(bold: true, align: PosAlign.right)),
          ]);
          bytes += generator.hr(ch: '-');
          bytes += generator.row([
            PosColumn(text: '1', width: 2, styles: const PosStyles(align: PosAlign.left, bold: true)),
            PosColumn(text: 'Chicken Masala', width: 8, styles: const PosStyles(align: PosAlign.left)),
            PosColumn(text: '1', width: 2, styles: const PosStyles(align: PosAlign.right, bold: true)),
          ]);
          bytes += generator.hr(ch: '-');
          bytes += generator.text('Thank you for dining with us!', styles: const PosStyles(align: PosAlign.center));
        } else {
          final restAddress = restaurant?.address.isNotEmpty == true ? restaurant!.address : 'Main Market, City Center';
          final restPhone = restaurant?.phone.isNotEmpty == true ? restaurant!.phone : '+91 98765 43210';
          bytes += generator.text(restName, styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size2, width: PosTextSize.size2));
          bytes += generator.text(restAddress, styles: const PosStyles(align: PosAlign.center));
          bytes += generator.text('Tel: $restPhone', styles: const PosStyles(align: PosAlign.center));
          bytes += generator.hr();
          bytes += generator.text('THERMAL PRINTER TEST', styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size1));
          bytes += generator.text('Status: Connected & Ready (${target.name})', styles: const PosStyles(align: PosAlign.center));
          bytes += generator.hr();
          bytes += generator.text('Thank you for using Apna POS', styles: const PosStyles(align: PosAlign.center));
        }
        bytes += generator.feed(3);
        return await WindowsPrinterService().printRawBytes(target, bytes, docName: 'Apna POS Test');
      } catch (e) {
        if (kDebugMode) print('Error printing test receipt on Windows: $e');
        return false;
      }
    }

    bool connected = await isConnected();
    if (!connected) {
      connected = await autoConnectSavedPrinter();
      if (!connected) return false;
    }

    try {
      final profile = await getCapabilityProfile();
      final generator = Generator(PaperSize.mm58, profile);
      List<int> bytes = [];

      final restName = restaurant?.name.isNotEmpty == true ? restaurant!.name : 'Apna POS Outlet';

      if (isKot) {
        bytes += generator.text(
          'KOT',
          styles: const PosStyles(
            align: PosAlign.center,
            bold: true,
            height: PosTextSize.size2,
            width: PosTextSize.size1,
          ),
        );
        bytes += generator.text(
          restName,
          styles: const PosStyles(align: PosAlign.center, bold: true),
        );
        bytes += generator.text(
          'DineIn',
          styles: const PosStyles(align: PosAlign.center),
        );
        bytes += generator.text(
          'Dine In-Table 01',
          styles: const PosStyles(align: PosAlign.center, bold: true),
        );
        bytes += generator.text(
          DateFormat('dd-MM-yyyy,hh:mm:ss a').format(DateTime.now()).toLowerCase(),
          styles: const PosStyles(align: PosAlign.center),
        );
        bytes += generator.hr(ch: '-');
        bytes += generator.row([
          PosColumn(text: 'Sn', width: 2, styles: const PosStyles(bold: true, align: PosAlign.left)),
          PosColumn(text: 'Items', width: 8, styles: const PosStyles(bold: true, align: PosAlign.left)),
          PosColumn(text: 'Qty', width: 2, styles: const PosStyles(bold: true, align: PosAlign.right)),
        ]);
        bytes += generator.hr(ch: '-');
        bytes += generator.row([
          PosColumn(text: '1', width: 2, styles: const PosStyles(align: PosAlign.left, bold: true)),
          PosColumn(text: 'Chicken Masala', width: 8, styles: const PosStyles(align: PosAlign.left)),
          PosColumn(text: '1', width: 2, styles: const PosStyles(align: PosAlign.right, bold: true)),
        ]);
        bytes += generator.row([
          PosColumn(text: '2', width: 2, styles: const PosStyles(align: PosAlign.left, bold: true)),
          PosColumn(text: 'Chicken Handi', width: 8, styles: const PosStyles(align: PosAlign.left)),
          PosColumn(text: '1', width: 2, styles: const PosStyles(align: PosAlign.right, bold: true)),
        ]);
        bytes += generator.hr(ch: '-');
        bytes += generator.text(
          'Thank you for dining with us!',
          styles: const PosStyles(align: PosAlign.center),
        );
      } else {
        final restAddress = restaurant?.address.isNotEmpty == true ? restaurant!.address : 'Main Market, City Center';
        final restPhone = restaurant?.phone.isNotEmpty == true ? restaurant!.phone : '+91 98765 43210';

        bytes += generator.text(
          restName,
          styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size2, width: PosTextSize.size2),
        );
        bytes += generator.text(restAddress, styles: const PosStyles(align: PosAlign.center));
        bytes += generator.text('Tel: $restPhone', styles: const PosStyles(align: PosAlign.center));
        bytes += generator.hr();

        bytes += generator.text(
          'THERMAL PRINTER TEST',
          styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size1),
        );
        bytes += generator.text('Status: Connected & Ready!', styles: const PosStyles(align: PosAlign.center));
        bytes += generator.hr();
        bytes += generator.text('Thank you for using Apna POS', styles: const PosStyles(align: PosAlign.center));
      }

      bytes += generator.feed(2);
      bytes += generator.cut();

      return await PrintBluetoothThermal.writeBytes(bytes);
    } catch (e) {
      if (kDebugMode) print('Error printing test receipt: $e');
      return false;
    }
  }

  String _formatAmount(double val) {
    if (val % 1 == 0) {
      return val.toInt().toString();
    }
    return val.toStringAsFixed(2);
  }

  String _toAscii(String text) {
    return text
        .replaceAll('₹', 'Rs. ')
        .replaceAll('•', '-')
        .replaceAll('–', '-')
        .replaceAll('—', '-')
        .replaceAll(RegExp(r'[^\x20-\x7E]'), '');
  }

  /// Generates a high-contrast raster bitmap QR image optimized for 58mm thermal printers
  Future<img.Image?> _generateQrRaster(String data, {double size = 220}) async {
    try {
      final painter = QrPainter(
        data: data,
        version: QrVersions.auto,
        errorCorrectionLevel: QrErrorCorrectLevel.M,
        gapless: true,
        eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Color(0xFF000000)),
        dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Color(0xFF000000)),
      );

      final byteData = await painter.toImageData(size, format: ui.ImageByteFormat.png);
      if (byteData != null) {
        final decoded = img.decodeImage(byteData.buffer.asUint8List());
        if (decoded != null) {
          return img.grayscale(decoded);
        }
      }
    } catch (e) {
      if (kDebugMode) print('[_generateQrRaster] Error: $e');
    }
    return null;
  }

  /// Loads company / restaurant profile logo from network, local file, asset or base64 and optimizes for thermal print
  Future<img.Image?> _loadCompanyLogo({UserModel? user, RestaurantModel? restaurant}) async {
    try {
      String photoPath = user?.profilePhotoPath?.trim() ?? '';
      if (photoPath.isEmpty) {
        final dbUser = DatabaseService().currentUser;
        photoPath = dbUser?.profilePhotoPath?.trim() ?? '';
      }

      // 0. Fast In-Memory Cache Check (0ms delay)
      if (_cachedFormattedLogo != null && _cachedLogoKey == photoPath) {
        return _cachedFormattedLogo;
      }

      Uint8List? imageBytes;

      if (photoPath.isNotEmpty) {
        // 1. Local filesystem path check (handles Windows / Android absolute paths & file:// URIs)
        if (!kIsWeb) {
          try {
            final cleanPath = photoPath.replaceFirst('file://', '');
            final file = File(cleanPath);
            if (file.existsSync()) {
              imageBytes = await file.readAsBytes();
            }
          } catch (_) {}
        }

        // 2. Base64 encoded image check
        if (imageBytes == null && (photoPath.startsWith('data:image') || (photoPath.length > 60 && !photoPath.startsWith('http') && !photoPath.startsWith('/') && !photoPath.contains('\\')))) {
          try {
            final cleanBase64 = photoPath.contains(',') ? photoPath.split(',').last : photoPath;
            imageBytes = base64Decode(cleanBase64.trim());
          } catch (_) {}
        }

        // 3. Asset path check
        if (imageBytes == null && photoPath.startsWith('assets/')) {
          try {
            final byteData = await rootBundle.load(photoPath);
            imageBytes = byteData.buffer.asUint8List();
          } catch (_) {}
        }

        // 4. Remote HTTP / Server media URL check (resolves relative server paths like /uploads/...)
        if (imageBytes == null) {
          final resolvedUrl = ApiEndpoints.resolveMediaUrl(photoPath);
          if (resolvedUrl.startsWith('http://') || resolvedUrl.startsWith('https://')) {
            try {
              final response = await http.get(Uri.parse(resolvedUrl)).timeout(const Duration(seconds: 4));
              if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
                imageBytes = response.bodyBytes;
              }
            } catch (e) {
              if (kDebugMode) print('[_loadCompanyLogo] Error downloading logo from $resolvedUrl: $e');
            }
          }
        }
      }

      // 5. Fallback to bundled brand logo if user logo is not found or failed to load
      if (imageBytes == null || imageBytes.isEmpty) {
        for (final fallbackAsset in ['assets/images/apna_pos_brand_logo.png', 'assets/images/logo.png', 'assets/images/logoq.png']) {
          try {
            final byteData = await rootBundle.load(fallbackAsset);
            imageBytes = byteData.buffer.asUint8List();
            if (imageBytes.isNotEmpty) break;
          } catch (_) {}
        }
      }

      if (imageBytes != null && imageBytes.isNotEmpty) {
        final decoded = img.decodeImage(imageBytes);
        if (decoded != null) {
          final formatted = _formatCircularLogo(decoded, targetSize: 320, borderWidth: 4.0);
          _cachedFormattedLogo = formatted;
          _cachedLogoKey = photoPath;
          return formatted;
        }
      }
    } catch (e) {
      if (kDebugMode) print('[_loadCompanyLogo] Error loading logo: $e');
    }
    return null;
  }

  /// Formats an image into a circle with a crisp outline border line on a solid white background
  img.Image _formatCircularLogo(img.Image src, {int targetSize = 320, double borderWidth = 4.0}) {
    // 1. Crop to center square so aspect ratio stays 1:1
    final minDim = src.width < src.height ? src.width : src.height;
    final srcX = (src.width - minDim) ~/ 2;
    final srcY = (src.height - minDim) ~/ 2;
    final squareCrop = img.copyCrop(src, x: srcX, y: srcY, width: minDim, height: minDim);

    // 2. Resize to target size (320x320 dots, multiple of 8)
    final resized = img.copyResize(
      squareCrop,
      width: targetSize,
      height: targetSize,
      interpolation: img.Interpolation.cubic,
    );

    // 3. Composite onto solid white background to eliminate PNG transparency blackness
    final canvas = img.Image(width: targetSize, height: targetSize);
    img.fill(canvas, color: img.ColorRgba8(255, 255, 255, 255));
    img.compositeImage(canvas, resized);

    // 4. Apply circular mask and crisp circular outline border
    final double center = targetSize / 2.0;
    final double outerRadius = center - 4.0; // 156.0 for 320 size (leaves 4px white margin)
    final double innerRadius = outerRadius - borderWidth; // 152.0 (4px solid black circular line)

    for (int y = 0; y < targetSize; y++) {
      for (int x = 0; x < targetSize; x++) {
        final double dx = (x + 0.5) - center;
        final double dy = (y + 0.5) - center;
        final double dist = math.sqrt(dx * dx + dy * dy);

        if (dist > outerRadius) {
          // Outside the circular frame -> clean white paper background
          canvas.setPixelRgba(x, y, 255, 255, 255, 255);
        } else if (dist >= innerRadius) {
          // Circular border line -> solid black stroke
          canvas.setPixelRgba(x, y, 0, 0, 0, 255);
        }
        // Inside innerRadius: preserves the crisp logo image
      }
    }

    return img.grayscale(canvas);
  }

  /// Builds ESC/POS binary byte stream for Bill Receipt
  Future<List<int>> _buildBillBytes({
    required Generator generator,
    required OrderModel order,
    RestaurantModel? restaurant,
    UserModel? user,
    String currency = '₹',
  }) async {
    List<int> bytes = [];

    final restName = _toAscii(restaurant?.name.isNotEmpty == true ? restaurant!.name : 'Apna POS Store');
    final restPhone = _toAscii(restaurant?.phone.isNotEmpty == true ? restaurant!.phone : '+91 98765 43210');
    final gstNumber = _toAscii(restaurant?.gstNumber.isNotEmpty == true ? restaurant!.gstNumber : '');
    final safeCurrency = (currency == '₹' || currency.contains('₹')) ? 'Rs.' : _toAscii(currency);
    final double cgstAmount = order.taxAmount / 2;
    final double sgstAmount = order.taxAmount / 2;

    // 1. Company Logo Raster (Centered on 58mm thermal roll, enlarged & crisp)
    try {
      final logoImage = await _loadCompanyLogo(user: user, restaurant: restaurant);
      if (logoImage != null) {
        bytes += generator.imageRaster(logoImage, align: PosAlign.center);
        bytes += generator.feed(1);
      }
    } catch (e) {
      if (kDebugMode) print('Error printing logo: $e');
    }

    // 2. Restaurant Header Info (Standard Size1)
    bytes += generator.text(
      restName,
      styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size1, width: PosTextSize.size1),
    );
    if (restPhone.isNotEmpty) {
      bytes += generator.text('Mob: $restPhone', styles: const PosStyles(align: PosAlign.center, height: PosTextSize.size1));
    }

    // 3. Order Details
    final orderTypeStr = order.orderType == OrderType.dineIn
        ? 'DineIn'
        : (order.orderType == OrderType.takeaway ? 'Takeaway' : 'Delivery');

    bytes += generator.text(orderTypeStr, styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size1));

    if (order.orderType == OrderType.dineIn && order.tableNumber != null && order.tableNumber!.isNotEmpty) {
      final tableClean = order.tableNumber!.replaceAll(RegExp(r'[^0-9]'), '');
      final tableDisplay = tableClean.isNotEmpty ? 'Table $tableClean' : order.tableNumber!;
      bytes += generator.text('Dine In - $tableDisplay', styles: const PosStyles(align: PosAlign.center, bold: true));
    }

    if (order.customerName != null && order.customerName!.isNotEmpty) {
      bytes += generator.text('Customer Name: ${_toAscii(order.customerName!.toUpperCase())}', styles: const PosStyles(align: PosAlign.center, bold: true));
    }
    if (order.customerPhone != null && order.customerPhone!.isNotEmpty) {
      bytes += generator.text('Customer Mobile: ${_toAscii(order.customerPhone!)}', styles: const PosStyles(align: PosAlign.center, bold: true));
    }

    final dt = order.createdDateTime;
    final dateStr = DateFormat('dd-MM-yyyy hh:mm:ss a').format(dt);
    bytes += generator.text(dateStr, styles: const PosStyles(align: PosAlign.center));

    bytes += generator.text('Invoice: #${_toAscii(order.displayInvoiceNumber)}', styles: const PosStyles(align: PosAlign.center, bold: true));
    if (gstNumber.isNotEmpty) {
      bytes += generator.text('GST: #$gstNumber', styles: const PosStyles(align: PosAlign.center, bold: true));
    }

    if (order.orderType == OrderType.delivery && order.deliveryAddress != null && order.deliveryAddress!.isNotEmpty) {
      bytes += generator.text('Delivery Address: ${_toAscii(order.deliveryAddress!)}', styles: const PosStyles(align: PosAlign.center));
    }

    bytes += generator.hr(ch: '-');

    // 4. Items Table Header (4 Columns: ITEM, QTY, RATE, TOTAL)
    bytes += generator.row([
      PosColumn(text: 'ITEM', width: 5, styles: const PosStyles(bold: true, align: PosAlign.left)),
      PosColumn(text: 'QTY', width: 2, styles: const PosStyles(bold: true, align: PosAlign.center)),
      PosColumn(text: 'RATE', width: 2, styles: const PosStyles(bold: true, align: PosAlign.right)),
      PosColumn(text: 'TOTAL', width: 3, styles: const PosStyles(bold: true, align: PosAlign.right)),
    ]);
    bytes += generator.hr(ch: '-');

    // 5. Items List
    for (int i = 0; i < order.items.length; i++) {
      final cartItem = order.items[i];
      final rateStr = _formatAmount(cartItem.item.price);
      final lineTotalStr = _formatAmount(cartItem.totalPrice);

      bytes += generator.row([
        PosColumn(text: _toAscii(cartItem.item.name), width: 5, styles: const PosStyles(bold: true, align: PosAlign.left)),
        PosColumn(text: '${cartItem.quantity}', width: 2, styles: const PosStyles(align: PosAlign.center)),
        PosColumn(text: rateStr, width: 2, styles: const PosStyles(align: PosAlign.right)),
        PosColumn(text: lineTotalStr, width: 3, styles: const PosStyles(bold: true, align: PosAlign.right)),
      ]);
    }

    bytes += generator.hr(ch: '-');

    // 6. Financials Summary
    bytes += generator.row([
      PosColumn(text: 'Sub Total', width: 7),
      PosColumn(text: '$safeCurrency${_formatAmount(order.subtotal)}', width: 5, styles: const PosStyles(align: PosAlign.right)),
    ]);
    if (order.discountAmount > 0) {
      bytes += generator.row([
        PosColumn(text: 'Discount', width: 7),
        PosColumn(text: '-$safeCurrency${_formatAmount(order.discountAmount)}', width: 5, styles: const PosStyles(align: PosAlign.right)),
      ]);
    }
    if (order.taxAmount > 0) {
      bytes += generator.row([
        PosColumn(text: 'CGST', width: 7),
        PosColumn(text: '$safeCurrency${_formatAmount(cgstAmount)}', width: 5, styles: const PosStyles(align: PosAlign.right)),
      ]);
      bytes += generator.row([
        PosColumn(text: 'SGST', width: 7),
        PosColumn(text: '$safeCurrency${_formatAmount(sgstAmount)}', width: 5, styles: const PosStyles(align: PosAlign.right)),
      ]);
    }
    if (order.tipAmount > 0) {
      bytes += generator.row([
        PosColumn(text: 'Tip', width: 7),
        PosColumn(text: '+$safeCurrency${_formatAmount(order.tipAmount)}', width: 5, styles: const PosStyles(align: PosAlign.right)),
      ]);
    }
    if (order.deliveryCharge > 0) {
      bytes += generator.row([
        PosColumn(text: 'Delivery Charge', width: 7),
        PosColumn(text: '+$safeCurrency${_formatAmount(order.deliveryCharge)}', width: 5, styles: const PosStyles(align: PosAlign.right)),
      ]);
    }
    if (order.roundOff.abs() > 0.001) {
      final sign = order.roundOff >= 0 ? '+' : '';
      bytes += generator.row([
        PosColumn(text: 'Round Off', width: 7),
        PosColumn(text: '$sign$safeCurrency${_formatAmount(order.roundOff)}', width: 5, styles: const PosStyles(align: PosAlign.right)),
      ]);
    }

    bytes += generator.hr(ch: '-');

    // 7. Net Amount Payable
    bytes += generator.row([
      PosColumn(
        text: 'Total Amount',
        width: 6,
        styles: const PosStyles(bold: true, height: PosTextSize.size1, width: PosTextSize.size1),
      ),
      PosColumn(
        text: '$safeCurrency${_formatAmount(order.totalAmount)}',
        width: 6,
        styles: const PosStyles(bold: true, align: PosAlign.right, height: PosTextSize.size1, width: PosTextSize.size1),
      ),
    ]);
    bytes += generator.hr(ch: '-');

    bytes += generator.row([
      PosColumn(text: 'Payment Method', width: 6),
      PosColumn(text: _toAscii(order.paymentMethod.toUpperCase()), width: 6, styles: const PosStyles(align: PosAlign.right, bold: true)),
    ]);
    final bool isOrderPaid = order.isPaid || order.paymentStatus.toLowerCase() == 'paid' || order.status == OrderStatus.completed;
    final String paymentStatusStr = isOrderPaid ? 'PAID (COMPLETED)' : 'UNPAID / RUNNING';
    bytes += generator.row([
      PosColumn(text: 'Payment Status', width: 6, styles: const PosStyles(bold: true)),
      PosColumn(text: paymentStatusStr, width: 6, styles: const PosStyles(align: PosAlign.right, bold: true)),
    ]);

    // 8. Dynamic UPI QR Code Section (Always carries exact total payable amount)
    final String upiId = (restaurant?.upiId.isNotEmpty == true)
        ? restaurant!.upiId.trim()
        : 'apnapos@upi';
    final String payeeName = (restaurant?.name.isNotEmpty == true)
        ? restaurant!.name.trim()
        : 'Apna POS Store';
    final String formattedAmount = order.totalAmount.toStringAsFixed(2);

    final String dynamicUpiUrl = 'upi://pay?pa=$upiId&pn=${Uri.encodeComponent(payeeName)}&am=$formattedAmount&cu=INR&tr=${order.orderNumber}&tn=${Uri.encodeComponent("Bill ${order.orderNumber}")}';

    final String qrPayload = (order.qrIntentUrl != null && order.qrIntentUrl!.isNotEmpty && order.qrIntentUrl!.contains('&am='))
        ? order.qrIntentUrl!
        : dynamicUpiUrl;

    if (qrPayload.isNotEmpty) {
      bytes += generator.hr(ch: '-');
      bytes += generator.text(
        'SCAN & PAY WITH ANY UPI APP',
        styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size1),
      );

      // High-contrast, enlarged 220px bitmap QR raster for 100% reliable camera scanning
      try {
        final qrRaster = await _generateQrRaster(qrPayload, size: 220);
        if (qrRaster != null) {
          bytes += generator.imageRaster(qrRaster, align: PosAlign.center);
        } else {
          bytes += generator.qrcode(qrPayload, size: QRSize.size6);
        }
      } catch (_) {
        bytes += generator.qrcode(qrPayload, size: QRSize.size6);
      }

      bytes += generator.text(
        'Amount: $safeCurrency${_formatAmount(order.totalAmount)}',
        styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size1),
      );
      if (upiId.isNotEmpty) {
        bytes += generator.text('UPI ID: ${_toAscii(upiId)}', styles: const PosStyles(align: PosAlign.center, height: PosTextSize.size1));
      }
    }

    bytes += generator.hr(ch: '-');

    // 9. Footer
    bytes += generator.text('Thank you! Visit Again!', styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size1));
    bytes += generator.text('Powered by Apna POS', styles: const PosStyles(align: PosAlign.center, height: PosTextSize.size1));

    // 10. Tear Margin Feed (3 line feed so manual paper tear does not cut the footer text)
    bytes += generator.feed(3);

    return bytes;
  }

  /// Dispatches ESC/POS bytes through [PrinterSettingsService] role assignments when configured.
  /// Returns `true` if delivered, `false` if queued/failed after trying failover candidates,
  /// or `null` when no configured route exists.
  Future<bool?> _tryDispatchViaRole({
    required PrinterRole role,
    required String title,
    required Future<List<int>> Function(PaperSize paperSize, CapabilityProfile profile) buildBytes,
    bool enqueueOnFailure = true,
  }) async {
    final settingsSvc = PrinterSettingsService();
    await settingsSvc.ensureInitialized();
    final route = settingsSvc.resolveRouteForRole(role);
    if (route.primary == null) return null;

    final profile = await getCapabilityProfile();
    final paperSize = settingsSvc.resolvePaperSize(role, explicitTarget: route.primary);
    final bytes = await buildBytes(paperSize, profile);
    return settingsSvc.dispatchEscPosBytes(
      role: role,
      title: title,
      bytes: bytes,
      enqueueOnFailure: enqueueOnFailure,
    );
  }

  /// Print Thermal Bill Receipt for 58mm/80mm Thermal Printer (LAN, Bluetooth, USB, or Windows)
  Future<bool> printBill({
    required OrderModel order,
    RestaurantModel? restaurant,
    UserModel? user,
    String currency = '₹',
    WindowsPrinterInfo? windowsPrinter,
  }) async {
    if (windowsPrinter == null) {
      final routed = await _tryDispatchViaRole(
        role: PrinterRole.bill,
        title: 'Bill ${order.orderNumber}',
        buildBytes: (paperSize, profile) => _buildBillBytes(
          generator: Generator(paperSize, profile),
          order: order,
          restaurant: restaurant,
          user: user,
          currency: currency,
        ),
      );
      if (routed != null) return routed;
    }

    // --- Windows Native / Bluetooth Flow ---
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      final target = windowsPrinter ?? await WindowsPrinterService().getActiveDefaultPrinter();
      if (target == null) {
        if (kDebugMode) print('[printBill] No Windows or Bluetooth printer available.');
        return false;
      }

      try {
        final profile = await getCapabilityProfile();
        final generator = Generator(PrinterSettingsService().resolvePaperSize(PrinterRole.bill), profile);
        final bytes = await _buildBillBytes(
          generator: generator,
          order: order,
          restaurant: restaurant,
          user: user,
          currency: currency,
        );

        return await WindowsPrinterService().printRawBytes(target, bytes, docName: 'Bill ${order.orderNumber}');
      } catch (e) {
        if (kDebugMode) print('Error printing bill on Windows: $e');
        return false;
      }
    }

    // --- Android / iOS Mobile Bluetooth Flow ---
    bool connected = await isConnected();
    if (!connected) {
      connected = await autoConnectSavedPrinter();
      if (!connected) return false;
    }

    try {
      final profile = await getCapabilityProfile();
      final generator = Generator(PrinterSettingsService().resolvePaperSize(PrinterRole.bill), profile);
      final bytes = await _buildBillBytes(
        generator: generator,
        order: order,
        restaurant: restaurant,
        user: user,
        currency: currency,
      );

      return await PrintBluetoothThermal.writeBytes(bytes);
    } catch (e) {
      if (kDebugMode) print('Error sending bill to bluetooth printer: $e');
      return false;
    }
  }

  /// Builds ESC/POS binary byte stream for Kitchen Order Ticket (KOT)
  List<int> _buildKotBytes({
    required Generator generator,
    required OrderModel order,
    RestaurantModel? restaurant,
    String? kotNumber,
    bool isReprint = false,
    List<CartItemModel>? customItemsToPrint,
  }) {
    List<int> bytes = [];

    final restName = restaurant?.name.isNotEmpty == true ? restaurant!.name : 'Apna POS Kitchen';

    final dt = order.createdDateTime;
    final formattedDateTime = DateFormat('dd-MM-yyyy,hh:mm:ss a').format(dt).toLowerCase();

    final orderTypeStr = order.orderType == OrderType.dineIn
        ? 'DineIn'
        : (order.orderType == OrderType.takeaway ? 'Takeaway' : 'Delivery');

    final rawTable = order.tableNumber?.trim() ?? '';
    final tableDigits = rawTable.replaceAll(RegExp(r'[^0-9]'), '');
    final tableTitle = order.orderType == OrderType.dineIn
        ? (rawTable.isNotEmpty
            ? (rawTable.toLowerCase().startsWith('table')
                ? 'Dine In-$rawTable'
                : (tableDigits.isNotEmpty
                    ? 'Dine In-Table ${tableDigits.padLeft(2, '0')}'
                    : 'Dine In-$rawTable'))
            : 'Dine In-Table 01')
        : orderTypeStr;

    // 1. Header: KOT or REPRINT (Centered & Bold)
    final String headerTitle = isReprint
        ? '*** KOT REPRINT ***'
        : ((kotNumber != null && kotNumber.isNotEmpty) ? 'KOT #$kotNumber' : 'KOT');

    bytes += generator.text(
      headerTitle,
      styles: const PosStyles(
        align: PosAlign.center,
        bold: true,
        height: PosTextSize.size2,
        width: PosTextSize.size1,
      ),
    );

    // 2. Restaurant Name (Centered & Bold)
    bytes += generator.text(
      _toAscii(restName),
      styles: const PosStyles(
        align: PosAlign.center,
        bold: true,
        height: PosTextSize.size1,
        width: PosTextSize.size1,
      ),
    );

    // 3. Order Type (DineIn)
    bytes += generator.text(
      orderTypeStr,
      styles: const PosStyles(
        align: PosAlign.center,
        height: PosTextSize.size1,
        width: PosTextSize.size1,
      ),
    );

    // 4. Table Info (Dine In-Table 01)
    bytes += generator.text(
      tableTitle,
      styles: const PosStyles(
        align: PosAlign.center,
        bold: true,
        height: PosTextSize.size1,
        width: PosTextSize.size1,
      ),
    );

    // Customer Name & Phone for Table Orders if available
    if (order.customerName != null && order.customerName!.trim().isNotEmpty && !order.customerName!.toLowerCase().startsWith('guest')) {
      final phonePart = (order.customerPhone != null && order.customerPhone!.trim().isNotEmpty)
          ? ' (${_toAscii(order.customerPhone!)})'
          : '';
      bytes += generator.text(
        'Cust: ${_toAscii(order.customerName!)}$phonePart',
        styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size1),
      );
    }

    // 5. Order Number & Date Time
    if (order.orderNumber.isNotEmpty) {
      bytes += generator.text(
        'Order: #${_toAscii(order.orderNumber)}',
        styles: const PosStyles(align: PosAlign.center, height: PosTextSize.size1),
      );
    }
    bytes += generator.text(
      formattedDateTime,
      styles: const PosStyles(
        align: PosAlign.center,
        height: PosTextSize.size1,
        width: PosTextSize.size1,
      ),
    );

    // 6. Dashed Line Divider
    bytes += generator.hr(ch: '-');

    // 7. Table Header (Sn | Items | Qty)
    bytes += generator.row([
      PosColumn(
        text: 'Sn',
        width: 2,
        styles: const PosStyles(bold: true, align: PosAlign.left),
      ),
      PosColumn(
        text: 'Items',
        width: 8,
        styles: const PosStyles(bold: true, align: PosAlign.left),
      ),
      PosColumn(
        text: 'Qty',
        width: 2,
        styles: const PosStyles(bold: true, align: PosAlign.right),
      ),
    ]);

    // 8. Dashed Line Divider
    bytes += generator.hr(ch: '-');

    // 9. Items List (Resolve pending delta items or full reprint list)
    final List<CartItemModel> itemsToPrint = customItemsToPrint ??
        (isReprint
            ? order.items
            : (order.items.any((i) => i.pendingKotQuantity > 0)
                ? order.items.where((i) => i.pendingKotQuantity > 0).toList()
                : order.items));

    for (int i = 0; i < itemsToPrint.length; i++) {
      final cartItem = itemsToPrint[i];
      final sn = '${i + 1}';
      final itemName = _toAscii(cartItem.item.name);

      // Format quantity: if increased on existing sent item, format as +X, else normal qty
      String qtyStr;
      if (isReprint) {
        qtyStr = '${cartItem.quantity}';
      } else if (cartItem.kotQuantity > 0 && cartItem.pendingKotQuantity > 0) {
        qtyStr = '+${cartItem.pendingKotQuantity}';
      } else if (cartItem.pendingKotQuantity > 0) {
        qtyStr = '${cartItem.pendingKotQuantity}';
      } else {
        qtyStr = '${cartItem.quantity}';
      }

      bytes += generator.row([
        PosColumn(
          text: sn,
          width: 2,
          styles: const PosStyles(align: PosAlign.left, bold: true),
        ),
        PosColumn(
          text: itemName,
          width: 8,
          styles: const PosStyles(align: PosAlign.left),
        ),
        PosColumn(
          text: qtyStr,
          width: 2,
          styles: const PosStyles(align: PosAlign.right, bold: true),
        ),
      ]);

      final cleanItemNote = cartItem.kotDisplayNote;
      if (cleanItemNote != null && cleanItemNote.isNotEmpty) {
        bytes += generator.text(
          '  * Note: ${_toAscii(cleanItemNote)}',
          styles: const PosStyles(
            align: PosAlign.left,
            fontType: PosFontType.fontB,
          ),
        );
      }
    }

    final cleanOrderNote = order.notes?.trim() ?? '';
    if (cleanOrderNote.isNotEmpty) {
      final noteLines = cleanOrderNote
          .split(RegExp(r'\r?\n|\s+\|\s+'))
          .map((s) => _toAscii(s.trim()))
          .where((s) => s.isNotEmpty)
          .toList();
      if (noteLines.isNotEmpty) {
        bytes += generator.hr(ch: '-');
        bytes += generator.text(
          'CUSTOMER NOTE:',
          styles: const PosStyles(
            align: PosAlign.left,
            bold: true,
            height: PosTextSize.size1,
            width: PosTextSize.size1,
          ),
        );
        for (final line in noteLines) {
          bytes += generator.text(
            '  * $line',
            styles: const PosStyles(
              align: PosAlign.left,
              bold: true,
              height: PosTextSize.size1,
              width: PosTextSize.size1,
            ),
          );
        }
      }
    }

    // 10. Dashed Line Divider
    bytes += generator.hr(ch: '-');

    // 11. Thank you message
    bytes += generator.text(
      'Thank you for dining with us!',
      styles: const PosStyles(
        align: PosAlign.center,
        height: PosTextSize.size1,
        width: PosTextSize.size1,
      ),
    );

    // 12. Tear Margin Feed (3 line feed so manual paper tear does not cut the footer text)
    bytes += generator.feed(3);

    return bytes;
  }

  /// Print Kitchen Order Ticket (KOT) Thermal Receipt for configured KOT/Bill printer
  Future<bool> printKOT({
    required OrderModel order,
    RestaurantModel? restaurant,
    String? kotNumber,
    bool isReprint = false,
    List<CartItemModel>? customItemsToPrint,
    WindowsPrinterInfo? windowsPrinter,
  }) async {
    if (windowsPrinter == null) {
      final routed = await _tryDispatchViaRole(
        role: PrinterRole.kot,
        title: 'KOT ${order.orderNumber}',
        buildBytes: (paperSize, profile) async => _buildKotBytes(
          generator: Generator(paperSize, profile),
          order: order,
          restaurant: restaurant,
          kotNumber: kotNumber,
          isReprint: isReprint,
          customItemsToPrint: customItemsToPrint,
        ),
      );
      if (routed != null) return routed;
    }

    // --- Windows Native / Bluetooth Flow ---
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      final target = windowsPrinter ?? await WindowsPrinterService().getActiveDefaultPrinter();
      if (target == null) {
        if (kDebugMode) print('[printKOT] No Windows or Bluetooth printer available.');
        return false;
      }

      try {
        final profile = await getCapabilityProfile();
        final generator = Generator(PrinterSettingsService().resolvePaperSize(PrinterRole.kot), profile);
        final bytes = _buildKotBytes(
          generator: generator,
          order: order,
          restaurant: restaurant,
          kotNumber: kotNumber,
          isReprint: isReprint,
          customItemsToPrint: customItemsToPrint,
        );

        return await WindowsPrinterService().printRawBytes(target, bytes, docName: 'KOT ${order.orderNumber}');
      } catch (e) {
        if (kDebugMode) print('Error sending KOT to Windows printer: $e');
        return false;
      }
    }

    // --- Android / iOS Mobile Bluetooth Flow ---
    bool connected = await isConnected();
    if (!connected) {
      connected = await autoConnectSavedPrinter();
      if (!connected) return false;
    }

    try {
      final profile = await getCapabilityProfile();
      final generator = Generator(PrinterSettingsService().resolvePaperSize(PrinterRole.kot), profile);
      final bytes = _buildKotBytes(
        generator: generator,
        order: order,
        restaurant: restaurant,
        kotNumber: kotNumber,
        isReprint: isReprint,
        customItemsToPrint: customItemsToPrint,
      );

      return await PrintBluetoothThermal.writeBytes(bytes);
    } catch (e) {
      if (kDebugMode) print('Error sending KOT to thermal printer: $e');
      return false;
    }
  }

  /// Prints a compact thermal sales/settlement summary report via [PrinterRole.report].
  Future<bool> printReportSummary({
    required String reportTitle,
    required Map<String, String> metrics,
    RestaurantModel? restaurant,
  }) async {
    final routed = await _tryDispatchViaRole(
      role: PrinterRole.report,
      title: reportTitle,
      buildBytes: (paperSize, profile) async {
        final generator = Generator(paperSize, profile);
        final restName = restaurant?.name.isNotEmpty == true ? restaurant!.name : 'Apna POS';
        final bytes = <int>[
          ...generator.text(
            restName,
            styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size2),
          ),
          ...generator.text(reportTitle, styles: const PosStyles(align: PosAlign.center, bold: true)),
          ...generator.text(
            DateFormat('dd-MM-yyyy hh:mm a').format(DateTime.now()),
            styles: const PosStyles(align: PosAlign.center),
          ),
          ...generator.hr(ch: '-'),
          for (final entry in metrics.entries)
            ...generator.row([
              PosColumn(text: entry.key, width: 7, styles: const PosStyles(bold: true)),
              PosColumn(text: entry.value, width: 5, styles: const PosStyles(align: PosAlign.right)),
            ]),
          ...generator.hr(ch: '-'),
          ...generator.feed(3),
        ];
        return bytes;
      },
    );
    return routed ?? false;
  }

  /// Auto-prints a KOT when an incoming order (Storefront, Dine-In, or WhatsApp)
  /// is accepted, ONLY if a printer is actually connected/configured.
  /// Returns true if KOT was printed; returns false cleanly without dialogs or errors
  /// when no printer is connected so order acceptance always succeeds.
  Future<bool> printKotIfConnected({
    required OrderModel order,
    RestaurantModel? restaurant,
    String? kotNumber,
    List<CartItemModel>? customItemsToPrint,
  }) async {
    final bool hasCustom = customItemsToPrint != null && customItemsToPrint.isNotEmpty;
    if (order.items.isEmpty && !hasCustom) return false;
    if (!hasCustom && !order.items.any((i) => i.hasPendingKot)) return false;

    final int pendingUnits = hasCustom
        ? customItemsToPrint.fold<int>(
            0,
            (s, i) => s + (i.pendingKotQuantity > 0 ? i.pendingKotQuantity : i.quantity),
          )
        : order.items.fold<int>(0, (s, i) => s + i.pendingKotQuantity);
    final baseKey = (order.id.isNotEmpty ? order.id : order.orderNumber).trim();
    final guardKey = baseKey.isNotEmpty ? '$baseKey:$pendingUnits' : '';
    if (guardKey.isNotEmpty && !_inFlightAutoKotKeys.add(guardKey)) {
      return false;
    }

    try {
      bool printed = false;

      if (testAutoPrintIsConnected != null) {
        final connected = await testAutoPrintIsConnected!();
        if (!connected) return false;
        printed = testAutoPrintKot != null
            ? await testAutoPrintKot!(order, restaurant, kotNumber)
            : true;
      } else {
        if (kIsWeb) return false;
        await PrinterSettingsService().ensureInitialized();
        final configuredRoute = PrinterSettingsService().resolveRouteForRole(PrinterRole.kot);
        if (configuredRoute.primary != null) {
          final routed = await _tryDispatchViaRole(
            role: PrinterRole.kot,
            title: 'KOT ${order.orderNumber}',
            enqueueOnFailure: false,
            buildBytes: (paperSize, profile) async => _buildKotBytes(
              generator: Generator(paperSize, profile),
              order: order,
              restaurant: restaurant,
              kotNumber: kotNumber,
              customItemsToPrint: customItemsToPrint,
            ),
          );
          if (routed == true) printed = true;
        }

        if (!printed) {
          if (defaultTargetPlatform == TargetPlatform.macOS ||
              defaultTargetPlatform == TargetPlatform.linux) {
            return false;
          } else if (defaultTargetPlatform == TargetPlatform.windows) {
            final winPrinterSvc = WindowsPrinterService();
            final printers = await winPrinterSvc.getInstalledPrinters();
            if (printers.isEmpty) return false;

            final savedName = await winPrinterSvc.getSavedPrinterName();
            WindowsPrinterInfo? target;

            if (savedName != null && savedName.trim().isNotEmpty) {
              final cleanSaved = savedName.trim().toLowerCase();
              for (final p in printers) {
                if (p.name.toLowerCase() == cleanSaved ||
                    (p.portName.isNotEmpty && p.portName.toLowerCase() == cleanSaved)) {
                  target = p;
                  break;
                }
              }
              target ??= printers
                  .where(
                    (p) =>
                        p.name.toLowerCase().contains(cleanSaved) ||
                        cleanSaved.contains(p.name.toLowerCase()),
                  )
                  .firstOrNull;
            }

            if (target == null) {
              final defaultPrinter = printers.where((p) => p.isDefault).firstOrNull;
              if (defaultPrinter != null && !_isVirtualWindowsPrinter(defaultPrinter)) {
                target = defaultPrinter;
              } else {
                target = printers
                    .where((p) => p.isBluetooth || !_isVirtualWindowsPrinter(p))
                    .firstOrNull;
              }
            }

            if (target == null) return false;
            printed = await printKOT(
              order: order,
              restaurant: restaurant,
              kotNumber: kotNumber,
              windowsPrinter: target,
              customItemsToPrint: customItemsToPrint,
            );
          } else {
            // Android / iOS Bluetooth Thermal Flow
            bool connected = await isConnected();
            if (!connected) {
              final btOn = await isBluetoothOn();
              final saved = await getSavedPrinter(forceRefresh: true);
              final savedAddr = (saved['address'] ?? '').trim();
              if (!btOn || savedAddr.isEmpty) {
                return false;
              }
              connected = await autoConnectSavedPrinter();
            }

            if (!connected) return false;

            final profile = await getCapabilityProfile();
            final paperSize = PrinterSettingsService().resolvePaperSize(PrinterRole.kot);
            final generator = Generator(paperSize, profile);
            final bytes = _buildKotBytes(
              generator: generator,
              order: order,
              restaurant: restaurant,
              kotNumber: kotNumber,
              customItemsToPrint: customItemsToPrint,
            );
            printed = await PrintBluetoothThermal.writeBytes(bytes)
                .timeout(const Duration(seconds: 4), onTimeout: () => false);
          }
        }
      }

      if (printed) {
        for (final item in order.items) {
          if (item.kotQuantity < item.quantity) {
            item.kotQuantity = item.quantity;
          }
        }
        if (order.id.isNotEmpty || order.orderNumber.isNotEmpty) {
          DatabaseService().markOrderKotPrintedLocal(
            order.id,
            orderNumber: order.orderNumber,
            items: order.items,
            kotNumber: order.kotNumber,
          );
        }
      }
      return printed;
    } catch (e) {
      if (kDebugMode) print('[printKotIfConnected] Skipped safely on error: $e');
      return false;
    } finally {
      if (guardKey.isNotEmpty) {
        _inFlightAutoKotKeys.remove(guardKey);
      }
    }
  }

  /// Formats and binarizes/grayscales captured ID card image for thermal raster printing
  img.Image _formatIdCardRaster(img.Image src, {int targetWidth = 384}) {
    final double aspectRatio = src.height / src.width;
    final int targetHeight = (targetWidth * aspectRatio).round();

    final resized = img.copyResize(
      src,
      width: targetWidth,
      height: targetHeight,
      interpolation: img.Interpolation.cubic,
    );

    final canvas = img.Image(width: targetWidth, height: targetHeight);
    img.fill(canvas, color: img.ColorRgba8(255, 255, 255, 255));
    img.compositeImage(canvas, resized);

    return img.grayscale(canvas);
  }

  /// Print Staff ID Card for 58mm/80mm Thermal Printer (Windows Native & Mobile Bluetooth)
  /// Supports printing exact visual raster snapshot from preview if [cardRasterBytes] is provided.
  Future<bool> printStaffIdCard({
    required StaffModel staff,
    RestaurantModel? restaurant,
    UserModel? user,
    Uint8List? cardRasterBytes,
    WindowsPrinterInfo? windowsPrinter,
  }) async {
    // --- Windows Native / Bluetooth Flow ---
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      final target = windowsPrinter ?? await WindowsPrinterService().getActiveDefaultPrinter();
      if (target == null) {
        if (kDebugMode) print('[printStaffIdCard] No Windows or Bluetooth printer available.');
        return false;
      }

      try {
        final profile = await getCapabilityProfile();
        final generator = Generator(PaperSize.mm58, profile);
        final bytes = await _buildStaffIdCardBytes(
          generator: generator,
          staff: staff,
          restaurant: restaurant,
          user: user,
          cardRasterBytes: cardRasterBytes,
        );

        return await WindowsPrinterService().printRawBytes(target, bytes, docName: 'Staff ID ${staff.name}');
      } catch (e) {
        if (kDebugMode) print('Error printing staff id card on Windows: $e');
        return false;
      }
    }

    // --- Android / iOS Mobile Bluetooth Flow ---
    bool connected = await isConnected();
    if (!connected) {
      connected = await autoConnectSavedPrinter();
      if (!connected) return false;
    }

    try {
      final profile = await getCapabilityProfile();
      final generator = Generator(PaperSize.mm58, profile);
      final bytes = await _buildStaffIdCardBytes(
        generator: generator,
        staff: staff,
        restaurant: restaurant,
        user: user,
        cardRasterBytes: cardRasterBytes,
      );

      return await PrintBluetoothThermal.writeBytes(bytes);
    } catch (e) {
      if (kDebugMode) print('Error sending staff id card to bluetooth printer: $e');
      return false;
    }
  }

  /// Builds ESC/POS binary byte stream for Staff ID Card
  Future<List<int>> _buildStaffIdCardBytes({
    required Generator generator,
    required StaffModel staff,
    RestaurantModel? restaurant,
    UserModel? user,
    Uint8List? cardRasterBytes,
  }) async {
    List<int> bytes = [];

    // 1. If exact card preview raster snapshot is provided, print it directly!
    if (cardRasterBytes != null && cardRasterBytes.isNotEmpty) {
      try {
        final decoded = img.decodeImage(cardRasterBytes);
        if (decoded != null) {
          final processed = _formatIdCardRaster(decoded, targetWidth: 384);
          bytes += generator.imageRaster(processed, align: PosAlign.center);
          bytes += generator.feed(3);
          return bytes;
        }
      } catch (e) {
        if (kDebugMode) print('Error printing card raster snapshot: $e');
      }
    }

    // 2. Fallback ESC/POS layout if raster snapshot wasn't available
    final restName = _toAscii(restaurant?.name.isNotEmpty == true ? restaurant!.name : 'Apna POS');
    final restTagline = _toAscii(restaurant?.tagline.isNotEmpty == true ? restaurant!.tagline : 'TEAM - SERVE - GROW');

    final department = staff.department.isNotEmpty
        ? staff.department
        : (staff.role.toLowerCase().contains('cash')
            ? 'Front Office'
            : (staff.role.toLowerCase().contains('chef') || staff.role.toLowerCase().contains('kitchen')
                ? 'Kitchen Section'
                : (staff.role.toLowerCase().contains('waiter') || staff.role.toLowerCase().contains('cap')
                    ? 'Dining Service'
                    : (staff.role.toLowerCase().contains('admin') || staff.role.toLowerCase().contains('owner') ? 'Management' : 'Operations'))));

    final empId = staff.employeeId.isNotEmpty
        ? staff.employeeId
        : (staff.id.length >= 4 ? 'EMP${staff.id.substring(0, 4).toUpperCase()}' : staff.id);

    final phone = staff.phone.isNotEmpty ? staff.phone : '';
    final email = staff.email.isNotEmpty ? staff.email : '';
    final joinDateStr = staff.joiningDate != null
        ? DateFormat('dd MMM yyyy').format(staff.joiningDate!)
        : DateFormat('dd MMM yyyy').format(staff.createdAt);

    // 1. Top Logo Raster
    try {
      final logoImage = await _loadCompanyLogo(user: user, restaurant: restaurant);
      if (logoImage != null) {
        bytes += generator.imageRaster(logoImage, align: PosAlign.center);
        bytes += generator.feed(1);
      }
    } catch (e) {
      if (kDebugMode) print('Error printing logo in staff id card: $e');
    }

    // 2. Restaurant Header
    bytes += generator.text(
      restName.toUpperCase(),
      styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size1, width: PosTextSize.size1),
    );
    bytes += generator.text(
      'STAFF ID CARD',
      styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size1),
    );
    bytes += generator.hr(ch: '=');

    // 3. Staff Name & Role
    bytes += generator.text(
      _toAscii(staff.name.toUpperCase()),
      styles: const PosStyles(align: PosAlign.center, bold: true, height: PosTextSize.size1, width: PosTextSize.size1),
    );
    bytes += generator.text(
      _toAscii('*** ${staff.role.toUpperCase()} ***'),
      styles: const PosStyles(align: PosAlign.center, bold: true),
    );
    bytes += generator.hr(ch: '-');

    // 4. Key Details
    bytes += generator.row([
      PosColumn(text: 'Emp ID:', width: 4, styles: const PosStyles(bold: true)),
      PosColumn(text: _toAscii(empId), width: 8, styles: const PosStyles(align: PosAlign.right, bold: true)),
    ]);
    bytes += generator.row([
      PosColumn(text: 'Department:', width: 4, styles: const PosStyles(bold: true)),
      PosColumn(text: _toAscii(department), width: 8, styles: const PosStyles(align: PosAlign.right)),
    ]);
    bytes += generator.row([
      PosColumn(text: 'Status:', width: 4, styles: const PosStyles(bold: true)),
      PosColumn(text: _toAscii(staff.status), width: 8, styles: const PosStyles(align: PosAlign.right, bold: true)),
    ]);
    if (phone.isNotEmpty) {
      bytes += generator.row([
        PosColumn(text: 'Phone:', width: 4, styles: const PosStyles(bold: true)),
        PosColumn(text: _toAscii(phone), width: 8, styles: const PosStyles(align: PosAlign.right)),
      ]);
    }
    if (email.isNotEmpty) {
      bytes += generator.row([
        PosColumn(text: 'Email:', width: 4, styles: const PosStyles(bold: true)),
        PosColumn(text: _toAscii(email), width: 8, styles: const PosStyles(align: PosAlign.right)),
      ]);
    }
    bytes += generator.row([
      PosColumn(text: 'Joined:', width: 4, styles: const PosStyles(bold: true)),
      PosColumn(text: _toAscii(joinDateStr), width: 8, styles: const PosStyles(align: PosAlign.right)),
    ]);

    bytes += generator.hr(ch: '-');

    // 5. Verification QR Code
    final qrPayload = 'STAFF-ID:$empId|NAME:${staff.name}|ROLE:${staff.role}|DEPT:$department|ORG:$restName';
    try {
      final qrRaster = await _generateQrRaster(qrPayload, size: 200);
      if (qrRaster != null) {
        bytes += generator.imageRaster(qrRaster, align: PosAlign.center);
      } else {
        bytes += generator.qrcode(qrPayload, size: QRSize.size6);
      }
    } catch (_) {
      bytes += generator.qrcode(qrPayload, size: QRSize.size6);
    }

    bytes += generator.feed(1);
    bytes += generator.text(
      restTagline,
      styles: const PosStyles(align: PosAlign.center, height: PosTextSize.size1),
    );
    bytes += generator.text(
      'Powered by Apna POS',
      styles: const PosStyles(align: PosAlign.center, height: PosTextSize.size1),
    );

    // 6. Feed & Tear Margin
    bytes += generator.feed(3);
    return bytes;
  }

  @visibleForTesting
  Future<List<int>> buildBillBytesForTest({
    required OrderModel order,
    RestaurantModel? restaurant,
    UserModel? user,
    String currency = '₹',
    PaperSize paperSize = PaperSize.mm58,
  }) async {
    final profile = await getCapabilityProfile();
    return _buildBillBytes(
      generator: Generator(paperSize, profile),
      order: order,
      restaurant: restaurant,
      user: user,
      currency: currency,
    );
  }

  @visibleForTesting
  Future<List<int>> buildKotBytesForTest({
    required OrderModel order,
    RestaurantModel? restaurant,
    String? kotNumber,
    bool isReprint = false,
    List<CartItemModel>? customItemsToPrint,
    PaperSize paperSize = PaperSize.mm58,
  }) async {
    final profile = await getCapabilityProfile();
    return _buildKotBytes(
      generator: Generator(paperSize, profile),
      order: order,
      restaurant: restaurant,
      kotNumber: kotNumber,
      isReprint: isReprint,
      customItemsToPrint: customItemsToPrint,
    );
  }
}
