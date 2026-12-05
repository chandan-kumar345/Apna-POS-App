const Business = require('../models/Business');
const User = require('../models/User');
const ProfileHistory = require('../models/ProfileHistory');
const tableService = require('../services/tableService');
const deliveryService = require('../services/deliveryService');
const paymentSettingsService = require('../services/paymentSettingsService');
const ApiResponse = require('../utils/ApiResponse');
const ApiError = require('../utils/ApiError');

class ProfileController {
  async getProfile(req, res, next) {
    try {
      const business = await Business.findById(req.businessId);
      const access = await require('../services/entitlementService').status(req.businessId, req.user._id);
      return ApiResponse.success(
        res,
        {
          user: { ...req.user.toObject(), subscription: access },
          business: business ? { ...business.toObject(), subscription: access,
            orderSettings: { ...business.toObject().orderSettings, enableChotuVoice: access.chotuAiAccess && business.orderSettings.enableChotuVoice === true } } : null,
        },
        'Profile retrieved'
      );
    } catch (error) {
      next(error);
    }
  }

  /**
   * Update Business Profile (Name, Company Name, Profile Logo, Phone)
   * and record an audit history in backend and database.
   */
  async updateProfile(req, res, next) {
    try {
      const {
        name,
        companyName,
        profileLogo,
        profileImage,
        phone,
        tagline,
        address,
        changeReason,
      } = req.body;

      let business = await Business.findOne({ ownerId: req.user._id });
      if (!business) {
        business = new Business({
          ownerId: req.user._id,
          profile: {},
        });
      }

      const prevLogo = business.profile?.profileImage || '';
      const prevName = business.profile?.name || '';
      const prevCompanyName = business.profile?.companyName || '';
      const prevPhone = business.profile?.phone || req.user.phone || '';
      const prevTagline = business.profile?.tagline || '';
      const prevAddress = business.address?.addressLine || '';

      const effectiveLogo = profileLogo !== undefined ? profileLogo : profileImage;
      const newLogo = effectiveLogo !== undefined ? effectiveLogo.trim() : prevLogo;
      const newName = name !== undefined ? name.trim() : prevName;
      const newCompanyName = companyName !== undefined ? companyName.trim() : prevCompanyName;
      const newPhone = phone !== undefined ? phone.trim() : prevPhone;
      const newTagline = tagline !== undefined ? String(tagline).trim() : prevTagline;
      const newAddress = address !== undefined ? String(address).trim() : prevAddress;

      const changedFields = [];
      if (effectiveLogo !== undefined && newLogo !== prevLogo) changedFields.push('profileLogo');
      if (name !== undefined && newName !== prevName) changedFields.push('name');
      if (companyName !== undefined && newCompanyName !== prevCompanyName) changedFields.push('companyName');
      if (phone !== undefined && newPhone !== prevPhone) changedFields.push('phone');
      if (tagline !== undefined && newTagline !== prevTagline) changedFields.push('tagline');
      if (address !== undefined && newAddress !== prevAddress) changedFields.push('address');

      let historyEntry = null;

      if (changedFields.length > 0) {
        const historyData = {
          businessId: business._id,
          ownerId: req.user._id,
          updatedBy: req.user._id,
          previousProfile: {
            name: prevName,
            companyName: prevCompanyName,
            profileLogo: prevLogo,
            phone: prevPhone,
            tagline: prevTagline,
            address: prevAddress,
          },
          updatedProfile: {
            name: newName,
            companyName: newCompanyName,
            profileLogo: newLogo,
            phone: newPhone,
            tagline: newTagline,
            address: newAddress,
          },
          changedFields,
          changeReason: changeReason || 'Profile edited from Business Settings Hub',
          ipAddress: req.ip || req.headers['x-forwarded-for'] || '',
          updatedAt: new Date(),
        };

        // 1. Persist to ProfileHistory collection
        historyEntry = await ProfileHistory.create(historyData);

        // 2. Also keep recent audit history in embedded business.profileHistory array
        if (!business.profileHistory) {
          business.profileHistory = [];
        }
        business.profileHistory.unshift(historyData);
        if (business.profileHistory.length > 50) {
          business.profileHistory = business.profileHistory.slice(0, 50);
        }
      }

      // Update business profile fields
      business.profile = business.profile || {};
      if (effectiveLogo !== undefined) business.profile.profileImage = newLogo;
      if (name !== undefined) business.profile.name = newName;
      if (companyName !== undefined) business.profile.companyName = newCompanyName;
      if (phone !== undefined) business.profile.phone = newPhone;
      if (tagline !== undefined) business.profile.tagline = newTagline;
      if (address !== undefined) {
        business.address = business.address || {};
        business.address.addressLine = newAddress;
      }

      await business.save();

      // Keep user name and phone in sync if provided
      const userUpdates = {};
      if (req.body.ownerName && req.body.ownerName.trim()) {
        userUpdates.name = req.body.ownerName.trim();
      }
      if (phone !== undefined && newPhone) {
        userUpdates.phone = newPhone;
      }
      if (Object.keys(userUpdates).length > 0 && req.user._id) {
        await User.findByIdAndUpdate(req.user._id, userUpdates);
      }

      return ApiResponse.success(
        res,
        {
          business,
          historyEntry,
          changedFields,
        },
        'Business profile updated and audit history recorded successfully'
      );
    } catch (error) {
      next(error);
    }
  }

  /**
   * Retrieve audit history of business profile updates
   */
  async getProfileHistory(req, res, next) {
    try {
      const business = await Business.findOne({ ownerId: req.user._id });
      if (!business) {
        return ApiResponse.success(res, { history: [] }, 'No profile history found');
      }

      let history = await ProfileHistory.find({ businessId: business._id })
        .sort({ createdAt: -1 })
        .limit(100)
        .populate('updatedBy', 'email phone role')
        .lean();

      if (!history || history.length === 0) {
        history = (business.profileHistory || []).map((h) => ({
          ...h,
          id: h._id,
        }));
      }

      return ApiResponse.success(
        res,
        {
          businessId: business._id,
          total: history.length,
          history,
        },
        'Profile update history fetched successfully'
      );
    } catch (error) {
      next(error);
    }
  }

  async updatePosSettings(req, res, next) {
    try {
      const { posViewMode, enableChotuVoice } = req.body;
      const updateData = {};

      if (posViewMode !== undefined) {
        if (!['with_image', 'without_image'].includes(posViewMode)) {
          throw ApiError.badRequest("posViewMode must be either 'with_image' or 'without_image'");
        }
        updateData['orderSettings.posViewMode'] = posViewMode;
      }

      if (typeof enableChotuVoice === 'boolean') {
        updateData['orderSettings.enableChotuVoice'] = enableChotuVoice;
      }

      const business = await Business.findOneAndUpdate(
        { ownerId: req.user._id },
        { $set: updateData },
        { new: true, upsert: true }
      );

      return ApiResponse.success(res, { business }, 'POS settings updated successfully');
    } catch (error) {
      next(error);
    }
  }

  async updateSettings(req, res, next) {
    try {
      let business = await Business.findOne({ ownerId: req.user._id });
      if (!business) {
        business = new Business({
          ownerId: req.user._id,
          profile: {},
        });
      }

      const prevLogo = business.profile?.profileImage || '';
      const prevName = business.profile?.name || '';
      const prevCompanyName = business.profile?.companyName || '';
      const prevPhone = business.profile?.phone || '';

      const allowedUpdates = {};
      const changedFields = [];

      if (req.body.name !== undefined && req.body.name.trim() !== prevName) {
        allowedUpdates['profile.name'] = req.body.name.trim();
        changedFields.push('name');
      }
      if (req.body.companyName !== undefined && req.body.companyName.trim() !== prevCompanyName) {
        allowedUpdates['profile.companyName'] = req.body.companyName.trim();
        changedFields.push('companyName');
      }
      const logoInput = req.body.profileLogo || req.body.profileImage || req.body.logoUrl;
      if (logoInput !== undefined && logoInput.trim() !== prevLogo) {
        allowedUpdates['profile.profileImage'] = logoInput.trim();
        changedFields.push('profileLogo');
      }
      if (req.body.phone !== undefined && req.body.phone.trim() !== prevPhone) {
        allowedUpdates['profile.phone'] = req.body.phone.trim();
        changedFields.push('phone');
      }
      if (req.body.tagline !== undefined) allowedUpdates['profile.tagline'] = req.body.tagline;
      if (req.body.slug !== undefined) {
        const slug = String(req.body.slug).trim().toLowerCase();
        if (!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug)) throw ApiError.badRequest('Invalid storefront slug');
        const duplicate = await Business.exists({ _id: { $ne: business._id }, 'profile.slug': slug });
        if (duplicate) throw ApiError.badRequest('This storefront URL is already in use');
        allowedUpdates['profile.slug'] = slug;
      }
      for (const field of ['openingTime', 'closingTime']) {
        if (req.body[field] !== undefined) allowedUpdates[`orderSettings.${field}`] = String(req.body[field]).slice(0, 30);
      }
      if (req.body.storefrontOnline !== undefined) {
        if (typeof req.body.storefrontOnline !== 'boolean') throw ApiError.badRequest('Invalid storefront online status');
        allowedUpdates['storefront.isOnline'] = req.body.storefrontOnline;
      }
      for (const field of ['storefrontThemeColor', 'storefrontThemeColorEnd']) {
        if (req.body[field] !== undefined) {
          const value = req.body[field];
          if (value !== null && (!Number.isInteger(value) || value < 0 || value > 0xFFFFFFFF)) throw ApiError.badRequest('Invalid storefront color');
          if (field === 'storefrontThemeColor' && value === null) throw ApiError.badRequest('Primary color is required');
          allowedUpdates[field === 'storefrontThemeColor' ? 'storefront.themeColorHex' : 'storefront.themeColorEndHex'] = value;
        }
      }
      if (req.body.storefrontBanners !== undefined) {
        if (!Array.isArray(req.body.storefrontBanners) || req.body.storefrontBanners.length > 50) throw ApiError.badRequest('Invalid storefront banners');
        allowedUpdates['storefront.banners'] = req.body.storefrontBanners.map((banner) => {
          if (!banner || typeof banner !== 'object') throw ApiError.badRequest('Invalid banner');
          return Object.fromEntries(
            [
              'id', 'tag', 'headline', 'subtitle', 'ctaText', 'imageUrl',
              'accentColorHex', 'gradientStartHex', 'gradientEndHex',
              'templateId', 'category', 'redirectType', 'redirectTarget',
              'couponCode', 'discountText', 'isActive',
              'showInOnlineStore', 'showInTableQr', 'displayOrder',
              'startDate', 'endDate',
            ]
              .filter((key) => banner[key] !== undefined)
              .map((key) => [key, banner[key]])
          );
        });
      }
      if (req.body.address !== undefined) allowedUpdates['address.addressLine'] = req.body.address;
      if (req.body.taxRate !== undefined) allowedUpdates['orderSettings.tax.percentage'] = req.body.taxRate;
      if (req.body.upiId !== undefined) allowedUpdates['orderSettings.upiId'] = req.body.upiId;
      if (req.body.paymentSettings !== undefined && typeof req.body.paymentSettings === 'object') {
        const validatedPayment = paymentSettingsService.validateAndNormalizePaymentPayload(
          req.body.paymentSettings,
          business
        );
        allowedUpdates['orderSettings.paymentSettings'] = validatedPayment.paymentSettings;
        allowedUpdates['orderSettings.paymentMethods'] = validatedPayment.legacyPaymentMethods;
        if (validatedPayment.primaryUpiId) {
          allowedUpdates['orderSettings.upiId'] = validatedPayment.primaryUpiId;
        }
      }
      if (req.body.tableCount !== undefined) {
        allowedUpdates['orderSettings.tableCount'] = Math.max(0, parseInt(req.body.tableCount, 10) || 0);
      }
      if (req.body.posViewMode) {
        if (!['with_image', 'without_image'].includes(req.body.posViewMode)) {
          throw ApiError.badRequest("posViewMode must be either 'with_image' or 'without_image'");
        }
        allowedUpdates['orderSettings.posViewMode'] = req.body.posViewMode;
      }
      if (
        req.body.deliverySettings !== undefined ||
        req.body.deliveryBaseCharge !== undefined ||
        req.body.deliveryChargePerKm !== undefined ||
        req.body.freeDeliveryEnabled !== undefined ||
        req.body.freeDeliveryMinOrder !== undefined ||
        req.body.maxDeliveryDistanceKm !== undefined ||
        req.body.deliveryEnabled !== undefined
      ) {
        const deliveryInput =
          req.body.deliverySettings && typeof req.body.deliverySettings === 'object'
            ? { ...req.body.deliverySettings }
            : {};
        if (req.body.deliveryEnabled !== undefined && deliveryInput.enabled === undefined) {
          deliveryInput.enabled = req.body.deliveryEnabled;
        }
        if (req.body.deliveryBaseCharge !== undefined && deliveryInput.baseCharge === undefined) {
          deliveryInput.baseCharge = req.body.deliveryBaseCharge;
        }
        if (req.body.deliveryChargePerKm !== undefined && deliveryInput.chargePerKm === undefined) {
          deliveryInput.chargePerKm = req.body.deliveryChargePerKm;
        }
        if (req.body.freeDeliveryEnabled !== undefined && deliveryInput.freeDeliveryEnabled === undefined) {
          deliveryInput.freeDeliveryEnabled = req.body.freeDeliveryEnabled;
        }
        if (req.body.freeDeliveryMinOrder !== undefined && deliveryInput.freeDeliveryMinOrder === undefined) {
          deliveryInput.freeDeliveryMinOrder = req.body.freeDeliveryMinOrder;
        }
        if (req.body.maxDeliveryDistanceKm !== undefined && deliveryInput.maxDistanceKm === undefined) {
          deliveryInput.maxDistanceKm = req.body.maxDeliveryDistanceKm;
        }
        if (req.body.deliveryEta !== undefined && deliveryInput.estimatedDeliveryTime === undefined) {
          deliveryInput.estimatedDeliveryTime = req.body.deliveryEta;
        }
        const validated = deliveryService.validateAndNormalizeDeliveryPayload(deliveryInput, business);
        allowedUpdates['orderSettings.deliverySettings'] = validated.deliverySettings;
        allowedUpdates['orderSettings.services.delivery'] = validated.deliverySettings.enabled;
        allowedUpdates['storefront.deliveryEta'] = validated.deliverySettings.estimatedDeliveryTime;
        if (validated.outletAddressUpdates) {
          Object.assign(allowedUpdates, validated.outletAddressUpdates);
        }
        if (validated.outletCoordinates) {
          allowedUpdates['address.location'] = {
            type: 'Point',
            coordinates: validated.outletCoordinates,
          };
        }
      }

      // Record history if core profile fields changed
      if (changedFields.length > 0) {
        const historyData = {
          businessId: business._id,
          ownerId: req.user._id,
          updatedBy: req.user._id,
          previousProfile: {
            name: prevName,
            companyName: prevCompanyName,
            profileLogo: prevLogo,
            phone: prevPhone,
          },
          updatedProfile: {
            name: req.body.name !== undefined ? req.body.name.trim() : prevName,
            companyName: req.body.companyName !== undefined ? req.body.companyName.trim() : prevCompanyName,
            profileLogo: logoInput !== undefined ? logoInput.trim() : prevLogo,
            phone: req.body.phone !== undefined ? req.body.phone.trim() : prevPhone,
          },
          changedFields,
          changeReason: 'Profile updated via settings API',
          ipAddress: req.ip || req.headers['x-forwarded-for'] || '',
          updatedAt: new Date(),
        };

        try {
          await ProfileHistory.create(historyData);
          if (!business.profileHistory) business.profileHistory = [];
          business.profileHistory.unshift(historyData);
          if (business.profileHistory.length > 50) {
            business.profileHistory = business.profileHistory.slice(0, 50);
          }
        } catch (e) {
          console.warn('[ProfileController] Failed to record ProfileHistory log:', e.message);
        }
      }

      Object.assign(business, allowedUpdates);
      const updatedBusiness = await Business.findOneAndUpdate(
        { ownerId: req.user._id },
        {
          $set: {
            ...allowedUpdates,
            ...(business.profileHistory?.length ? { profileHistory: business.profileHistory } : {}),
          },
        },
        { new: true, upsert: true }
      );

      if (req.body.tableCount !== undefined && updatedBusiness) {
        await tableService.syncBusinessTableCount(updatedBusiness._id, req.body.tableCount);
      }

      return ApiResponse.success(res, { business: updatedBusiness }, 'Settings updated successfully');
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new ProfileController();
