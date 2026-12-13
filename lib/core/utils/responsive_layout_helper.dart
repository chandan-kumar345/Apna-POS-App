import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Responsive layout and platform helper for Apna POS.
/// Distinguishes Windows desktop executable widescreen layout from tablet and Android / mobile layouts.
class ResponsiveLayoutHelper {
  /// Breakpoint for wide desktop UI layout
  static const double desktopBreakpoint = 900.0;
  static const double largeDesktopBreakpoint = 1280.0;
  static const double extraLargeDesktopBreakpoint = 1600.0;

  /// Breakpoints for devices
  static const double mobileBreakpoint = 600.0;
  static const double tabletBreakpoint = 680.0;

  /// Optional test hook to simulate `kIsWeb` deterministically in VM tests.
  @visibleForTesting
  static bool? debugIsWebOverride;

  static bool get _effectiveIsWeb => debugIsWebOverride ?? kIsWeb;

  static bool get _isDesktopOS =>
      !_effectiveIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux);

  /// Returns true if running on Website (`kIsWeb`) or native Desktop OS
  /// (`Windows`, `macOS`, `Linux`) with widescreen width (`>= 900`).
  /// Strictly returns `false` on Android & iOS (preserving the Android UI untouched).
  static bool isWebOrDesktop(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < desktopBreakpoint) return false;
    return _effectiveIsWeb || _isDesktopOS;
  }

  /// Returns true if running as a Desktop application (Windows, macOS, Linux) on a widescreen display.
  static bool isDesktop(BuildContext context) {
    if (_effectiveIsWeb) {
      return MediaQuery.sizeOf(context).width >= desktopBreakpoint;
    }
    return _isDesktopOS &&
        MediaQuery.sizeOf(context).width >= desktopBreakpoint;
  }

  /// Returns true specifically for Windows Executable desktop mode with wide screen
  static bool isWindowsDesktop(BuildContext context) {
    if (_effectiveIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.windows &&
        MediaQuery.sizeOf(context).width >= desktopBreakpoint;
  }

  /// Returns true if running on a tablet device or in tablet view width
  static bool isTablet(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (kIsWeb) return width >= 600 && width < desktopBreakpoint;
    if (_isDesktopOS) {
      return width >= 600 && width < desktopBreakpoint;
    }
    return width >= 600;
  }

  /// Returns true if running on a mobile phone (narrow screen format)
  static bool isMobile(BuildContext context) {
    return MediaQuery.sizeOf(context).width < 600;
  }

  /// Returns true if running on Android or in a mobile narrow screen format
  static bool isMobileOrAndroid(BuildContext context) {
    if (kIsWeb) return MediaQuery.sizeOf(context).width < desktopBreakpoint;
    if (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS) {
      return true;
    }
    return MediaQuery.sizeOf(context).width < desktopBreakpoint;
  }

  /// Calculates dynamic product grid column count based on available width in POS screen:
  /// - Tablet & Desktop wide views (>= 680px): 6 products in one row
  /// - Large Mobile / Landscape (500px - 679px): 4 products (with images) / 5 products (without images)
  /// - Mobile Portrait (360px - 499px): 3 products per row
  /// - Small Mobile (< 360px): 2 products per row
  static int getPosGridColumnCount(
    double availableWidth, {
    bool showImages = true,
    bool isDesktop = false,
  }) {
    if (isDesktop) {
      if (availableWidth >= 920) {
        return 6;
      } else if (availableWidth >= 700) {
        return 5;
      } else if (availableWidth >= 520) {
        return 4;
      } else if (availableWidth >= 340) {
        return 3;
      }
      return 2;
    }
    if (availableWidth >= 680) {
      return 6;
    } else if (availableWidth >= 500) {
      return showImages ? 4 : 5;
    } else if (availableWidth >= 360) {
      return 3;
    } else {
      return 2;
    }
  }

  /// Calculates optimal card aspect ratio for product grid (width / height) based on screen width & device mode:
  /// Handles both Desktop mode and Tablet/Mobile touch layouts seamlessly.
  static double getPosChildAspectRatio(
    double availableWidth, [
    bool showImages = true,
    bool isDesktop = false,
  ]) {
    if (isDesktop) {
      if (availableWidth >= 1200) {
        return showImages ? 0.80 : 1.75;
      } else if (availableWidth >= 680) {
        return showImages ? 0.78 : 1.70;
      } else {
        return showImages ? 0.76 : 1.55;
      }
    } else {
      if (showImages) {
        if (availableWidth >= 1200) {
          return 0.76;
        } else if (availableWidth >= 900) {
          return 0.68;
        } else if (availableWidth >= 680) {
          // Tablet view 6 columns
          return 0.60;
        } else if (availableWidth >= 500) {
          // Landscape / large mobile 4 columns
          return 0.58;
        } else {
          // Standard mobile 3 columns
          return 0.54;
        }
      } else {
        if (availableWidth >= 1200) {
          return 1.30;
        } else if (availableWidth >= 900) {
          return 1.15;
        } else if (availableWidth >= 680) {
          // Tablet view 6 columns without images
          return 0.95;
        } else if (availableWidth >= 500) {
          return 0.94;
        } else {
          // Standard mobile 3 columns
          return 0.92;
        }
      }
    }
  }
}
