import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Ultra-fast background image compression utility
/// Resizes and converts images to lightweight, web-optimized JPEGs
/// without blocking the UI thread (runs disk I/O + decoding inside compute isolate).
class ImageCompressHelper {
  static const int _skipThresholdBytes = 140 * 1024;

  /// Compresses [rawBytes] to maximum [maxWidth] x [maxHeight] at [quality] (1-100).
  /// Skips compression if image is already lightweight (<140KB).
  static Future<Uint8List> compressImageBytes(
    Uint8List rawBytes, {
    int maxWidth = 960,
    int maxHeight = 960,
    int quality = 78,
  }) async {
    if (rawBytes.lengthInBytes < _skipThresholdBytes) {
      return rawBytes;
    }

    try {
      return await compute(_compressImageIsolate, {
        'bytes': rawBytes,
        'maxWidth': maxWidth,
        'maxHeight': maxHeight,
        'quality': quality,
      });
    } catch (e) {
      debugPrint('[ImageCompressHelper] Compression error, using original: $e');
      return rawBytes;
    }
  }

  /// Compresses [file] completely inside a background isolate (zero main-thread read or copy).
  static Future<Uint8List> compressImageFile(
    File file, {
    int maxWidth = 960,
    int maxHeight = 960,
    int quality = 78,
  }) async {
    try {
      final length = await file.length();
      if (length > 0 && length < _skipThresholdBytes) {
        return await file.readAsBytes();
      }
      return await compute(_compressFileIsolate, {
        'path': file.path,
        'maxWidth': maxWidth,
        'maxHeight': maxHeight,
        'quality': quality,
      });
    } catch (e) {
      debugPrint('[ImageCompressHelper] Error reading file for compression: $e');
      return await file.readAsBytes();
    }
  }

  static Uint8List _encodeOptimizedJpg(
    Uint8List bytes,
    int maxWidth,
    int maxHeight,
    int quality,
  ) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return bytes;

    img.Image resized = decoded;
    if (decoded.width > maxWidth || decoded.height > maxHeight) {
      if (decoded.width >= decoded.height) {
        resized = img.copyResize(decoded, width: maxWidth, interpolation: img.Interpolation.linear);
      } else {
        resized = img.copyResize(decoded, height: maxHeight, interpolation: img.Interpolation.linear);
      }
    }

    final encoded = Uint8List.fromList(img.encodeJpg(resized, quality: quality));
    return encoded.lengthInBytes < bytes.lengthInBytes ? encoded : bytes;
  }

  static Uint8List _compressImageIsolate(Map<String, dynamic> params) {
    return _encodeOptimizedJpg(
      params['bytes'] as Uint8List,
      params['maxWidth'] as int,
      params['maxHeight'] as int,
      params['quality'] as int,
    );
  }

  static Uint8List _compressFileIsolate(Map<String, dynamic> params) {
    final file = File(params['path'] as String);
    final bytes = file.readAsBytesSync();
    if (bytes.lengthInBytes < _skipThresholdBytes) {
      return bytes;
    }
    return _encodeOptimizedJpg(
      bytes,
      params['maxWidth'] as int,
      params['maxHeight'] as int,
      params['quality'] as int,
    );
  }
}
