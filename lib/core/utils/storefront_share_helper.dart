import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../network/api_endpoints.dart';

/// Encoded image bytes paired with file extension and MIME type for sharing.
class ShareImagePayload {
  final Uint8List bytes;
  final String extension;
  final String mimeType;

  const ShareImagePayload({
    required this.bytes,
    required this.extension,
    required this.mimeType,
  });
}

/// Platform-safe helper for sharing storefront profiles with logos and QR codes with links.
class StorefrontShareHelper {
  StorefrontShareHelper._();

  static const String defaultBrandLogoAsset = 'assets/images/apna_pos_new_logo.png';

  /// Test hook to intercept outgoing share sheet payloads in unit/widget tests.
  @visibleForTesting
  static Future<ShareResult> Function(ShareParams params)? testShareHandler;

  /// Test-only record of outgoing filenames/MIME types/bytes before platform XFile normalization.
  @visibleForTesting
  static final List<({String fileName, String mimeType, Uint8List bytes, String text, String? subject})>
      testCapturedPayloads = [];

  /// Forces the native temp-file write path during VM unit tests even when [testShareHandler] is set.
  @visibleForTesting
  static bool testUseRealTempFile = false;

  /// Test hook to stub remote logo downloads in unit/widget tests.
  @visibleForTesting
  static Future<Uint8List?> Function(String url)? testHttpGetBytes;

  /// Resolves the highest-priority valid logo path/URL for the active business.
  static String? resolveLogoSource({
    String? companyLogoPath,
    String? restaurantLogoUrl,
    String? userPhotoPath,
    String? ownerPhotoPath,
  }) {
    final candidates = [
      companyLogoPath,
      restaurantLogoUrl,
      userPhotoPath,
      ownerPhotoPath,
    ];
    for (final raw in candidates) {
      final trimmed = raw?.trim() ?? '';
      if (trimmed.isEmpty ||
          trimmed == 'none' ||
          trimmed == 'assets/images/logo.png') {
        continue;
      }
      return trimmed;
    }
    return null;
  }

  /// Sanitizes [raw] into a clean file-name stem.
  static String safeFileStem(String raw, {String fallback = 'store'}) {
    final sanitized = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return sanitized.isEmpty ? fallback : sanitized;
  }

  /// Shares the storefront profile message along with the business logo when available.
  static Future<void> shareStorefrontProfile({
    required String restaurantName,
    required String storeUrl,
    required String slug,
    String? logoSource,
    String fallbackAsset = defaultBrandLogoAsset,
  }) async {
    final displayName =
        restaurantName.trim().isNotEmpty ? restaurantName.trim() : 'our outlet';
    final shareMsg =
        'Order delicious food directly from $displayName online for takeaway & delivery!\n\n👉 $storeUrl';

    final logoPayload = await loadImageBytes(
      logoSource,
      fallbackAsset: fallbackAsset,
    );
    final stem = safeFileStem(slug, fallback: 'store');
    await shareBytesWithText(
      bytes: logoPayload?.bytes,
      fileName: '${stem}_logo.${logoPayload?.extension ?? 'png'}',
      mimeType: logoPayload?.mimeType ?? 'image/png',
      text: shareMsg,
      subject: displayName,
    );
  }

  /// Captures or renders the storefront QR code PNG and shares it together with [storeUrl].
  static Future<void> shareQrCodeWithLink({
    GlobalKey? boundaryKey,
    required String restaurantName,
    required String storeUrl,
    required String slug,
    Color eyeColor = const Color(0xFF0052FF),
    Color dataColor = const Color(0xFF0F172A),
    String? customText,
    String? customSubject,
  }) async {
    final displayName =
        restaurantName.trim().isNotEmpty ? restaurantName.trim() : 'Store';
    final shareText = customText ??
        'Scan this QR code or open the link below to order online from $displayName:\n\n👉 $storeUrl';
    final qrBytes = await renderQrCodePng(
      boundaryKey: boundaryKey,
      data: storeUrl,
      eyeColor: eyeColor,
      dataColor: dataColor,
    );
    final stem = safeFileStem(slug, fallback: 'store');
    await shareBytesWithText(
      bytes: qrBytes,
      fileName: '${stem}_qr_code.png',
      mimeType: 'image/png',
      text: shareText,
      subject: customSubject ?? '$displayName QR Menu',
    );
  }

  /// Loads image bytes from base64/data URI, asset path, local disk path, or HTTP(S) URL.
  static Future<ShareImagePayload?> loadImageBytes(
    String? rawSource, {
    String? fallbackAsset = defaultBrandLogoAsset,
  }) async {
    final source = rawSource?.trim() ?? '';
    if (source.isNotEmpty && source != 'none') {
      final decoded = await _decodeConcreteLogo(source);
      if (decoded != null) return decoded;
    }

    if (fallbackAsset != null && fallbackAsset.trim().isNotEmpty) {
      return _loadAssetPayload(fallbackAsset.trim());
    }
    return null;
  }

  static Future<ShareImagePayload?> _decodeConcreteLogo(String trimmed) async {
    // 1. Base64 data URI or raw base64 string
    final isWindowsPath = RegExp(r'^[a-zA-Z]:[/\\]').hasMatch(trimmed);
    final looksRawBase64 = trimmed.length > 50 &&
        !trimmed.startsWith('/') &&
        !trimmed.startsWith('assets/') &&
        !trimmed.startsWith('http://') &&
        !trimmed.startsWith('https://') &&
        !trimmed.startsWith('file://') &&
        !isWindowsPath;
    if (trimmed.startsWith('data:image') ||
        trimmed.startsWith('data:') ||
        looksRawBase64) {
      try {
        final mime = _extractDataUriMime(trimmed);
        final commaIdx = trimmed.indexOf(',');
        final clean =
            commaIdx != -1 ? trimmed.substring(commaIdx + 1) : trimmed;
        final bytes = Uint8List.fromList(
          base64Decode(clean.replaceAll('\n', '').replaceAll('\r', '').trim()),
        );
        if (bytes.isNotEmpty) {
          return ShareImagePayload(
            bytes: bytes,
            extension: _extensionFromMimeOrBytes(mime, bytes),
            mimeType: _mimeFromExtension(_extensionFromMimeOrBytes(mime, bytes)),
          );
        }
      } catch (_) {}
    }

    final resolved = ApiEndpoints.resolveMediaUrl(trimmed);
    if (resolved.isEmpty) return null;

    // 2. Flutter asset
    if (resolved.startsWith('assets/')) {
      return _loadAssetPayload(resolved);
    }

    // 3. Remote HTTP/HTTPS URL
    if (resolved.startsWith('http://') || resolved.startsWith('https://')) {
      try {
        final bytes = await _fetchRemoteBytes(resolved);
        if (bytes != null && bytes.isNotEmpty) {
          final ext = _extensionFromUrlOrBytes(resolved, bytes);
          return ShareImagePayload(
            bytes: bytes,
            extension: ext,
            mimeType: _mimeFromExtension(ext),
          );
        }
      } catch (_) {}
      return null;
    }

    // 4. Local file on disk
    if (!kIsWeb) {
      try {
        final file = File(resolved);
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          if (bytes.isNotEmpty) {
            final ext = _extensionFromUrlOrBytes(resolved, bytes);
            return ShareImagePayload(
              bytes: bytes,
              extension: ext,
              mimeType: _mimeFromExtension(ext),
            );
          }
        }
      } catch (_) {}
    }
    return null;
  }

  static Future<ShareImagePayload?> _loadAssetPayload(String assetPath) async {
    try {
      final data = await rootBundle.load(assetPath);
      final bytes = data.buffer.asUint8List();
      if (bytes.isEmpty) return null;
      final ext = _extensionFromUrlOrBytes(assetPath, bytes);
      return ShareImagePayload(
        bytes: bytes,
        extension: ext,
        mimeType: _mimeFromExtension(ext),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> _fetchRemoteBytes(String url) async {
    if (testHttpGetBytes != null) {
      return testHttpGetBytes!(url);
    }
    final response = await http
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 5));
    if (response.statusCode >= 200 &&
        response.statusCode < 300 &&
        response.bodyBytes.isNotEmpty) {
      return response.bodyBytes;
    }
    return null;
  }

  /// Captures a PNG image of [key]'s `RenderRepaintBoundary`.
  static Future<Uint8List?> captureRepaintBoundaryPng(
    GlobalKey key, {
    double pixelRatio = 3.0,
  }) async {
    try {
      final renderObject = key.currentContext?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) return null;
      final image = await renderObject.toImage(pixelRatio: pixelRatio);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// Captures [boundaryKey] or renders a crisp white-background QR PNG directly from [data].
  static Future<Uint8List?> renderQrCodePng({
    GlobalKey? boundaryKey,
    required String data,
    required Color eyeColor,
    Color dataColor = const Color(0xFF0F172A),
  }) async {
    if (boundaryKey != null) {
      final captured = await captureRepaintBoundaryPng(boundaryKey);
      if (captured != null && captured.isNotEmpty) {
        return captured;
      }
    }

    try {
      const double canvasSize = 720;
      const double qrPadding = 64;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final bgPaint = Paint()..color = Colors.white;
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, canvasSize, canvasSize),
        bgPaint,
      );

      final painter = QrPainter(
        data: data,
        version: QrVersions.auto,
        gapless: true,
        eyeStyle: QrEyeStyle(
          eyeShape: QrEyeShape.circle,
          color: eyeColor,
        ),
        dataModuleStyle: QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.circle,
          color: dataColor,
        ),
      );

      canvas.save();
      canvas.translate(qrPadding, qrPadding);
      painter.paint(
        canvas,
        const Size(canvasSize - qrPadding * 2, canvasSize - qrPadding * 2),
      );
      canvas.restore();

      final picture = recorder.endRecording();
      final img = await picture.toImage(canvasSize.toInt(), canvasSize.toInt());
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// Shares [bytes] alongside [text] cleanly across Web, Android, iOS, and Desktop.
  static Future<void> shareBytesWithText({
    required Uint8List? bytes,
    required String fileName,
    String mimeType = 'image/png',
    required String text,
    String? subject,
  }) async {
    final shareFn = testShareHandler ?? ((p) => SharePlus.instance.share(p));

    if (bytes == null || bytes.isEmpty) {
      if (testShareHandler != null) {
        testCapturedPayloads.add((
          fileName: '',
          mimeType: '',
          bytes: Uint8List(0),
          text: text,
          subject: subject,
        ));
      }
      await shareFn(ShareParams(text: text, subject: subject));
      return;
    }

    if (testShareHandler != null) {
      testCapturedPayloads.add((
        fileName: fileName,
        mimeType: mimeType,
        bytes: bytes,
        text: text,
        subject: subject,
      ));
    }

    if (kIsWeb || (testShareHandler != null && !testUseRealTempFile)) {
      final xFile = XFile.fromData(
        bytes,
        name: fileName,
        mimeType: mimeType,
      );
      await shareFn(ShareParams(files: [xFile], text: text, subject: subject));
      return;
    }

    try {
      final tempDir = await _resolveWritableTempDirectory();
      final sep = Platform.pathSeparator;
      final dirPath = tempDir.path.endsWith(sep)
          ? tempDir.path.substring(0, tempDir.path.length - 1)
          : tempDir.path;
      final file = File('$dirPath$sep$fileName');
      await file.writeAsBytes(bytes, flush: true);
      final xFile = XFile(file.path, mimeType: mimeType, name: fileName);
      await shareFn(ShareParams(files: [xFile], text: text, subject: subject));
    } catch (_) {
      try {
        final xFile = XFile.fromData(
          bytes,
          name: fileName,
          mimeType: mimeType,
        );
        await shareFn(
          ShareParams(files: [xFile], text: text, subject: subject),
        );
      } catch (_) {
        await shareFn(ShareParams(text: text, subject: subject));
      }
    }
  }

  static Future<Directory> _resolveWritableTempDirectory() async {
    try {
      return await getTemporaryDirectory();
    } catch (_) {
      return Directory.systemTemp;
    }
  }

  static String? _extractDataUriMime(String dataUri) {
    if (!dataUri.startsWith('data:')) return null;
    final semi = dataUri.indexOf(';');
    if (semi <= 5) return null;
    return dataUri.substring(5, semi).trim().toLowerCase();
  }

  static String _extensionFromUrlOrBytes(String path, Uint8List bytes) {
    final lower = path.toLowerCase().split('?').first;
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'jpg';
    if (lower.endsWith('.webp')) return 'webp';
    if (lower.endsWith('.png')) return 'png';
    return _extensionFromMimeOrBytes(null, bytes);
  }

  static String _extensionFromMimeOrBytes(String? mime, Uint8List bytes) {
    if (mime != null) {
      if (mime.contains('jpeg') || mime.contains('jpg')) return 'jpg';
      if (mime.contains('webp')) return 'webp';
      if (mime.contains('png')) return 'png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    return 'png';
  }

  static String _mimeFromExtension(String ext) => switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'webp' => 'image/webp',
    _ => 'image/png',
  };
}
