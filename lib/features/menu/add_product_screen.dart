import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_win/video_player_win.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/database/database_service.dart';
import '../../core/models/menu_item_model.dart';
import '../../core/network/api_endpoints.dart';
import '../../core/services/upload_service.dart';
import '../../core/services/youtube_service.dart';
import '../../core/utils/image_compress_helper.dart';

/// Light-Porcelain Neumorphism design tokens matching the app's redesigned
/// Settings & Inventory screens.
class _ProductFormTheme {
  static const Color pageTop = Color(0xFFEDF4FC);
  static const Color pageMid = Color(0xFFF3F8FF);
  static const Color pageBottom = Color(0xFFEAF1FA);

  static const Color headerWaveTop = Color(0xFFD6E6FC);
  static const Color headerWaveBottom = Color(0xFFEEF5FE);

  static const Color cardTop = Color(0xFFFFFFFF);
  static const Color cardBottom = Color(0xFFF6FAFF);
  static const Color cardBorder = Color(0xFFDCE6F3);

  static const Color sunkenSurface = Color(0xFFF8FBFF);
  static const Color disabledSurface = Color(0xFFF1F5FB);
  static const Color fieldBorder = Color(0xFFCDE0F5);
  static const Color divider = Color(0xFFE2EAF4);

  static const Color ink = Color(0xFF0D172A);
  static const Color inkSecondary = Color(0xFF5D6B82);
  static const Color inkMuted = Color(0xFF8392A7);

  static const Color cobalt = Color(0xFF156EF5);
  static const Color cobaltStart = Color(0xFF2889FF);
  static const Color cobaltEnd = Color(0xFF0A66FF);
  static const Color cobaltSoft = Color(0xFFEAF2FF);
  static const Color cobaltBorder = Color(0xFF9AC5FF);

  static const Color emerald = Color(0xFF16A34A);
  static const Color emeraldSoft = Color(0xFFEAFBF0);
  static const Color emeraldBorder = Color(0xFFBBF7D0);

  static const Color amber = Color(0xFFD97706);
  static const Color amberSoft = Color(0xFFFFF4E3);

  static const Color violet = Color(0xFF6366F1);
  static const Color violetSoft = Color(0xFFEEECFF);

  static const Color rose = Color(0xFFE11D48);
  static const Color roseSoft = Color(0xFFFFEDF1);

  static const Color teal = Color(0xFF0284C7);
  static const Color tealSoft = Color(0xFFE3F4FF);

  static const Color mint = Color(0xFF0F766E);
  static const Color mintSoft = Color(0xFFE6FBF7);

  static const List<BoxShadow> cardShadows = [
    BoxShadow(
      color: Color(0x28B8CBE4),
      blurRadius: 16,
      offset: Offset(0, 7),
    ),
    BoxShadow(
      color: Color(0xF5FFFFFF),
      blurRadius: 12,
      offset: Offset(-3, -3),
    ),
  ];

  static const List<BoxShadow> controlShadows = [
    BoxShadow(
      color: Color(0x22B4C7E0),
      blurRadius: 10,
      offset: Offset(0, 4),
    ),
    BoxShadow(
      color: Color(0xF5FFFFFF),
      blurRadius: 8,
      offset: Offset(-2, -2),
    ),
  ];

  static ThemeData lightTheme() {
    final base = ThemeData.light(useMaterial3: true);
    return base.copyWith(
      brightness: Brightness.light,
      scaffoldBackgroundColor: pageTop,
      canvasColor: cardTop,
      colorScheme: base.colorScheme.copyWith(
        brightness: Brightness.light,
        primary: cobalt,
        onPrimary: Colors.white,
        surface: cardTop,
        onSurface: ink,
        outline: cardBorder,
      ),
      textTheme: base.textTheme.apply(
        bodyColor: ink,
        displayColor: ink,
      ),
      iconTheme: const IconThemeData(color: ink),
    );
  }
}

class ProductImageItem {
  final String? path;
  Uint8List? bytes;
  final String? name;
  String? remoteUrl;
  bool isUploading;
  String? error;
  Future<void>? uploadFuture;
  String? _resolvedUrl;
  String? _lastResolvedRawPath;

  ProductImageItem({
    this.path,
    this.bytes,
    this.name,
    this.remoteUrl,
    this.isUploading = false,
    this.error,
    this.uploadFuture,
  }) {
    // If bytes are not provided, check if remoteUrl or path is a data URI or Base64 string
    // and decode it ONCE upon initialization to avoid any UI thread pauses during builds/scrolling
    if (bytes == null || bytes!.isEmpty) {
      final str = remoteUrl ?? path;
      if (str != null && str.isNotEmpty && (str.startsWith('data:') || str.startsWith('data:image'))) {
        try {
          final comma = str.indexOf(',');
          if (comma != -1) {
            final clean = str.substring(comma + 1).replaceAll('\n', '').replaceAll('\r', '').trim();
            bytes = base64Decode(clean);
          }
        } catch (_) {}
      }
    }
  }

  static bool isServerOrAssetMediaUrl(String value) {
    final trimmed = value.trim();
    return trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('/uploads/') ||
        trimmed.startsWith('uploads/') ||
        trimmed.startsWith('assets/');
  }

  static Uint8List? decodeDataUriBytes(String uri) {
    if (!(uri.startsWith('data:') || uri.startsWith('data:image'))) return null;
    try {
      final comma = uri.indexOf(',');
      if (comma != -1) {
        final clean = uri.substring(comma + 1).replaceAll('\n', '').replaceAll('\r', '').trim();
        return base64Decode(clean);
      }
    } catch (_) {}
    return null;
  }

  bool get isRemote =>
      remoteUrl != null &&
      remoteUrl!.isNotEmpty &&
      isServerOrAssetMediaUrl(remoteUrl!);

  String getResolvedUrl() {
    final rawPath = remoteUrl ?? path ?? '';
    if (_resolvedUrl != null && _lastResolvedRawPath == rawPath) {
      return _resolvedUrl!;
    }
    _lastResolvedRawPath = rawPath;
    _resolvedUrl = ApiEndpoints.resolveMediaUrl(rawPath);
    return _resolvedUrl!;
  }
}


class AddProductScreen extends StatefulWidget {
  final MenuItemModel? editItem;
  final String? initialCategory;

  const AddProductScreen({
    super.key,
    this.editItem,
    this.initialCategory,
  });

  @override
  State<AddProductScreen> createState() => _AddProductScreenState();
}

class _AddProductScreenState extends State<AddProductScreen> {
  final db = DatabaseService();

  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _priceController = TextEditingController();
  final _discountController = TextEditingController();
  final _salePriceController = TextEditingController();
  final _categoryController = TextEditingController();
  final _stockController = TextEditingController(text: '50');

  String _selectedType = 'Veg'; // 'Veg', 'Non-Veg', 'Egg', 'Beverage'
  bool _addDiscount = false;
  String _selectedCategory = 'Main Course';

  // Multi-Image State
  final List<ProductImageItem> _selectedImages = [];
  int _activeImagePreviewIndex = 0;
  bool _isImageLoading = false;

  // Video State
  final _videoUrlController = TextEditingController();
  String? _selectedVideoPath;
  Uint8List? _selectedVideoBytes;
  String? _selectedVideoFileName;
  String? _remoteVideoUrl;
  VideoPlayerController? _previewVideoController;
  bool _isVideoInitialized = false;
  bool _isVideoLoading = false;
  bool _isVideoMuted = true;

  // Accordion Section States
  bool _isVariantsExpanded = true;
  bool _isInventoryExpanded = false;
  bool _isGstExpanded = false;

  final List<ProductVariant> _variants = [];
  double? _selectedGstPercent;
  bool _trackInventory = true;

  @override
  void initState() {
    super.initState();
    if (widget.initialCategory != null && widget.initialCategory!.isNotEmpty) {
      _selectedCategory = widget.initialCategory!;
    } else if (db.categories.isNotEmpty) {
      _selectedCategory = db.categories.first;
    }

    // Default GST from onboarding restaurant configuration
    final bool isNonGstRestaurant = db.restaurant?.billingType == 'Non-GST';
    _selectedGstPercent = isNonGstRestaurant ? 0.0 : (db.restaurant?.taxRate ?? 5.0);

    if (widget.editItem != null) {
      final item = widget.editItem!;
      _titleController.text = item.name;
      _descriptionController.text = item.description;
      _priceController.text = item.price > 0 ? item.price.toStringAsFixed(0) : '0';
      _selectedType = item.itemType;
      _selectedCategory = item.category;

      // Populate Images (promote local/base64 legacy images to R2 in background on Edit)
      final rawExistingImages = item.images.isNotEmpty
          ? item.images
          : (item.imageUrl.trim().isNotEmpty ? [item.imageUrl.trim()] : const <String>[]);
      for (int i = 0; i < rawExistingImages.length; i++) {
        final img = rawExistingImages[i].trim();
        if (img.isEmpty) continue;
        if (ProductImageItem.isServerOrAssetMediaUrl(img)) {
          _selectedImages.add(ProductImageItem(
            remoteUrl: img,
            path: img,
            name: item.images.isEmpty ? 'Cover Image' : 'Image ${i + 1}',
          ));
        } else {
          final dataBytes = ProductImageItem.decodeDataUriBytes(img);
          if (dataBytes != null && dataBytes.isNotEmpty) {
            final pendingItem = ProductImageItem(
              bytes: dataBytes,
              name: 'image_${i + 1}.jpg',
              isUploading: true,
            );
            pendingItem.uploadFuture = _startBackgroundUpload(pendingItem);
            _selectedImages.add(pendingItem);
          } else if (!kIsWeb && File(img).existsSync()) {
            final pendingItem = ProductImageItem(
              path: img,
              name: img.split(RegExp(r'[\\/]')).last,
              isUploading: true,
            );
            pendingItem.uploadFuture = _startBackgroundUpload(pendingItem);
            _selectedImages.add(pendingItem);
          } else {
            _selectedImages.add(ProductImageItem(
              path: img,
              name: 'Image ${i + 1}',
            ));
          }
        }
      }

      // Populate Video (deferred to post-frame so edit screen loads instantly)
      if (item.videoUrl.trim().isNotEmpty) {
        _remoteVideoUrl = item.videoUrl.trim();
        _videoUrlController.text = item.videoUrl.trim();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _initPreviewVideo(item.videoUrl.trim());
        });
      }

      _addDiscount = item.hasDiscount;
      _discountController.text = item.discountPercent > 0 ? item.discountPercent.toStringAsFixed(1) : '';
      if (item.hasDiscount && item.price > 0 && item.discountPercent > 0) {
        final saleP = item.price * (1 - item.discountPercent / 100);
        _salePriceController.text = saleP.toStringAsFixed(0);
      }
      _stockController.text = item.stockQuantity.toString();
      _variants.addAll(item.variants);
      if (item.gstPercent != null) {
        _selectedGstPercent = item.gstPercent;
      }
      _trackInventory = item.trackInventory;
    }

    // Add listener to auto-calculate sale price on main price or discount change
    _priceController.addListener(_recalculateSalePriceFromDiscount);
    _discountController.addListener(_recalculateSalePriceFromDiscount);
  }

  bool _isUpdatingDiscount = false;

  void _recalculateSalePriceFromDiscount() {
    if (_isUpdatingDiscount) return;
    _isUpdatingDiscount = true;

    final origPrice = double.tryParse(_priceController.text.trim()) ?? 0.0;
    final discPct = double.tryParse(_discountController.text.trim()) ?? 0.0;

    if (origPrice > 0 && discPct >= 0 && discPct <= 100) {
      final saleP = origPrice * (1 - discPct / 100);
      _salePriceController.text = saleP.toStringAsFixed(0);
    } else if (origPrice > 0 && _discountController.text.isEmpty) {
      _salePriceController.text = origPrice.toStringAsFixed(0);
    }

    _isUpdatingDiscount = false;
    if (mounted && _addDiscount) {
      setState(() {});
    }
  }

  void _onSalePriceChanged(String val) {
    if (_isUpdatingDiscount) return;
    _isUpdatingDiscount = true;

    final origPrice = double.tryParse(_priceController.text.trim()) ?? 0.0;
    final salePrice = double.tryParse(val.trim()) ?? 0.0;

    if (origPrice > 0 && salePrice >= 0 && salePrice <= origPrice) {
      final discPct = ((origPrice - salePrice) / origPrice) * 100;
      _discountController.text = discPct.toStringAsFixed(1);
    }

    _isUpdatingDiscount = false;
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _priceController.removeListener(_recalculateSalePriceFromDiscount);
    _discountController.removeListener(_recalculateSalePriceFromDiscount);
    _titleController.dispose();
    _descriptionController.dispose();
    _priceController.dispose();
    _discountController.dispose();
    _salePriceController.dispose();
    _categoryController.dispose();
    _stockController.dispose();
    _videoUrlController.dispose();
    _previewVideoController?.dispose();
    super.dispose();
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
        ),
        backgroundColor: const Color(0xFFDC2626),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  void _showSuccessSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
        ),
        backgroundColor: const Color(0xFF10B981),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  void _enqueuePickedImages(List<ProductImageItem> newItems) {
    if (newItems.isEmpty) {
      if (mounted) setState(() => _isImageLoading = false);
      return;
    }
    for (final item in newItems) {
      item.isUploading = true;
      item.uploadFuture = _startBackgroundUpload(item);
      _selectedImages.add(item);
    }
    if (mounted) {
      setState(() {
        _isImageLoading = false;
        _activeImagePreviewIndex = _selectedImages.length - 1;
      });
      _showSuccessSnackBar('${newItems.length} image(s) added & uploading in background!');
    }
  }

  Future<void> _pickImagesFromGallery() async {
    setState(() => _isImageLoading = true);
    final bool isMobile = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);

    if (isMobile) {
      try {
        final picker = ImagePicker();
        // Native OS downsampling avoids decoding multi-megapixel photos on the Dart isolate.
        final pickedFiles = await picker.pickMultiImage(
          maxWidth: 960,
          maxHeight: 960,
          imageQuality: 78,
        );
        final items = pickedFiles
            .map((pf) => ProductImageItem(path: pf.path, name: pf.name))
            .toList();
        _enqueuePickedImages(items);
        return;
      } catch (e) {
        debugPrint('[AddProductScreen] ImagePicker mobile fallback: $e');
      }
    }

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'jfif'],
        allowMultiple: true,
        withData: kIsWeb,
      );
      if (result == null) {
        if (mounted) setState(() => _isImageLoading = false);
        return;
      }
      final items = <ProductImageItem>[];
      for (final file in result.files) {
        final hasBytes = file.bytes != null && file.bytes!.isNotEmpty;
        final hasPath = file.path != null && file.path!.isNotEmpty;
        if (hasBytes || hasPath) {
          items.add(ProductImageItem(
            path: file.path,
            bytes: hasBytes ? file.bytes : null,
            name: file.name,
          ));
        }
      }
      _enqueuePickedImages(items);
    } catch (e) {
      debugPrint('[AddProductScreen] FilePicker multiple: $e');
      if (mounted) {
        setState(() => _isImageLoading = false);
        _showErrorSnackBar('Gallery pick error: $e');
      }
    }
  }

  Future<void> _startBackgroundUpload(ProductImageItem item) async {
    if (item.isRemote) {
      item.isUploading = false;
      item.error = null;
      return;
    }
    item.isUploading = true;
    item.error = null;
    try {
      Uint8List? uploadBytes;
      if (item.bytes != null && item.bytes!.isNotEmpty) {
        uploadBytes = await ImageCompressHelper.compressImageBytes(item.bytes!);
      } else if (!kIsWeb && item.path != null && item.path!.isNotEmpty) {
        final f = File(item.path!);
        if (f.existsSync()) {
          uploadBytes = await ImageCompressHelper.compressImageFile(f);
        }
      }

      if (uploadBytes == null || uploadBytes.isEmpty) {
        item.error = 'Could not read image file';
        return;
      }

      item.bytes = uploadBytes;
      String? uploadError;
      final fileName = (item.name != null && item.name!.trim().isNotEmpty)
          ? item.name!.trim()
          : 'prod_${DateTime.now().millisecondsSinceEpoch}.jpg';

      final uploadedUrl = await UploadService()
          .uploadImageBytes(
            uploadBytes,
            fileName: fileName,
            folder: 'products',
            skipCompression: true,
            onError: (msg) => uploadError = msg,
          )
          .timeout(
            const Duration(seconds: 35),
            onTimeout: () {
              uploadError = 'Upload timed out';
              return null;
            },
          );

      if (uploadedUrl != null && uploadedUrl.isNotEmpty) {
        item.remoteUrl = uploadedUrl;
        item.error = null;
      } else {
        item.error = uploadError ?? 'Cloud upload failed';
      }
    } catch (e) {
      debugPrint('[AddProductScreen] background upload error: $e');
      item.error = e.toString();
    } finally {
      item.isUploading = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _initPreviewVideo(String source, {bool isFile = false}) async {
    final cleanSource = source.trim();
    if (cleanSource.isEmpty) return;

    setState(() {
      _isVideoLoading = true;
      _isVideoInitialized = false;
    });

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      try {
        WindowsVideoPlayer.registerWith();
      } catch (_) {}
    }

    try {
      _previewVideoController?.dispose();
      _previewVideoController = null;

      if (YouTubeService.isYouTubeUrl(cleanSource)) {
        final vidId = YouTubeService.extractVideoId(cleanSource);
        if (vidId != null && vidId.isNotEmpty && _selectedImages.isEmpty) {
          final thumbUrl = YouTubeService.getThumbnailUrl(vidId);
          _selectedImages.add(ProductImageItem(
            remoteUrl: thumbUrl,
            path: thumbUrl,
            name: 'YouTube Cover Thumbnail',
          ));
        }
      }

      final playablePath = await YouTubeService.getPlayableVideoPath(cleanSource).timeout(
        const Duration(seconds: 4),
        onTimeout: () => null,
      );
      if (playablePath == null || playablePath.isEmpty) {
        throw Exception('Could not resolve playable video: $cleanSource');
      }

      if (!kIsWeb && File(playablePath).existsSync()) {
        _previewVideoController = VideoPlayerController.file(
          File(playablePath),
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
      } else if (playablePath.startsWith('assets/')) {
        _previewVideoController = VideoPlayerController.asset(
          playablePath,
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
      } else if (playablePath.startsWith('http://') || playablePath.startsWith('https://')) {
        var netUrl = playablePath;
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows && netUrl.contains('localhost:')) {
          netUrl = netUrl.replaceAll('localhost:', '127.0.0.1:');
        }
        _previewVideoController = VideoPlayerController.networkUrl(
          Uri.parse(netUrl),
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
      } else {
        if (kIsWeb) {
          _previewVideoController = VideoPlayerController.networkUrl(
            Uri.parse(playablePath),
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
          );
        } else {
          _previewVideoController = VideoPlayerController.file(
            File(playablePath),
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
          );
        }
      }

      await _previewVideoController!.initialize().timeout(const Duration(seconds: 4));
      await _previewVideoController!.setVolume(_isVideoMuted ? 0.0 : 1.0);
      await _previewVideoController!.setLooping(true);
      // NOTE: Removed 60fps setState listener so parent screen never stutters during scrolling!
      await _previewVideoController!.play();

      if (mounted) {
        setState(() {
          _isVideoInitialized = true;
          _isVideoLoading = false;
        });
      }
    } catch (e) {
      debugPrint('[_initPreviewVideo] Video preview note: $e');
      if (mounted) {
        setState(() {
          _isVideoInitialized = false;
          _isVideoLoading = false;
        });
      }
    }
  }

  Future<String?> _persistVideoLocally(String? sourcePath, Uint8List? bytes, String fileName) async {
    if (kIsWeb) return sourcePath;
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final videosDir = Directory('${appDir.path}${Platform.pathSeparator}saved_product_videos');
      if (!videosDir.existsSync()) {
        videosDir.createSync(recursive: true);
      }
      final cleanExt = fileName.contains('.') ? '.${fileName.split('.').last}' : '.mp4';
      final cleanName = 'vid_${DateTime.now().millisecondsSinceEpoch}$cleanExt';
      final targetFile = File('${videosDir.path}${Platform.pathSeparator}$cleanName');

      if (sourcePath != null && sourcePath.isNotEmpty && File(sourcePath).existsSync()) {
        await File(sourcePath).copy(targetFile.path);
        return targetFile.path;
      } else if (bytes != null && bytes.isNotEmpty) {
        await targetFile.writeAsBytes(bytes);
        return targetFile.path;
      }
    } catch (e) {
      debugPrint('[_persistVideoLocally] note: $e');
    }
    return sourcePath;
  }

  Future<void> _pickVideo() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.video,
        withData: true,
      );
      if (result != null && result.files.isNotEmpty) {
        final file = result.files.first;
        final persistentPath = await _persistVideoLocally(file.path, file.bytes, file.name) ?? file.path;
        setState(() {
          _selectedVideoPath = persistentPath;
          _selectedVideoBytes = file.bytes;
          _selectedVideoFileName = file.name;
          _remoteVideoUrl = null;
          _videoUrlController.clear();
        });
        if (persistentPath != null && persistentPath.isNotEmpty) {
          _initPreviewVideo(persistentPath, isFile: true);
        }
        _showSuccessSnackBar('Video selected: ${file.name}');
        return;
      }
    } catch (e) {
      debugPrint('[_pickVideo] FilePicker fallback: $e');
    }

    try {
      final picker = ImagePicker();
      final pickedVideo = await picker.pickVideo(source: ImageSource.gallery);
      if (pickedVideo != null) {
        final bytes = await pickedVideo.readAsBytes();
        final persistentPath = await _persistVideoLocally(pickedVideo.path, bytes, pickedVideo.name) ?? pickedVideo.path;
        setState(() {
          _selectedVideoPath = persistentPath;
          _selectedVideoBytes = bytes;
          _selectedVideoFileName = pickedVideo.name;
          _remoteVideoUrl = null;
          _videoUrlController.clear();
        });
        _initPreviewVideo(persistentPath, isFile: true);
        _showSuccessSnackBar('Video selected: ${pickedVideo.name}');
      }
    } catch (e) {
      _showErrorSnackBar('Error picking video: $e');
    }
  }

  void _removeVideo() {
    _previewVideoController?.pause();
    _previewVideoController?.dispose();
    _previewVideoController = null;
    setState(() {
      _selectedVideoPath = null;
      _selectedVideoBytes = null;
      _selectedVideoFileName = null;
      _remoteVideoUrl = null;
      _videoUrlController.clear();
      _isVideoInitialized = false;
      _isVideoLoading = false;
    });
  }

  Widget _buildProductImageItem(ProductImageItem item, {bool isThumbnail = false}) {
    final int cacheDimension = isThumbnail ? 140 : 500;
    Widget content;

    if (item.bytes != null && item.bytes!.isNotEmpty) {
      content = Image.memory(
        item.bytes!,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        cacheWidth: cacheDimension,
        cacheHeight: cacheDimension,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) => Container(
          color: const Color(0xFFE5EDF6),
          child: const Center(child: Icon(Icons.broken_image_rounded, color: Color(0xFF94A3B8), size: 20)),
        ),
      );
    } else {
      final resolvedUrl = item.getResolvedUrl();
      if (resolvedUrl.startsWith('http://') || resolvedUrl.startsWith('https://')) {
        content = Image.network(
          resolvedUrl,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          cacheWidth: cacheDimension,
          cacheHeight: cacheDimension,
          gaplessPlayback: true,
          errorBuilder: (context, error, stackTrace) => Container(
            color: const Color(0xFFE5EDF6),
            child: const Center(child: Icon(Icons.broken_image_rounded, color: Color(0xFF94A3B8), size: 20)),
          ),
        );
      } else if (item.path != null && item.path!.isNotEmpty) {
        final f = File(item.path!);
        content = Image.file(
          f,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          cacheWidth: cacheDimension,
          cacheHeight: cacheDimension,
          gaplessPlayback: true,
          errorBuilder: (context, error, stackTrace) => Container(
            color: const Color(0xFFE5EDF6),
            child: const Center(child: Icon(Icons.broken_image_rounded, color: Color(0xFF94A3B8), size: 20)),
          ),
        );
      } else {
        content = Container(
          color: const Color(0xFFE5EDF6),
          child: const Center(child: Icon(Icons.broken_image_rounded, color: Color(0xFF94A3B8), size: 20)),
        );
      }
    }

    if (item.isUploading) {
      return Stack(
        fit: StackFit.expand,
        children: [
          content,
          RepaintBoundary(
            child: Container(
              color: Colors.black38,
              child: const Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return content;
  }

  void _addVariantDialog({ProductVariant? existing, int? editIndex}) {
    final isEditingVariant = existing != null && editIndex != null;
    final vNameCtrl = TextEditingController(text: existing?.name ?? '');
    final vPriceCtrl = TextEditingController(
      text: existing != null
          ? (existing.price % 1 == 0
              ? existing.price.toStringAsFixed(0)
              : existing.price.toStringAsFixed(2))
          : '',
    );
    final vDiscCtrl = TextEditingController(
      text: existing != null && existing.discountPercent > 0
          ? (existing.discountPercent % 1 == 0
              ? existing.discountPercent.toStringAsFixed(0)
              : existing.discountPercent.toStringAsFixed(1))
          : '',
    );
    final vSalePriceCtrl = TextEditingController(
      text: existing?.salePrice != null
          ? (existing!.salePrice! % 1 == 0
              ? existing.salePrice!.toStringAsFixed(0)
              : existing.salePrice!.toStringAsFixed(2))
          : '',
    );
    bool vAddDiscount = existing?.hasDiscount ?? false;
    bool isCalcVariant = false;
    final currency = db.restaurant?.currencySymbol ?? '₹';

    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) {
          void calcVariantSalePrice() {
            if (isCalcVariant) return;
            isCalcVariant = true;
            final p = double.tryParse(vPriceCtrl.text.trim()) ?? 0.0;
            final d = double.tryParse(vDiscCtrl.text.trim()) ?? 0.0;
            if (p > 0 && d >= 0 && d <= 100) {
              vSalePriceCtrl.text = (p * (1 - d / 100)).toStringAsFixed(0);
            }
            isCalcVariant = false;
          }

          void calcVariantDiscountPct(String val) {
            if (isCalcVariant) return;
            isCalcVariant = true;
            final p = double.tryParse(vPriceCtrl.text.trim()) ?? 0.0;
            final s = double.tryParse(val.trim()) ?? 0.0;
            if (p > 0 && s >= 0 && s <= p) {
              vDiscCtrl.text = (((p - s) / p) * 100).toStringAsFixed(1);
            }
            isCalcVariant = false;
          }

          final screenWidth = MediaQuery.sizeOf(context).width;
          final dialogWidth =
              screenWidth > 600 ? 460.0 : (screenWidth * 0.9).clamp(290.0, 460.0);

          return AlertDialog(
            backgroundColor: _ProductFormTheme.cardTop,
            surfaceTintColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: const BorderSide(
                color: _ProductFormTheme.cardBorder,
                width: 1.2,
              ),
            ),
            titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            actionsPadding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
            title: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: _ProductFormTheme.violetSoft,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: _ProductFormTheme.violet.withValues(alpha: 0.2),
                    ),
                  ),
                  child: const Icon(
                    Icons.layers_rounded,
                    color: _ProductFormTheme.violet,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isEditingVariant ? 'Edit Variant' : 'Add Variant',
                        style: const TextStyle(
                          color: _ProductFormTheme.ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 16.5,
                        ),
                      ),
                      const Text(
                        'Configure size, portion price & offer',
                        style: TextStyle(
                          color: _ProductFormTheme.inkSecondary,
                          fontWeight: FontWeight.w500,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: dialogWidth,
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildFieldLabel('Variant Name', required: true),
                    const SizedBox(height: 6),
                    _buildNeumorphicInputField(
                      controller: vNameCtrl,
                      hintText: 'e.g. Half, Full, 500g, Regular',
                      prefixIcon: Icons.label_outline_rounded,
                    ),
                    const SizedBox(height: 12),
                    _buildFieldLabel('Variant Price ($currency)', required: true),
                    const SizedBox(height: 6),
                    _buildNeumorphicInputField(
                      controller: vPriceCtrl,
                      hintText: '0.00',
                      prefixLabel: currency,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) {
                        if (vAddDiscount) calcVariantSalePrice();
                      },
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: _ProductFormTheme.sunkenSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _ProductFormTheme.cardBorder),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: _ProductFormTheme.emeraldSoft,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: const Icon(
                              Icons.local_offer_outlined,
                              size: 16,
                              color: _ProductFormTheme.emerald,
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'Add Discount',
                              style: TextStyle(
                                color: _ProductFormTheme.ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Switch.adaptive(
                            value: vAddDiscount,
                            activeTrackColor: _ProductFormTheme.cobalt,
                            activeThumbColor: Colors.white,
                            inactiveTrackColor: const Color(0xFFD5E1F0),
                            onChanged: (val) {
                              setDialogState(() {
                                vAddDiscount = val;
                                if (val) calcVariantSalePrice();
                              });
                            },
                          ),
                        ],
                      ),
                    ),
                    if (vAddDiscount) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildFieldLabel('Discount (%)'),
                                const SizedBox(height: 6),
                                _buildNeumorphicInputField(
                                  controller: vDiscCtrl,
                                  hintText: '10',
                                  prefixIcon: Icons.percent_rounded,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  onChanged: (_) => calcVariantSalePrice(),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildFieldLabel('Sale Price'),
                                const SizedBox(height: 6),
                                _buildNeumorphicInputField(
                                  controller: vSalePriceCtrl,
                                  hintText: 'Sale Price',
                                  prefixLabel: currency,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  onChanged: (val) => calcVariantDiscountPct(val),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _ProductFormTheme.inkSecondary,
                  side: const BorderSide(color: _ProductFormTheme.cardBorder),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 11,
                  ),
                ),
                child: const Text(
                  'Cancel',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [
                      _ProductFormTheme.cobaltStart,
                      _ProductFormTheme.cobaltEnd,
                    ],
                  ),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x300A66FF),
                      blurRadius: 8,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
                child: ElevatedButton(
                  onPressed: () {
                    final name = vNameCtrl.text.trim();
                    final price = double.tryParse(vPriceCtrl.text.trim()) ?? 0.0;
                    final discPct = double.tryParse(vDiscCtrl.text.trim()) ?? 0.0;

                    if (name.isEmpty) {
                      _showErrorSnackBar('Please enter variant name');
                      return;
                    }
                    if (price <= 0) {
                      _showErrorSnackBar('Please enter valid variant price');
                      return;
                    }

                    final updatedVariant = ProductVariant(
                      name: name,
                      price: price,
                      hasDiscount: vAddDiscount,
                      discountPercent: discPct,
                      salePrice: vAddDiscount && discPct > 0
                          ? price * (1 - discPct / 100)
                          : null,
                    );

                    setState(() {
                      if (isEditingVariant) {
                        _variants[editIndex] = updatedVariant;
                      } else {
                        _variants.add(updatedVariant);
                      }
                      _priceController.text = '0';
                    });
                    Navigator.pop(context);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 11,
                    ),
                  ),
                  child: Text(
                    isEditingVariant ? 'Save Changes' : 'Add Variant',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _addNewCategoryDialog() {
    _categoryController.clear();
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: _ProductFormTheme.cardTop,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(
            color: _ProductFormTheme.cardBorder,
            width: 1.2,
          ),
        ),
        contentPadding: const EdgeInsets.all(20),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: _ProductFormTheme.cobaltSoft,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: _ProductFormTheme.cobalt.withValues(alpha: 0.2),
                      ),
                    ),
                    child: const Icon(
                      Icons.category_rounded,
                      color: _ProductFormTheme.cobalt,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'New Category',
                          style: TextStyle(
                            color: _ProductFormTheme.ink,
                            fontWeight: FontWeight.w800,
                            fontSize: 16.5,
                          ),
                        ),
                        Text(
                          'Organize dishes across POS & web menu',
                          style: TextStyle(
                            color: _ProductFormTheme.inkSecondary,
                            fontWeight: FontWeight.w500,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _buildFieldLabel('Category Name', required: true),
              const SizedBox(height: 6),
              _buildNeumorphicInputField(
                controller: _categoryController,
                hintText: 'e.g. Desserts, Beverages, Starters',
                prefixIcon: Icons.folder_open_rounded,
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _ProductFormTheme.inkSecondary,
                      side: const BorderSide(color: _ProductFormTheme.cardBorder),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 11,
                      ),
                    ),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [
                          _ProductFormTheme.cobaltStart,
                          _ProductFormTheme.cobaltEnd,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x300A66FF),
                          blurRadius: 8,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: ElevatedButton(
                      onPressed: () async {
                        final cat = _categoryController.text.trim();
                        if (cat.isNotEmpty) {
                          await db.addCategory(cat);
                          setState(() {
                            _selectedCategory = cat;
                          });
                          if (!mounted) return;
                          Navigator.pop(context);
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 11,
                        ),
                      ),
                      child: const Text(
                        'Create',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _isSaving = false;

  Future<void> _saveProduct() async {
    if (_isSaving) return;

    final title = _titleController.text.trim();
    final price = double.tryParse(_priceController.text.trim()) ?? 0.0;

    if (title.isEmpty) {
      _showErrorSnackBar('Product title is required!');
      return;
    }

    final String catName = _selectedCategory.trim().isNotEmpty
        ? _selectedCategory.trim()
        : (db.categories.isNotEmpty ? db.categories.first : 'Main Course');

    final String foodType = _selectedType.trim().isNotEmpty ? _selectedType.trim() : 'Veg';

    if (price <= 0 && _variants.isEmpty) {
      _showErrorSnackBar('Price is required! Please enter a price or add variants.');
      return;
    }

    setState(() => _isSaving = true);

    try {
      final discountVal = double.tryParse(_discountController.text.trim()) ?? 0.0;
      final stockVal = int.tryParse(_stockController.text.trim()) ?? 50;

      // 1. Process & Upload All Images Concurrently (with automatic retry for failed uploads)
      int failedCloudUploads = 0;
      final uploadTasks = _selectedImages.map((img) async {
        // A. Already uploaded to cloud / server URL
        if (img.isRemote) {
          return ApiEndpoints.resolveMediaUrl(img.remoteUrl!);
        }

        // B. Await in-flight background upload
        if (img.uploadFuture != null && img.isUploading) {
          try {
            await img.uploadFuture!.timeout(const Duration(seconds: 30));
          } catch (_) {}
        }
        if (img.isRemote) {
          return ApiEndpoints.resolveMediaUrl(img.remoteUrl!);
        }

        // C. Retry upload once if background upload previously failed or had not started
        try {
          await _startBackgroundUpload(img).timeout(const Duration(seconds: 25));
        } catch (_) {}
        if (img.isRemote || (img.remoteUrl != null && img.remoteUrl!.isNotEmpty)) {
          return ApiEndpoints.resolveMediaUrl(img.remoteUrl!);
        }

        // D. Offline fallback only if cloud upload is genuinely unreachable
        failedCloudUploads++;
        if (img.bytes != null && img.bytes!.isNotEmpty && img.bytes!.lengthInBytes <= 400 * 1024) {
          return 'data:image/jpeg;base64,${base64Encode(img.bytes!)}';
        }
        if (img.path != null && img.path!.isNotEmpty) {
          return img.path!;
        }
        return '';
      }).toList();

      final results = await Future.wait(uploadTasks);
      final List<String> finalImageUrls = results.where((url) => url.isNotEmpty).toList();

      // 2. Process & Upload Video
      String finalVideoUrl = '';
      if (_remoteVideoUrl != null && _remoteVideoUrl!.trim().isNotEmpty) {
        final rawVid = _remoteVideoUrl!.trim();
        finalVideoUrl = YouTubeService.isYouTubeUrl(rawVid) ? rawVid : ApiEndpoints.resolveMediaUrl(rawVid);
      } else if (_videoUrlController.text.trim().isNotEmpty) {
        final rawVid = _videoUrlController.text.trim();
        finalVideoUrl = YouTubeService.isYouTubeUrl(rawVid) ? rawVid : ApiEndpoints.resolveMediaUrl(rawVid);
      } else if (_selectedVideoPath != null && _selectedVideoPath!.trim().isNotEmpty) {
        finalVideoUrl = _selectedVideoPath!.trim();
      }

      if (_selectedVideoPath != null &&
          _selectedVideoPath!.isNotEmpty &&
          !_selectedVideoPath!.startsWith('http')) {
        try {
          final file = File(_selectedVideoPath!);
          if (file.existsSync()) {
            final uploadedVideo = await UploadService().uploadVideo(file, folder: 'products/videos').timeout(
              const Duration(minutes: 3),
              onTimeout: () => null,
            );
            if (uploadedVideo != null && uploadedVideo.isNotEmpty) {
              finalVideoUrl = ApiEndpoints.resolveMediaUrl(uploadedVideo);
            }
          }
        } catch (e) {
          debugPrint('[AddProductScreen] video file upload error: $e');
        }
      } else if (_selectedVideoBytes != null && _selectedVideoBytes!.isNotEmpty) {
        try {
          final uploadedVideo = await UploadService().uploadVideoBytes(
            _selectedVideoBytes!,
            fileName: _selectedVideoFileName ?? 'video_${DateTime.now().millisecondsSinceEpoch}.mp4',
            folder: 'products/videos',
          ).timeout(
            const Duration(minutes: 3),
            onTimeout: () => null,
          );
          if (uploadedVideo != null && uploadedVideo.isNotEmpty) {
            finalVideoUrl = ApiEndpoints.resolveMediaUrl(uploadedVideo);
          }
        } catch (e) {
          debugPrint('[AddProductScreen] video bytes upload error: $e');
        }
      }

      // Fallback thumbnail from YouTube
      if (finalImageUrls.isEmpty && finalVideoUrl.isNotEmpty && YouTubeService.isYouTubeUrl(finalVideoUrl)) {
        final vidId = YouTubeService.extractVideoId(finalVideoUrl);
        if (vidId != null && vidId.isNotEmpty) {
          final thumbUrl = YouTubeService.getThumbnailUrl(vidId);
          finalImageUrls.add(thumbUrl);
        }
      }

      final existingProdId = widget.editItem?.productId.trim() ?? '';
      final existingId = widget.editItem?.id.trim() ?? '';
      final uniqueProdId = existingProdId.isNotEmpty
          ? existingProdId
          : (existingId.isNotEmpty
              ? existingId
              : 'PRD-${DateTime.now().millisecondsSinceEpoch.toString().substring(5)}-${1000 + (DateTime.now().microsecond % 9000)}');

      final double calculatedSalePrice = _addDiscount && discountVal > 0
          ? price * (1 - discountVal / 100)
          : (double.tryParse(_salePriceController.text.trim()) ?? price);

      final item = MenuItemModel(
        id: existingId.isNotEmpty ? existingId : uniqueProdId,
        productId: uniqueProdId,
        name: title,
        category: catName,
        price: _variants.isNotEmpty ? 0.0 : price,
        salePrice: _variants.isNotEmpty ? null : (_addDiscount ? calculatedSalePrice : null),
        description: _descriptionController.text.trim(),
        emoji: '🥘',
        imageUrl: finalImageUrls.isNotEmpty ? finalImageUrls.first : '',
        images: finalImageUrls,
        videoUrl: finalVideoUrl,
        itemType: foodType,
        hasDiscount: _addDiscount,
        discountPercent: discountVal,
        stockQuantity: stockVal,
        variants: List.from(_variants),
        addons: List.from(widget.editItem?.addons ?? const []),
        gstPercent: _selectedGstPercent,
        trackInventory: _trackInventory,
      );

      String? remoteSyncError;
      await db.saveMenuItem(
        item,
        isEdit: widget.editItem != null,
        awaitRemoteSync: true,
        onRemoteSyncError: (err) => remoteSyncError = err,
      );
      if (!mounted) return;

      if (remoteSyncError != null) {
        _showErrorSnackBar('Saved locally, but server sync failed: $remoteSyncError');
      } else if (failedCloudUploads > 0) {
        _showErrorSnackBar(
          'Product saved, but $failedCloudUploads image(s) could not upload to cloud.',
        );
      } else {
        _showSuccessSnackBar(
          widget.editItem != null ? 'Product updated successfully!' : 'Product saved successfully!',
        );
      }
      Navigator.pop(context, true);
    } catch (e) {
      debugPrint('[AddProductScreen] _saveProduct error: $e');
      if (mounted) {
        _showErrorSnackBar('Failed to save product: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final isWide = mediaQuery.size.width >= 680;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: _ProductFormTheme.pageBottom,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Theme(
        data: _ProductFormTheme.lightTheme(),
        child: Scaffold(
          resizeToAvoidBottomInset: true,
          backgroundColor: _ProductFormTheme.pageTop,
          body: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  _ProductFormTheme.pageTop,
                  _ProductFormTheme.pageMid,
                  _ProductFormTheme.pageBottom,
                ],
                stops: [0.0, 0.45, 1.0],
              ),
            ),
            child: Column(
              children: [
                _buildTopHeader(),
                Expanded(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          isWide ? 20 : 14,
                          14,
                          isWide ? 20 : 14,
                          24,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 1. Basic Info Card (Title, Description, Category)
                            _buildBasicInfoCard(),

                            // 2. Food Type Selector Card
                            _buildFoodTypeCard(),

                            // 3. Pricing & Discount Card
                            _buildPricingCard(),

                            // 4. Images Gallery Card
                            _buildImagesCard(),

                            // 5. Video Card (Optional)
                            _buildVideoCard(),

                            // 6. Variants Accordion Card
                            _buildVariantsAccordion(),

                            // 7. GST Accordion Card
                            _buildGstAccordion(),

                            // 8. Inventory Accordion Card
                            _buildInventoryAccordion(),

                            const SizedBox(height: 6),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                _buildStickyBottomBar(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // --- Hero Top Header Banner ---
  Widget _buildTopHeader() {
    final isEditing = widget.editItem != null;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
            border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1),
            boxShadow: const [
              BoxShadow(
                color: Color(0x20B4C7E0),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
            child: SafeArea(
              bottom: false,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 370;
                  final artSize = compact ? 74.0 : 88.0;
                  final waveFlatEnd =
                      (constraints.maxWidth - artSize - 38).clamp(130.0, 430.0);
                  final waveTopEnd =
                      (waveFlatEnd + 62).clamp(waveFlatEnd + 24, constraints.maxWidth - artSize + 6);

                  return SizedBox(
                    height: compact ? 88 : 96,
                    child: Stack(
                      children: [
                        const Positioned.fill(child: ColoredBox(color: Colors.white)),
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _ProductHeaderWavePainter(
                              waveFlatEndX: waveFlatEnd,
                              waveTopEndX: waveTopEnd,
                            ),
                          ),
                        ),
                        Positioned(
                          right: compact ? 10 : 16,
                          top: 4,
                          bottom: 4,
                          child: SizedBox(
                            width: artSize,
                            child: Center(
                              child: Image.asset(
                                'assets/images/add_product_header_porcelain.jpg',
                                width: artSize,
                                height: artSize,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) => Image.asset(
                                  'assets/images/order_header_porcelain.png',
                                  width: artSize,
                                  height: artSize,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, _, _) => Container(
                                    width: 58,
                                    height: 58,
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        colors: [
                                          _ProductFormTheme.cobaltStart,
                                          _ProductFormTheme.cobaltEnd,
                                        ],
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                      ),
                                      borderRadius: BorderRadius.circular(18),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x300A66FF),
                                          blurRadius: 12,
                                          offset: Offset(0, 5),
                                        ),
                                      ],
                                    ),
                                    child: const Icon(
                                      Icons.restaurant_menu_rounded,
                                      color: Colors.white,
                                      size: 28,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              14,
                              10,
                              artSize + (compact ? 18 : 26),
                              12,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                GestureDetector(
                                  onTap: () => Navigator.pop(context),
                                  child: Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: const Color(0xFFD9E5F5),
                                        width: 1,
                                      ),
                                      boxShadow: _ProductFormTheme.controlShadows,
                                    ),
                                    child: const Icon(
                                      Icons.arrow_back_rounded,
                                      color: _ProductFormTheme.ink,
                                      size: 19,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              isEditing ? 'Edit Product' : 'Add Product',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: compact ? 17.5 : 19,
                                                fontWeight: FontWeight.w800,
                                                color: _ProductFormTheme.ink,
                                                letterSpacing: -0.35,
                                                height: 1.1,
                                              ),
                                            ),
                                          ),
                                          if (isEditing) ...[
                                            const SizedBox(width: 8),
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 3,
                                              ),
                                              decoration: BoxDecoration(
                                                color: _ProductFormTheme.cobaltSoft,
                                                borderRadius: BorderRadius.circular(20),
                                                border: Border.all(
                                                  color: _ProductFormTheme.cobaltBorder,
                                                ),
                                              ),
                                              child: const Text(
                                                'Editing',
                                                style: TextStyle(
                                                  color: _ProductFormTheme.cobalt,
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        isEditing
                                            ? 'Update menu details, pricing, tax & stock settings.'
                                            : 'Create dish details, pricing, photos, GST & stock.',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w500,
                                          color: _ProductFormTheme.inkSecondary,
                                          height: 1.25,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --- Sticky Bottom Save Button ---
  Widget _buildStickyBottomBar() {
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final isEditing = widget.editItem != null;

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Container(
          padding: EdgeInsets.fromLTRB(
            16,
            10,
            16,
            bottomPadding > 0 ? bottomPadding + 8 : 14,
          ),
          decoration: BoxDecoration(
            color: const Color(0xF5F4F8FD),
            border: const Border(
              top: BorderSide(color: _ProductFormTheme.cardBorder, width: 1),
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x180F172A),
                blurRadius: 12,
                offset: Offset(0, -4),
              ),
            ],
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Container(
              width: double.infinity,
              height: 48,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(
                  colors: _isSaving
                      ? const [Color(0xFF93C5FD), Color(0xFF60A5FA)]
                      : const [
                          _ProductFormTheme.cobaltStart,
                          _ProductFormTheme.cobaltEnd,
                        ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: _isSaving
                    ? null
                    : const [
                        BoxShadow(
                          color: Color(0x420A66FF),
                          blurRadius: 14,
                          offset: Offset(0, 6),
                        ),
                      ],
              ),
              child: ElevatedButton(
                onPressed: _isSaving ? null : _saveProduct,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  disabledBackgroundColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                ),
                child: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.2,
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isEditing
                                ? Icons.check_circle_outline_rounded
                                : Icons.save_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              isEditing ? 'Update Product' : 'Save Product',
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --- Helper: Light-Porcelain Outer Card ---
  Widget _buildNeumorphicCard({
    required Widget child,
    EdgeInsetsGeometry? padding,
    EdgeInsetsGeometry? margin,
  }) {
    return RepaintBoundary(
      child: Container(
        margin: margin ?? const EdgeInsets.only(bottom: 14),
        padding: padding ?? const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_ProductFormTheme.cardTop, _ProductFormTheme.cardBottom],
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _ProductFormTheme.cardBorder, width: 1.2),
          boxShadow: _ProductFormTheme.cardShadows,
        ),
        child: child,
      ),
    );
  }

  // --- Helper: Clean Porcelain Input Field ---
  Widget _buildNeumorphicInputField({
    required TextEditingController controller,
    required String hintText,
    bool enabled = true,
    TextInputType? keyboardType,
    int maxLines = 1,
    ValueChanged<String>? onChanged,
    Widget? suffix,
    IconData? prefixIcon,
    String? prefixLabel,
    Color? prefixColor,
  }) {
    final effectivePrefixColor = prefixColor ?? _ProductFormTheme.inkSecondary;
    Widget? prefixWidget;
    if (prefixLabel != null) {
      prefixWidget = Padding(
        padding: const EdgeInsets.only(left: 2, right: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              alignment: Alignment.center,
              child: Text(
                prefixLabel,
                style: TextStyle(
                  color: enabled
                      ? _ProductFormTheme.cobalt
                      : _ProductFormTheme.inkMuted,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Container(
              width: 1,
              height: 22,
              color: _ProductFormTheme.divider,
            ),
          ],
        ),
      );
    } else if (prefixIcon != null) {
      prefixWidget = Padding(
        padding: const EdgeInsets.only(left: 2, right: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 38,
              child: Icon(
                prefixIcon,
                size: 18,
                color: enabled
                    ? effectivePrefixColor
                    : _ProductFormTheme.inkMuted,
              ),
            ),
            Container(
              width: 1,
              height: 22,
              color: _ProductFormTheme.divider,
            ),
          ],
        ),
      );
    }

    return TextField(
      controller: controller,
      enabled: enabled,
      textAlign: TextAlign.start,
      textAlignVertical:
          maxLines > 1 ? TextAlignVertical.top : TextAlignVertical.center,
      maxLines: maxLines,
      keyboardType: keyboardType,
      onChanged: onChanged,
      style: TextStyle(
        color: enabled ? _ProductFormTheme.ink : _ProductFormTheme.inkSecondary,
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
      ),
      decoration: InputDecoration(
        filled: true,
        fillColor: enabled
            ? _ProductFormTheme.sunkenSurface
            : _ProductFormTheme.disabledSurface,
        hintText: hintText,
        hintStyle: const TextStyle(
          color: _ProductFormTheme.inkMuted,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        prefixIcon: prefixWidget,
        prefixIconConstraints: prefixWidget != null
            ? const BoxConstraints(minWidth: 48, minHeight: 44)
            : null,
        suffixIcon: suffix,
        contentPadding: EdgeInsets.symmetric(
          horizontal: prefixWidget != null ? 10 : 14,
          vertical: maxLines > 1 ? 12 : 13,
        ),
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(
            color: _ProductFormTheme.fieldBorder,
            width: 1.15,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(
            color: _ProductFormTheme.fieldBorder,
            width: 1.15,
          ),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(
            color: _ProductFormTheme.cardBorder,
            width: 1.0,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(
            color: _ProductFormTheme.cobalt,
            width: 1.6,
          ),
        ),
      ),
    );
  }

  // --- Helper: Section Title Header with Pastel Icon Badge ---
  Widget _buildSectionTitle(
    String title, {
    String? subtitle,
    IconData? icon,
    Color iconColor = _ProductFormTheme.cobalt,
    Color iconBg = _ProductFormTheme.cobaltSoft,
    Widget? trailing,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: iconColor.withValues(alpha: 0.18),
                width: 1,
              ),
            ),
            child: Icon(icon, size: 18, color: iconColor),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: _ProductFormTheme.ink,
                  letterSpacing: -0.2,
                ),
              ),
              if (subtitle != null && subtitle.isNotEmpty) ...[
                const SizedBox(height: 1.5),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11.2,
                    fontWeight: FontWeight.w500,
                    color: _ProductFormTheme.inkSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          trailing,
        ],
      ],
    );
  }

  Widget _buildFieldLabel(String text, {bool required = false}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: _ProductFormTheme.ink,
            ),
          ),
        ),
        if (required)
          const Text(
            ' *',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: _ProductFormTheme.rose,
            ),
          ),
      ],
    );
  }

  Widget _buildStatusPill(
    String label, {
    Color textColor = _ProductFormTheme.cobalt,
    Color bgColor = _ProductFormTheme.cobaltSoft,
    Color? borderColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: borderColor ?? textColor.withValues(alpha: 0.24),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }

  // 1. Basic Info Card
  Widget _buildBasicInfoCard() {
    return _buildNeumorphicCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionTitle(
            'Basic Information',
            subtitle: 'Product name, notes & menu category',
            icon: Icons.restaurant_menu_rounded,
            iconColor: _ProductFormTheme.cobalt,
            iconBg: _ProductFormTheme.cobaltSoft,
            trailing: _buildStatusPill('Required'),
          ),
          const SizedBox(height: 14),

          // Title Field
          _buildFieldLabel('Title', required: true),
          const SizedBox(height: 6),
          _buildNeumorphicInputField(
            controller: _titleController,
            hintText: 'Product Name',
            prefixIcon: Icons.fastfood_rounded,
            prefixColor: _ProductFormTheme.cobalt,
          ),

          const SizedBox(height: 12),

          // Description Field
          _buildFieldLabel('Description (Optional)'),
          const SizedBox(height: 6),
          _buildNeumorphicInputField(
            controller: _descriptionController,
            hintText: 'Product Description',
            maxLines: 2,
            prefixIcon: Icons.notes_rounded,
          ),

          const SizedBox(height: 12),

          // Category Selector Row
          _buildFieldLabel('Category', required: true),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final currentCat = db.categories.contains(_selectedCategory)
                        ? _selectedCategory
                        : (db.categories.isNotEmpty ? db.categories.first : null);
                    return Theme(
                      data: Theme.of(context).copyWith(
                        hoverColor: Colors.transparent,
                        splashColor: Colors.transparent,
                        highlightColor: Colors.transparent,
                      ),
                      child: PopupMenuButton<String>(
                        position: PopupMenuPosition.under,
                        offset: const Offset(0, 6),
                        elevation: 8,
                        shadowColor: const Color(0x28B8CBE4),
                        color: _ProductFormTheme.cardTop,
                        surfaceTintColor: Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: const BorderSide(
                            color: _ProductFormTheme.cardBorder,
                            width: 1.2,
                          ),
                        ),
                        constraints: BoxConstraints(
                          minWidth: constraints.maxWidth,
                          maxWidth: constraints.maxWidth,
                          maxHeight: 260,
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        onSelected: (val) {
                          setState(() => _selectedCategory = val);
                        },
                        itemBuilder: (context) {
                          return db.categories.map((cat) {
                            final isSelected = cat == currentCat;
                            return PopupMenuItem<String>(
                              value: cat,
                              height: 44,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  gradient: isSelected
                                      ? const LinearGradient(
                                          colors: [
                                            _ProductFormTheme.cobaltStart,
                                            _ProductFormTheme.cobaltEnd,
                                          ],
                                        )
                                      : null,
                                  color: isSelected
                                      ? null
                                      : _ProductFormTheme.sunkenSurface,
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: isSelected
                                        ? _ProductFormTheme.cobaltEnd
                                        : _ProductFormTheme.cardBorder,
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        cat,
                                        style: TextStyle(
                                          color: isSelected
                                              ? Colors.white
                                              : _ProductFormTheme.ink,
                                          fontSize: 13,
                                          fontWeight: isSelected
                                              ? FontWeight.w700
                                              : FontWeight.w600,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (isSelected)
                                      const Icon(
                                        Icons.check_circle_rounded,
                                        color: Colors.white,
                                        size: 16,
                                      ),
                                  ],
                                ),
                              ),
                            );
                          }).toList();
                        },
                        child: Container(
                          height: 46,
                          padding: const EdgeInsets.only(left: 2, right: 12),
                          decoration: BoxDecoration(
                            color: _ProductFormTheme.sunkenSurface,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: _ProductFormTheme.fieldBorder,
                              width: 1.15,
                            ),
                          ),
                          child: Row(
                            children: [
                              const SizedBox(
                                width: 38,
                                child: Icon(
                                  Icons.category_outlined,
                                  color: _ProductFormTheme.cobalt,
                                  size: 18,
                                ),
                              ),
                              Container(
                                width: 1,
                                height: 22,
                                color: _ProductFormTheme.divider,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  currentCat ?? 'Select Category',
                                  style: TextStyle(
                                    color: currentCat != null
                                        ? _ProductFormTheme.ink
                                        : _ProductFormTheme.inkMuted,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: _ProductFormTheme.cobalt,
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _addNewCategoryDialog,
                borderRadius: BorderRadius.circular(13),
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [
                        _ProductFormTheme.cobaltStart,
                        _ProductFormTheme.cobaltEnd,
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(13),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x300A66FF),
                        blurRadius: 8,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, color: Colors.white, size: 18),
                      SizedBox(width: 4),
                      Text(
                        'New',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // 2. Food Type Selector Card
  Widget _buildFoodTypeCard() {
    Color activeColor = _ProductFormTheme.emerald;
    Color activeBg = _ProductFormTheme.emeraldSoft;
    switch (_selectedType) {
      case 'Non-Veg':
        activeColor = _ProductFormTheme.rose;
        activeBg = _ProductFormTheme.roseSoft;
        break;
      case 'Egg':
        activeColor = _ProductFormTheme.amber;
        activeBg = _ProductFormTheme.amberSoft;
        break;
      case 'Beverage':
        activeColor = _ProductFormTheme.teal;
        activeBg = _ProductFormTheme.tealSoft;
        break;
    }

    return _buildNeumorphicCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionTitle(
            'Food Type',
            subtitle: 'Dietary mark for POS, KOT & storefront',
            icon: Icons.eco_rounded,
            iconColor: _ProductFormTheme.emerald,
            iconBg: _ProductFormTheme.emeraldSoft,
            trailing: _buildStatusPill(
              _selectedType,
              textColor: activeColor,
              bgColor: activeBg,
            ),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                _buildDietaryOption(
                  'Veg',
                  const Color(0xFF16A34A),
                  _selectedType == 'Veg',
                  () => setState(() => _selectedType = 'Veg'),
                ),
                const SizedBox(width: 8),
                _buildDietaryOption(
                  'Non-Veg',
                  const Color(0xFFE11D48),
                  _selectedType == 'Non-Veg',
                  () => setState(() => _selectedType = 'Non-Veg'),
                ),
                const SizedBox(width: 8),
                _buildDietaryOption(
                  'Egg',
                  const Color(0xFFD97706),
                  _selectedType == 'Egg',
                  () => setState(() => _selectedType = 'Egg'),
                ),
                const SizedBox(width: 8),
                _buildDietaryOption(
                  'Beverage',
                  const Color(0xFF0284C7),
                  _selectedType == 'Beverage',
                  () => setState(() => _selectedType = 'Beverage'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDietaryOption(
    String label,
    Color color,
    bool isSelected,
    VoidCallback onTap,
  ) {
    final isBeverage = label == 'Beverage';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withValues(alpha: 0.11)
              : _ProductFormTheme.sunkenSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? color : _ProductFormTheme.cardBorder,
            width: isSelected ? 1.5 : 1.1,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: color.withValues(alpha: 0.14),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ]
              : _ProductFormTheme.controlShadows,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isBeverage)
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Icon(
                  Icons.local_cafe_rounded,
                  size: 12,
                  color: color,
                ),
              )
            else
              Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: color, width: 1.6),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Center(
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w700,
                fontSize: 12.5,
                color: isSelected ? color : _ProductFormTheme.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 3. Pricing & Discount Card
  Widget _buildPricingCard() {
    final currency = db.restaurant?.currencySymbol ?? '₹';
    final hasVariants = _variants.isNotEmpty;
    final basePrice = double.tryParse(_priceController.text.trim()) ?? 0.0;
    final discPct = double.tryParse(_discountController.text.trim()) ?? 0.0;
    final salePrice = double.tryParse(_salePriceController.text.trim()) ?? 0.0;
    final showSavings =
        !hasVariants && _addDiscount && basePrice > 0 && discPct > 0 && salePrice >= 0;

    return _buildNeumorphicCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionTitle(
            'Pricing & Discount',
            subtitle: 'Selling price & promotional offer',
            icon: Icons.sell_rounded,
            iconColor: _ProductFormTheme.violet,
            iconBg: _ProductFormTheme.violetSoft,
            trailing: hasVariants
                ? _buildStatusPill(
                    'Variant Priced',
                    textColor: _ProductFormTheme.teal,
                    bgColor: _ProductFormTheme.tealSoft,
                  )
                : (_addDiscount && discPct > 0
                    ? _buildStatusPill(
                        '${discPct.toStringAsFixed(discPct % 1 == 0 ? 0 : 1)}% OFF',
                        textColor: _ProductFormTheme.emerald,
                        bgColor: _ProductFormTheme.emeraldSoft,
                      )
                    : null),
          ),
          const SizedBox(height: 14),

          // Price Field
          _buildFieldLabel('Price ($currency)', required: true),
          const SizedBox(height: 6),
          _buildNeumorphicInputField(
            controller: _priceController,
            enabled: !hasVariants,
            hintText: hasVariants ? '0 (Managed by variants)' : '100',
            prefixLabel: currency,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          if (hasVariants) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: _ProductFormTheme.tealSoft,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: _ProductFormTheme.teal.withValues(alpha: 0.22),
                ),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: _ProductFormTheme.teal,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Base price is locked to 0 because variant prices are active.',
                      style: TextStyle(
                        color: _ProductFormTheme.teal,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),

          // Discount Switch Container
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _addDiscount
                  ? _ProductFormTheme.cobaltSoft.withValues(alpha: 0.6)
                  : _ProductFormTheme.sunkenSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _addDiscount
                    ? _ProductFormTheme.cobaltBorder
                    : _ProductFormTheme.cardBorder,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: _ProductFormTheme.emeraldSoft,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Icon(
                    Icons.local_offer_outlined,
                    size: 17,
                    color: _ProductFormTheme.emerald,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Add Discount',
                        style: TextStyle(
                          color: _ProductFormTheme.ink,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Enter discount % or final sale price',
                        style: TextStyle(
                          color: _ProductFormTheme.inkSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: _addDiscount,
                  activeTrackColor: _ProductFormTheme.cobalt,
                  activeThumbColor: Colors.white,
                  inactiveTrackColor: const Color(0xFFD5E1F0),
                  onChanged: (val) => setState(() => _addDiscount = val),
                ),
              ],
            ),
          ),

          if (_addDiscount) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildFieldLabel('Discount (%)'),
                      const SizedBox(height: 6),
                      _buildNeumorphicInputField(
                        controller: _discountController,
                        hintText: 'e.g. 15',
                        prefixIcon: Icons.percent_rounded,
                        prefixColor: _ProductFormTheme.cobalt,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildFieldLabel('Sale Price'),
                      const SizedBox(height: 6),
                      _buildNeumorphicInputField(
                        controller: _salePriceController,
                        hintText: 'Sale Price',
                        prefixLabel: currency,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: _onSalePriceChanged,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (showSavings) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _ProductFormTheme.emeraldSoft,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: _ProductFormTheme.emeraldBorder,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 16,
                      color: _ProductFormTheme.emerald,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Customer pays $currency${salePrice.toStringAsFixed(salePrice % 1 == 0 ? 0 : 2)} (Save $currency${(basePrice - salePrice).clamp(0, basePrice).toStringAsFixed((basePrice - salePrice) % 1 == 0 ? 0 : 2)})',
                        style: const TextStyle(
                          color: _ProductFormTheme.emerald,
                          fontSize: 11.8,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  // 4. Images Gallery Card
  Widget _buildImagesCard() {
    return _buildNeumorphicCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionTitle(
            'Images (${_selectedImages.length})',
            subtitle: 'Add dish photos (first image is cover)',
            icon: Icons.collections_rounded,
            iconColor: _ProductFormTheme.amber,
            iconBg: _ProductFormTheme.amberSoft,
            trailing: _selectedImages.isNotEmpty
                ? InkWell(
                    onTap: _pickImagesFromGallery,
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            _ProductFormTheme.cobaltStart,
                            _ProductFormTheme.cobaltEnd,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x280A66FF),
                            blurRadius: 6,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.add_rounded,
                            color: Colors.white,
                            size: 14,
                          ),
                          SizedBox(width: 3),
                          Text(
                            'Add',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : _buildStatusPill('Optional'),
          ),
          const SizedBox(height: 12),

          if (_isImageLoading) ...[
            Container(
              height: 132,
              width: double.infinity,
              decoration: BoxDecoration(
                color: _ProductFormTheme.sunkenSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _ProductFormTheme.cardBorder,
                  width: 1.2,
                ),
              ),
              child: const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: _ProductFormTheme.cobalt,
                  ),
                ),
              ),
            ),
          ] else if (_selectedImages.isNotEmpty) ...[
            // Main Preview Box
            Builder(
              builder: (context) {
                final safeIndex =
                    _activeImagePreviewIndex < _selectedImages.length
                        ? _activeImagePreviewIndex
                        : 0;
                final activeItem = _selectedImages[safeIndex];
                final bool isCover = safeIndex == 0;

                return RepaintBoundary(
                  child: Stack(
                    children: [
                      Container(
                        height: 170,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: _ProductFormTheme.sunkenSurface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: _ProductFormTheme.cardBorder,
                            width: 1.2,
                          ),
                          boxShadow: _ProductFormTheme.controlShadows,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(15),
                          child: _buildProductImageItem(
                            activeItem,
                            isThumbnail: false,
                          ),
                        ),
                      ),
                      Positioned(
                        top: 8,
                        left: 8,
                        right: 8,
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: isCover
                                  ? _ProductFormTheme.emerald
                                  : const Color(0xCC0D172A),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    isCover
                                        ? 'PRIMARY COVER'
                                        : 'Image ${safeIndex + 1} of ${_selectedImages.length}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                ),
                                if (activeItem.isUploading) ...[
                                  const SizedBox(width: 6),
                                  const Text(
                                    '• Uploading...',
                                    style: TextStyle(
                                      color: Color(0xFFFDE047),
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ] else if (activeItem.error != null) ...[
                                  const SizedBox(width: 6),
                                  GestureDetector(
                                    onTap: () {
                                      activeItem.uploadFuture =
                                          _startBackgroundUpload(activeItem);
                                      setState(() {});
                                    },
                                    child: const Text(
                                      '• Tap to Retry',
                                      style: TextStyle(
                                        color: Color(0xFFFCA5A5),
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ] else if (activeItem.remoteUrl != null &&
                                    activeItem.remoteUrl!.isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  const Text(
                                    '• Ready',
                                    style: TextStyle(
                                      color: Color(0xFFD1FAE5),
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

            const SizedBox(height: 10),

            // Thumbnail Strip
            RepaintBoundary(
              child: SizedBox(
                height: 66,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  itemCount: _selectedImages.length + 1,
                  separatorBuilder: (context, index) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    if (index == _selectedImages.length) {
                      return InkWell(
                        onTap: _pickImagesFromGallery,
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: _ProductFormTheme.cobaltSoft,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _ProductFormTheme.cobaltBorder,
                              width: 1.2,
                            ),
                          ),
                          child: const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.add_photo_alternate_rounded,
                                color: _ProductFormTheme.cobalt,
                                size: 20,
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Add',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: _ProductFormTheme.cobalt,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    final item = _selectedImages[index];
                    final isSelected = index == _activeImagePreviewIndex;
                    final isCover = index == 0;

                    return RepaintBoundary(
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          GestureDetector(
                            onTap: () =>
                                setState(() => _activeImagePreviewIndex = index),
                            child: Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSelected
                                      ? _ProductFormTheme.cobalt
                                      : _ProductFormTheme.cardBorder,
                                  width: isSelected ? 2 : 1.2,
                                ),
                                boxShadow: isSelected
                                    ? const [
                                        BoxShadow(
                                          color: Color(0x300A66FF),
                                          blurRadius: 6,
                                          offset: Offset(0, 2),
                                        ),
                                      ]
                                    : null,
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: _buildProductImageItem(
                                  item,
                                  isThumbnail: true,
                                ),
                              ),
                            ),
                          ),
                          if (isCover)
                            Positioned(
                              top: 3,
                              left: 3,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: _ProductFormTheme.emerald,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  'Cover',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 7.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          if (!item.isUploading &&
                              item.remoteUrl != null &&
                              item.remoteUrl!.isNotEmpty)
                            Positioned(
                              top: 3,
                              right: 3,
                              child: Container(
                                padding: const EdgeInsets.all(2),
                                decoration: const BoxDecoration(
                                  color: _ProductFormTheme.emerald,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.check,
                                  color: Colors.white,
                                  size: 8.5,
                                ),
                              ),
                            ),
                          Positioned(
                            bottom: 3,
                            right: 3,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!isCover)
                                  GestureDetector(
                                    onTap: () {
                                      setState(() {
                                        final selected =
                                            _selectedImages.removeAt(index);
                                        _selectedImages.insert(0, selected);
                                        _activeImagePreviewIndex = 0;
                                      });
                                      _showSuccessSnackBar(
                                        'Set as primary cover image!',
                                      );
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.all(2),
                                      margin: const EdgeInsets.only(right: 3),
                                      decoration: BoxDecoration(
                                        color: const Color(0xCC0D172A),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.star,
                                        color: Colors.amber,
                                        size: 10.5,
                                      ),
                                    ),
                                  ),
                                GestureDetector(
                                  onTap: () {
                                    setState(() {
                                      _selectedImages.removeAt(index);
                                      if (_activeImagePreviewIndex >=
                                          _selectedImages.length) {
                                        _activeImagePreviewIndex =
                                            _selectedImages.isNotEmpty
                                                ? _selectedImages.length - 1
                                                : 0;
                                      }
                                    });
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      color: _ProductFormTheme.rose
                                          .withValues(alpha: 0.9),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.close,
                                      color: Colors.white,
                                      size: 10.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ] else ...[
            // Empty Upload Card
            InkWell(
              onTap: _pickImagesFromGallery,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                decoration: BoxDecoration(
                  color: _ProductFormTheme.sunkenSurface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _ProductFormTheme.cobaltBorder,
                    width: 1.2,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: _ProductFormTheme.cobaltSoft,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Icon(
                        Icons.add_photo_alternate_outlined,
                        color: _ProductFormTheme.cobalt,
                        size: 24,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Upload Product Images',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: _ProductFormTheme.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'JPG, PNG, WEBP • Tap to select photos',
                      style: TextStyle(
                        fontSize: 11,
                        color: _ProductFormTheme.inkSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // 5. Video Card (Optional)
  Widget _buildVideoCard() {
    final bool hasVideo =
        (_selectedVideoBytes != null && _selectedVideoBytes!.isNotEmpty) ||
            (_selectedVideoPath != null && _selectedVideoPath!.isNotEmpty) ||
            (_remoteVideoUrl != null && _remoteVideoUrl!.trim().isNotEmpty);

    return _buildNeumorphicCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionTitle(
            'Product Video',
            subtitle: 'Attach dish reel or YouTube URL',
            icon: Icons.smart_display_rounded,
            iconColor: _ProductFormTheme.rose,
            iconBg: _ProductFormTheme.roseSoft,
            trailing: hasVideo
                ? _buildStatusPill(
                    'Attached',
                    textColor: _ProductFormTheme.emerald,
                    bgColor: _ProductFormTheme.emeraldSoft,
                  )
                : _buildStatusPill('Optional'),
          ),
          const SizedBox(height: 12),

          if (_isVideoLoading) ...[
            Container(
              height: 100,
              width: double.infinity,
              decoration: BoxDecoration(
                color: _ProductFormTheme.sunkenSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _ProductFormTheme.cardBorder,
                  width: 1.2,
                ),
              ),
              child: const Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: _ProductFormTheme.cobalt,
                  ),
                ),
              ),
            ),
          ] else if (hasVideo) ...[
            if (_previewVideoController != null && _isVideoInitialized) ...[
              _ProductVideoPlayerPreview(
                controller: _previewVideoController!,
                initialMuted: _isVideoMuted,
                onMuteChanged: (muted) {
                  _isVideoMuted = muted;
                },
              ),
            ] else ...[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                decoration: BoxDecoration(
                  color: _ProductFormTheme.sunkenSurface,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: _ProductFormTheme.cardBorder,
                    width: 1.2,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.videocam_rounded,
                      size: 18,
                      color: _ProductFormTheme.cobalt,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _selectedVideoFileName ??
                            _remoteVideoUrl ??
                            'Video Attached',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: _ProductFormTheme.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                InkWell(
                  onTap: _pickVideo,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: _ProductFormTheme.cobaltSoft,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _ProductFormTheme.cobaltBorder,
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.swap_horiz_rounded,
                          color: _ProductFormTheme.cobalt,
                          size: 15,
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Change',
                          style: TextStyle(
                            color: _ProductFormTheme.cobalt,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: _removeVideo,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: _ProductFormTheme.roseSoft,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _ProductFormTheme.rose.withValues(alpha: 0.25),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.delete_outline_rounded,
                          color: _ProductFormTheme.rose,
                          size: 15,
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Remove',
                          style: TextStyle(
                            color: _ProductFormTheme.rose,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: _buildNeumorphicInputField(
                    controller: _videoUrlController,
                    hintText: 'YouTube or Video link',
                    prefixIcon: Icons.link_rounded,
                    prefixColor: _ProductFormTheme.cobalt,
                    onChanged: (val) {},
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () {
                    final url = _videoUrlController.text.trim();
                    if (url.isNotEmpty) {
                      _remoteVideoUrl = url;
                      _initPreviewVideo(url, isFile: false);
                    }
                  },
                  borderRadius: BorderRadius.circular(13),
                  child: Container(
                    height: 46,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [
                          _ProductFormTheme.cobaltStart,
                          _ProductFormTheme.cobaltEnd,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(13),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x300A66FF),
                          blurRadius: 8,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Text(
                      'Link',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: _pickVideo,
                  borderRadius: BorderRadius.circular(13),
                  child: Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: _ProductFormTheme.cobaltSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: _ProductFormTheme.cobaltBorder,
                        width: 1.2,
                      ),
                    ),
                    child: const Icon(
                      Icons.file_upload_outlined,
                      color: _ProductFormTheme.cobalt,
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // 6. Variants Accordion Card
  Widget _buildVariantsAccordion() {
    final currency = db.restaurant?.currencySymbol ?? '₹';

    return _buildAccordionCard(
      title: 'Variants',
      subtitle: 'Add sizes, portions or combo pricing',
      icon: Icons.layers_rounded,
      iconColor: _ProductFormTheme.violet,
      iconBg: _ProductFormTheme.violetSoft,
      badgeLabel: _variants.isEmpty
          ? 'Optional'
          : '${_variants.length} ${_variants.length == 1 ? 'Variant' : 'Variants'}',
      badgeColor: _variants.isEmpty
          ? _ProductFormTheme.inkSecondary
          : _ProductFormTheme.cobalt,
      badgeBg: _variants.isEmpty
          ? _ProductFormTheme.disabledSurface
          : _ProductFormTheme.cobaltSoft,
      isExpanded: _isVariantsExpanded,
      onToggle: () => setState(() => _isVariantsExpanded = !_isVariantsExpanded),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Variant Options',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _ProductFormTheme.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _addVariantDialog,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [
                        _ProductFormTheme.cobaltStart,
                        _ProductFormTheme.cobaltEnd,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x280A66FF),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, color: Colors.white, size: 15),
                      SizedBox(width: 4),
                      Text(
                        'Add Variant',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_variants.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: _ProductFormTheme.sunkenSurface,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: _ProductFormTheme.cardBorder),
              ),
              child: const Text(
                'No variants added yet. Add options such as Half, Full, or Regular.',
                style: TextStyle(
                  color: _ProductFormTheme.inkSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            )
          else
            Column(
              children: _variants.asMap().entries.map((entry) {
                final idx = entry.key;
                final v = entry.value;
                final effectivePrice = v.hasDiscount && v.discountPercent > 0
                    ? v.price * (1 - v.discountPercent / 100)
                    : v.price;

                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: _ProductFormTheme.sunkenSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _ProductFormTheme.cardBorder,
                      width: 1.1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              v.name,
                              style: const TextStyle(
                                color: _ProductFormTheme.ink,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            if (v.hasDiscount && v.discountPercent > 0) ...[
                              const SizedBox(height: 2),
                              Text(
                                '${v.discountPercent.toStringAsFixed(v.discountPercent % 1 == 0 ? 0 : 1)}% OFF',
                                style: const TextStyle(
                                  color: _ProductFormTheme.emerald,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '$currency${effectivePrice.toStringAsFixed(effectivePrice % 1 == 0 ? 0 : 2)}',
                            style: const TextStyle(
                              color: _ProductFormTheme.cobalt,
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                            ),
                          ),
                          if (v.hasDiscount && v.discountPercent > 0)
                            Text(
                              '$currency${v.price.toStringAsFixed(v.price % 1 == 0 ? 0 : 2)}',
                              style: const TextStyle(
                                color: _ProductFormTheme.inkMuted,
                                fontSize: 10.5,
                                decoration: TextDecoration.lineThrough,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(width: 10),
                      InkWell(
                        onTap: () => _addVariantDialog(
                          existing: v,
                          editIndex: idx,
                        ),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: _ProductFormTheme.cobaltSoft,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.edit_outlined,
                            color: _ProductFormTheme.cobalt,
                            size: 16,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () {
                          setState(() {
                            _variants.removeAt(idx);
                            if (_variants.isEmpty && widget.editItem != null) {
                              _priceController.text =
                                  widget.editItem!.price.toStringAsFixed(0);
                            }
                          });
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: _ProductFormTheme.roseSoft,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.delete_outline_rounded,
                            color: _ProductFormTheme.rose,
                            size: 16,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  // 7. GST Accordion Card
  Widget _buildGstAccordion() {
    final bool isNonGst = db.restaurant?.billingType == 'Non-GST';
    final effectiveGst = _selectedGstPercent ??
        (isNonGst ? 0.0 : (db.restaurant?.taxRate ?? 5.0));
    final gstText =
        '${effectiveGst % 1 == 0 ? effectiveGst.toStringAsFixed(0) : effectiveGst}% GST';

    return _buildAccordionCard(
      title: 'GST Tax',
      subtitle: 'Tax slab applied on itemized customer bills',
      icon: Icons.receipt_long_rounded,
      iconColor: _ProductFormTheme.teal,
      iconBg: _ProductFormTheme.tealSoft,
      badgeLabel: gstText,
      badgeColor: _ProductFormTheme.teal,
      badgeBg: _ProductFormTheme.tealSoft,
      isExpanded: _isGstExpanded,
      onToggle: () => setState(() => _isGstExpanded = !_isGstExpanded),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [0.0, 5.0, 12.0, 18.0, 28.0].map((rate) {
                final isSel = _selectedGstPercent == rate ||
                    (_selectedGstPercent == null &&
                        rate ==
                            (isNonGst
                                ? 0.0
                                : (db.restaurant?.taxRate ?? 5.0)));
                final label =
                    '${rate % 1 == 0 ? rate.toStringAsFixed(0) : rate}% GST';

                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(
                    onTap: () => setState(() => _selectedGstPercent = rate),
                    borderRadius: BorderRadius.circular(14),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        gradient: isSel
                            ? const LinearGradient(
                                colors: [
                                  _ProductFormTheme.cobaltStart,
                                  _ProductFormTheme.cobaltEnd,
                                ],
                              )
                            : null,
                        color: isSel ? null : _ProductFormTheme.sunkenSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isSel
                              ? _ProductFormTheme.cobaltEnd
                              : _ProductFormTheme.cardBorder,
                          width: 1.2,
                        ),
                        boxShadow: isSel
                            ? const [
                                BoxShadow(
                                  color: Color(0x280A66FF),
                                  blurRadius: 8,
                                  offset: Offset(0, 3),
                                ),
                              ]
                            : _ProductFormTheme.controlShadows,
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          color: isSel ? Colors.white : _ProductFormTheme.ink,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              color: _ProductFormTheme.cobaltSoft.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: _ProductFormTheme.cobaltBorder.withValues(alpha: 0.6),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.calculate_outlined,
                  size: 16,
                  color: _ProductFormTheme.cobalt,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    effectiveGst == 0
                        ? 'Tax-exempt item ($gstText applied)'
                        : 'Applies ${(effectiveGst / 2).toStringAsFixed(effectiveGst % 2 == 0 ? 0 : 1)}% CGST + ${(effectiveGst / 2).toStringAsFixed(effectiveGst % 2 == 0 ? 0 : 1)}% SGST on tax bills',
                    style: const TextStyle(
                      color: _ProductFormTheme.ink,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 8. Inventory Accordion Card
  Widget _buildInventoryAccordion() {
    return _buildAccordionCard(
      title: 'Inventory Stock',
      subtitle: 'Track live available portion count',
      icon: Icons.inventory_2_rounded,
      iconColor: _ProductFormTheme.mint,
      iconBg: _ProductFormTheme.mintSoft,
      badgeLabel: _trackInventory ? 'Tracked' : 'Optional',
      badgeColor: _trackInventory
          ? _ProductFormTheme.emerald
          : _ProductFormTheme.inkSecondary,
      badgeBg: _trackInventory
          ? _ProductFormTheme.emeraldSoft
          : _ProductFormTheme.disabledSurface,
      isExpanded: _isInventoryExpanded,
      onToggle: () =>
          setState(() => _isInventoryExpanded = !_isInventoryExpanded),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _trackInventory
                  ? _ProductFormTheme.emeraldSoft.withValues(alpha: 0.55)
                  : _ProductFormTheme.sunkenSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _trackInventory
                    ? _ProductFormTheme.emeraldBorder
                    : _ProductFormTheme.cardBorder,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: _ProductFormTheme.mintSoft,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Icon(
                    Icons.track_changes_rounded,
                    size: 17,
                    color: _ProductFormTheme.mint,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Track Stock Inventory',
                        style: TextStyle(
                          color: _ProductFormTheme.ink,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Automatically deduct quantity on each order',
                        style: TextStyle(
                          color: _ProductFormTheme.inkSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: _trackInventory,
                  activeTrackColor: _ProductFormTheme.cobalt,
                  activeThumbColor: Colors.white,
                  inactiveTrackColor: const Color(0xFFD5E1F0),
                  onChanged: (val) => setState(() => _trackInventory = val),
                ),
              ],
            ),
          ),
          if (_trackInventory) ...[
            const SizedBox(height: 12),
            _buildFieldLabel('Initial Stock Quantity'),
            const SizedBox(height: 6),
            _buildNeumorphicInputField(
              controller: _stockController,
              hintText: '50',
              prefixIcon: Icons.numbers_rounded,
              prefixColor: _ProductFormTheme.mint,
              keyboardType: TextInputType.number,
            ),
          ],
        ],
      ),
    );
  }

  // --- Shared Light-Porcelain Expandable Card ---
  Widget _buildAccordionCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required String badgeLabel,
    required Color badgeColor,
    required Color badgeBg,
    required bool isExpanded,
    required VoidCallback onToggle,
    required Widget child,
  }) {
    return _buildNeumorphicCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onToggle,
            borderRadius: isExpanded
                ? const BorderRadius.vertical(top: Radius.circular(20))
                : BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: iconBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: iconColor.withValues(alpha: 0.18),
                      ),
                    ),
                    child: Icon(icon, size: 18, color: iconColor),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: _ProductFormTheme.ink,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 1.5),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            fontSize: 11.2,
                            fontWeight: FontWeight.w500,
                            color: _ProductFormTheme.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _buildStatusPill(
                    badgeLabel,
                    textColor: badgeColor,
                    bgColor: badgeBg,
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: isExpanded
                          ? _ProductFormTheme.cobaltSoft
                          : _ProductFormTheme.sunkenSurface,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isExpanded
                            ? _ProductFormTheme.cobaltBorder
                            : _ProductFormTheme.cardBorder,
                      ),
                    ),
                    child: Icon(
                      isExpanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: isExpanded
                          ? _ProductFormTheme.cobalt
                          : _ProductFormTheme.inkSecondary,
                      size: 18,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (isExpanded) ...[
            const Divider(
              height: 1,
              thickness: 1,
              color: _ProductFormTheme.divider,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: child,
            ),
          ],
        ],
      ),
    );
  }
}

class _ProductVideoPlayerPreview extends StatefulWidget {
  final VideoPlayerController controller;
  final bool initialMuted;
  final ValueChanged<bool>? onMuteChanged;

  const _ProductVideoPlayerPreview({
    required this.controller,
    required this.initialMuted,
    this.onMuteChanged,
  });

  @override
  State<_ProductVideoPlayerPreview> createState() => _ProductVideoPlayerPreviewState();
}

class _ProductVideoPlayerPreviewState extends State<_ProductVideoPlayerPreview> {
  late bool _isMuted;

  @override
  void initState() {
    super.initState();
    _isMuted = widget.initialMuted;
    widget.controller.addListener(_onControllerTick);
  }

  @override
  void didUpdateWidget(covariant _ProductVideoPlayerPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerTick);
      widget.controller.addListener(_onControllerTick);
    }
    if (oldWidget.initialMuted != widget.initialMuted) {
      _isMuted = widget.initialMuted;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerTick);
    super.dispose();
  }

  void _onControllerTick() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final isPlaying = controller.value.isPlaying;
    final width = controller.value.size.width > 0 ? controller.value.size.width : 300.0;
    final height = controller.value.size.height > 0 ? controller.value.size.height : 200.0;

    return RepaintBoundary(
      child: Stack(
        children: [
          Container(
            height: 140,
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(16),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: width,
                  height: height,
                  child: VideoPlayer(controller),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 6,
            left: 6,
            right: 6,
            child: Row(
              children: [
                InkWell(
                  onTap: () {
                    if (isPlaying) {
                      controller.pause();
                    } else {
                      controller.play();
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 16,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                InkWell(
                  onTap: () {
                    setState(() {
                      _isMuted = !_isMuted;
                      controller.setVolume(_isMuted ? 0.0 : 1.0);
                    });
                    widget.onMuteChanged?.call(_isMuted);
                  },
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                      color: Colors.white,
                      size: 16,
                    ),
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: () {
                    controller.seekTo(Duration.zero);
                    controller.play();
                  },
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.replay_rounded, color: Colors.white, size: 16),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductHeaderWavePainter extends CustomPainter {
  final double waveFlatEndX;
  final double waveTopEndX;

  const _ProductHeaderWavePainter({
    required this.waveFlatEndX,
    required this.waveTopEndX,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final flatY = size.height;
    final flatEnd = waveFlatEndX.clamp(80.0, size.width);
    final topEnd = waveTopEndX.clamp(flatEnd + 24, size.width);

    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(topEnd, 0)
      ..cubicTo(
        topEnd - 18,
        flatY * 0.34,
        flatEnd + 26,
        flatY,
        flatEnd,
        flatY,
      )
      ..lineTo(0, flatY)
      ..close();

    final fillPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          _ProductFormTheme.headerWaveTop,
          _ProductFormTheme.headerWaveBottom,
        ],
      ).createShader(Rect.fromLTWH(0, 0, topEnd, flatY));

    canvas.drawPath(path, fillPaint);
  }

  @override
  bool shouldRepaint(covariant _ProductHeaderWavePainter oldDelegate) {
    return oldDelegate.waveFlatEndX != waveFlatEndX ||
        oldDelegate.waveTopEndX != waveTopEndX;
  }
}

