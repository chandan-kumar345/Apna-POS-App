const Business = require('../models/Business');
const deliveryService = require('../services/deliveryService');
const ApiResponse = require('../utils/ApiResponse');
const ApiError = require('../utils/ApiError');

class DeliveryController {
  async _resolveBusiness(req) {
    let business = null;
    if (req.businessId) {
      business = await Business.findById(req.businessId);
    }
    if (!business && req.user?._id) {
      business = await Business.findOne({ ownerId: req.user._id });
    }
    if (!business) {
      throw ApiError.notFound('Business not found');
    }
    return business;
  }

  _buildResponsePayload(business) {
    const normalized = deliveryService.normalizeDeliverySettings(business);
    const availability = deliveryService.checkDeliveryAvailability(business);
    const outletCoords = deliveryService.getOutletCoordinates(business);
    const addr = business.address || {};
    const addressLine = String(addr.addressLine || '').trim();
    const city = String(addr.city || '').trim();
    const state = String(addr.state || '').trim();
    const postalCode = String(addr.postalCode || '').trim();
    const addrParts = [
      addressLine,
      city && !addressLine.toLowerCase().includes(city.toLowerCase()) ? city : '',
      postalCode && !addressLine.includes(postalCode) ? postalCode : '',
    ].filter(Boolean);
    return {
      deliverySettings: normalized,
      availability,
      services: business.orderSettings?.services || {
        dineIn: true,
        takeaway: false,
        delivery: normalized.enabled,
      },
      outletLocation: {
        latitude: outletCoords?.latitude ?? null,
        longitude: outletCoords?.longitude ?? null,
        address: addrParts.join(', '),
        addressLine,
        city,
        state,
        postalCode,
        timezone: business.business?.timezone || 'Asia/Kolkata',
      },
    };
  }

  /**
   * GET /api/v1/delivery-settings
   */
  async getDeliverySettings(req, res, next) {
    try {
      const business = await this._resolveBusiness(req);
      return ApiResponse.success(
        res,
        this._buildResponsePayload(business),
        'Delivery settings retrieved successfully'
      );
    } catch (error) {
      next(error);
    }
  }

  /**
   * PUT/PATCH /api/v1/delivery-settings
   */
  async updateDeliverySettings(req, res, next) {
    try {
      const business = await this._resolveBusiness(req);
      const { deliverySettings, outletCoordinates, outletAddressUpdates } =
        deliveryService.validateAndNormalizeDeliveryPayload(req.body, business);

      const updates = {
        'orderSettings.deliverySettings': deliverySettings,
        'orderSettings.services.delivery': deliverySettings.enabled,
        'storefront.deliveryEta': deliverySettings.estimatedDeliveryTime,
        ...outletAddressUpdates,
      };
      if (outletCoordinates) {
        updates['address.location'] = {
          type: 'Point',
          coordinates: outletCoordinates,
        };
      }

      const updatedBusiness = await Business.findByIdAndUpdate(
        business._id,
        { $set: updates },
        { new: true }
      );

      const payload = {
        ...this._buildResponsePayload(updatedBusiness),
        business: updatedBusiness,
      };

      try {
        const socketService = require('../services/socketService');
        const bId = String(updatedBusiness._id);
        if (socketService && typeof socketService.broadcastToBusiness === 'function') {
          socketService.broadcastToBusiness(bId, 'delivery_settings_updated', {
            businessId: bId,
            deliverySettings: payload.deliverySettings,
            availability: payload.availability,
            outletLocation: payload.outletLocation,
          });
        }
      } catch (socketErr) {
        console.warn('[DeliveryController] Socket broadcast notice:', socketErr.message);
      }

      return ApiResponse.success(
        res,
        payload,
        'Delivery settings updated successfully'
      );
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/v1/delivery-settings/quote
   */
  async quoteDelivery(req, res, next) {
    try {
      const business = await this._resolveBusiness(req);
      const { subtotal, orderType, distanceKm, latitude, longitude } = req.body || {};
      const quote = deliveryService.calculateDeliveryQuote(business, {
        subtotal,
        orderType: orderType || 'delivery',
        distanceKm,
        latitude,
        longitude,
      });
      return ApiResponse.success(res, quote, 'Delivery quote calculated successfully');
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new DeliveryController();
