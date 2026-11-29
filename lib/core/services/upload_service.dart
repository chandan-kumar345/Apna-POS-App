import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../network/api_client.dart';
import '../network/api_endpoints.dart';
import '../utils/image_compress_helper.dart';

class UploadService {
  final ApiClient _client = ApiClient();

  @visibleForTesting
  static ({String fileName, DioMediaType contentType}) resolveImageFormat(
    Uint8List bytes,
    String rawFileName, {
    String folder = 'products',
  }) {
    final bool isPng = bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    final bool isJpeg = bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF;
    final bool isWebp = bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50;
    final bool isGif = bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46;

    String subtype = 'jpeg';
    String ext = '.jpg';
    if (isPng) {
      subtype = 'png';
      ext = '.png';
    } else if (isWebp) {
      subtype = 'webp';
      ext = '.webp';
    } else if (isGif) {
      subtype = 'gif';
      ext = '.gif';
    } else if (!isJpeg) {
      final lower = rawFileName.toLowerCase();
      if (lower.endsWith('.png')) {
        subtype = 'png';
        ext = '.png';
      } else if (lower.endsWith('.webp')) {
        subtype = 'webp';
        ext = '.webp';
      } else if (lower.endsWith('.gif')) {
        subtype = 'gif';
        ext = '.gif';
      }
    }

    if (folder == 'campaigns') {
      return (
        fileName: isPng ? 'campaign.png' : 'campaign.jpg',
        contentType: DioMediaType('image', isPng ? 'png' : 'jpeg'),
      );
    }

    final baseName = rawFileName.trim().isEmpty
        ? 'image'
        : rawFileName.trim().replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '');
    return (
      fileName: '${baseName.isEmpty ? 'image' : baseName}$ext',
      contentType: DioMediaType('image', subtype),
    );
  }

  /// Upload an image file to Cloudflare R2 / Server Storage
  /// [file]: Local File object
  /// [folder]: Target folder ('products', 'categories', 'profiles', 'outlets', 'receipts')
  /// Automatically compresses image in a background isolate before uploading.
  /// Returns the remote public image URL (or null on failure)
  Future<String?> uploadImage(
    File file, {
    String folder = 'products',
    void Function(String error)? onError,
  }) async {
    try {
      final fileName = file.path.split(RegExp(r'[\\/]')).last;
      final compressedBytes = await ImageCompressHelper.compressImageFile(file);
      return await uploadImageBytes(
        compressedBytes,
        fileName: fileName,
        folder: folder,
        skipCompression: true, // Already compressed in background isolate
        onError: onError,
      );
    } catch (e) {
      debugPrint('[UploadService] Upload failed: $e');
      onError?.call(e.toString());
      return null;
    }
  }

  /// Upload image bytes directly to Cloudflare R2 / Server Storage.
  Future<String?> uploadImageBytes(
    Uint8List bytes, {
    String fileName = 'image.jpg',
    String folder = 'products',
    bool skipCompression = false,
    void Function(String error)? onError,
  }) async {
    try {
      final finalBytes = skipCompression
          ? bytes
          : await ImageCompressHelper.compressImageBytes(bytes);

      if (folder == 'campaigns') {
        final png = finalBytes.length >= 8 && finalBytes[0] == 0x89 && finalBytes[1] == 0x50 && finalBytes[2] == 0x4E;
        final jpeg = finalBytes.length >= 3 && finalBytes[0] == 0xFF && finalBytes[1] == 0xD8 && finalBytes[2] == 0xFF;
        if (!png && !jpeg) {
          onError?.call('Campaign images must be valid PNG or JPEG bytes.');
          return null;
        }
      }

      final resolvedFormat = resolveImageFormat(finalBytes, fileName, folder: folder);

      final formData = FormData.fromMap({
        'image': MultipartFile.fromBytes(
          finalBytes,
          filename: resolvedFormat.fileName,
          contentType: resolvedFormat.contentType,
        ),
      });

      final response = await _client.post(
        '${ApiEndpoints.uploadImage}?folder=$folder',
        data: formData,
        options: Options(
          contentType: 'multipart/form-data',
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );

      if (response != null && response is Map<String, dynamic>) {
        if (response['success'] == true && response['data'] != null) {
          final imageUrl = response['data']['imageUrl']?.toString();
          if (imageUrl != null && imageUrl.isNotEmpty) {
            debugPrint('[UploadService] Image uploaded successfully: $imageUrl');
            return imageUrl;
          }
        }
      }
      onError?.call('Server returned an invalid image upload response.');
      return null;
    } catch (e) {
      debugPrint('[UploadService] Upload bytes failed: $e');
      onError?.call(e.toString());
      return null;
    }
  }

  /// Upload a video file to Cloudflare R2 / Server Storage
  /// [file]: Local File object
  /// [folder]: Target folder ('products/videos')
  /// Returns the remote public video URL (or null on failure)
  Future<String?> uploadVideo(File file, {String folder = 'products/videos'}) async {
    try {
      final fileName = file.path.split(RegExp(r'[\\/]')).last;
      final formData = FormData.fromMap({
        'video': await MultipartFile.fromFile(
          file.path,
          filename: fileName,
        ),
      });

      final response = await _client.post(
        '${ApiEndpoints.uploadVideo}?folder=$folder',
        data: formData,
        options: Options(
          contentType: 'multipart/form-data',
          sendTimeout: const Duration(minutes: 3),
          receiveTimeout: const Duration(minutes: 3),
        ),
      );

      if (response != null && response is Map<String, dynamic>) {
        if (response['success'] == true && response['data'] != null) {
          final videoUrl = response['data']['videoUrl']?.toString();
          debugPrint('[UploadService] Video uploaded successfully: $videoUrl');
          return videoUrl;
        }
      }
      return null;
    } catch (e) {
      debugPrint('[UploadService] Video upload failed: $e');
      return null;
    }
  }

  /// Upload video bytes directly to Cloudflare R2 / Server Storage
  Future<String?> uploadVideoBytes(
    Uint8List bytes, {
    String fileName = 'video.mp4',
    String folder = 'products/videos',
  }) async {
    try {
      final formData = FormData.fromMap({
        'video': MultipartFile.fromBytes(
          bytes,
          filename: fileName,
        ),
      });

      final response = await _client.post(
        '${ApiEndpoints.uploadVideo}?folder=$folder',
        data: formData,
        options: Options(
          contentType: 'multipart/form-data',
          sendTimeout: const Duration(minutes: 3),
          receiveTimeout: const Duration(minutes: 3),
        ),
      );

      if (response != null && response is Map<String, dynamic>) {
        if (response['success'] == true && response['data'] != null) {
          final videoUrl = response['data']['videoUrl']?.toString();
          debugPrint('[UploadService] Video uploaded successfully: $videoUrl');
          return videoUrl;
        }
      }
      return null;
    } catch (e) {
      debugPrint('[UploadService] Video upload bytes failed: $e');
      return null;
    }
  }

  /// Upload an audio ringtone file to Server / Cloudflare R2
  /// [file]: Audio File or bytes
  /// [type]: 'notification' or 'order'
  /// [name]: Custom label / title for the ringtone
  Future<Map<String, dynamic>?> uploadRingtone({
    File? file,
    Uint8List? bytes,
    required String fileName,
    String type = 'order',
    String? name,
  }) async {
    try {
      final multipartFile = file != null
          ? await MultipartFile.fromFile(file.path, filename: fileName)
          : MultipartFile.fromBytes(bytes!, filename: fileName);

      final formData = FormData.fromMap({
        'audio': multipartFile,
        'type': type,
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      });

      final response = await _client.post(
        ApiEndpoints.uploadRingtone,
        data: formData,
        options: Options(
          contentType: 'multipart/form-data',
          sendTimeout: const Duration(minutes: 2),
          receiveTimeout: const Duration(minutes: 2),
        ),
      );

      if (response != null && response is Map<String, dynamic>) {
        if (response['success'] == true && response['data'] != null) {
          final data = Map<String, dynamic>.from(response['data'] as Map);
          debugPrint('[UploadService] Ringtone uploaded successfully: ${data['url']}');
          return data;
        }
      }
      return null;
    } catch (e) {
      debugPrint('[UploadService] Ringtone upload failed: $e');
      return null;
    }
  }
}
