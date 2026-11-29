const storageService = require('../utils/storageService');
const ApiResponse = require('../utils/ApiResponse');
const ApiError = require('../utils/ApiError');

class UploadController {
  _resolveImageFolder(folder, businessId) {
    const requested = folder || 'products';
    const allowedFolders = ['products', 'categories', 'profiles', 'outlets', 'receipts', 'whatsapp', 'chat'];
    if (requested === 'campaigns' && !businessId) throw ApiError.unauthorized();
    return requested === 'campaigns'
      ? `campaigns/${businessId}`
      : (allowedFolders.includes(requested) ? requested : 'products');
  }

  _normalizeMediaUrl(req, mediaUrl) {
    if (mediaUrl && mediaUrl.startsWith('/')) {
      const host = req.get('host');
      const proto = (req.headers['x-forwarded-proto'] || req.protocol || 'http').split(',')[0].trim();
      return `${proto}://${host}${mediaUrl}`;
    }
    return mediaUrl;
  }

  async uploadImage(req, res, next) {
    try {
      if (!req.file) {
        throw ApiError.badRequest('Please upload an image file');
      }

      const targetFolder = this._resolveImageFolder(req.query.folder, req.businessId);

      const rawUrl = await storageService.uploadImage(
        req.file.buffer,
        req.file.originalname,
        req.file.mimetype,
        targetFolder
      );
      const imageUrl = this._normalizeMediaUrl(req, rawUrl);

      return ApiResponse.success(
        res,
        { imageUrl, folder: targetFolder, fileName: req.file.originalname },
        'Image uploaded successfully',
        201
      );
    } catch (error) {
      next(error);
    }
  }

  async uploadImages(req, res, next) {
    try {
      const files = Array.isArray(req.files) ? req.files : [];
      if (files.length === 0) {
        throw ApiError.badRequest('Please upload at least one image file');
      }

      const targetFolder = this._resolveImageFolder(req.query.folder, req.businessId);
      const uploadedUrls = await Promise.all(
        files.map(async (file) => {
          const rawUrl = await storageService.uploadImage(
            file.buffer,
            file.originalname,
            file.mimetype,
            targetFolder
          );
          return this._normalizeMediaUrl(req, rawUrl);
        })
      );

      return ApiResponse.success(
        res,
        { imageUrls: uploadedUrls, urls: uploadedUrls, folder: targetFolder },
        'Images uploaded successfully',
        201
      );
    } catch (error) {
      next(error);
    }
  }

  async uploadVideo(req, res, next) {
    try {
      if (!req.file) {
        throw ApiError.badRequest('Please upload a video file');
      }

      const folder = req.query.folder || 'products/videos';
      let videoUrl = await storageService.uploadMedia(
        req.file.buffer,
        req.file.originalname,
        req.file.mimetype,
        folder
      );

      if (videoUrl && videoUrl.startsWith('/')) {
        const host = req.get('host');
        const proto = (req.headers['x-forwarded-proto'] || req.protocol || 'http').split(',')[0].trim();
        videoUrl = `${proto}://${host}${videoUrl}`;
      }

      return ApiResponse.success(
        res,
        { videoUrl, folder, fileName: req.file.originalname },
        'Video uploaded successfully',
        201
      );
    } catch (error) {
      next(error);
    }
  }

  async uploadAudio(req, res, next) {
    try {
      if (!req.file) {
        throw ApiError.badRequest('Please upload an audio file (MP3, WAV, M4A, AAC, OGG)');
      }

      const folder = req.query.folder || 'ringtones';
      let audioUrl = await storageService.uploadMedia(
        req.file.buffer,
        req.file.originalname,
        req.file.mimetype,
        folder
      );

      if (audioUrl && audioUrl.startsWith('/')) {
        const host = req.get('host');
        const proto = (req.headers['x-forwarded-proto'] || req.protocol || 'http').split(',')[0].trim();
        audioUrl = `${proto}://${host}${audioUrl}`;
      }

      return ApiResponse.success(
        res,
        { audioUrl, folder, fileName: req.file.originalname },
        'Audio uploaded successfully',
        201
      );
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new UploadController();
