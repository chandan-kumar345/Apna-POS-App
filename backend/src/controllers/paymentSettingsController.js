const Business = require('../models/Business');
const paymentSettingsService = require('../services/paymentSettingsService');
const razorpayService = require('../services/razorpayService');
const ApiResponse = require('../utils/ApiResponse');
const ApiError = require('../utils/ApiError');

class PaymentSettingsController {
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
    const paymentSettings = paymentSettingsService.normalizePaymentSettings(business);
    const profilePreview = paymentSettingsService.resolveCheckoutPaymentOptions(business, {
      channel: 'profile',
      orderType: 'delivery',
      subtotal: 500,
    });
    const tableQrPreview = paymentSettingsService.resolveCheckoutPaymentOptions(business, {
      channel: 'table_qr',
      orderType: 'dineIn',
      subtotal: 500,
    });

    return {
      paymentSettings,
      upiId:
        paymentSettings.channels.profile.onlinePayment.upiId ||
        business?.orderSettings?.upiId ||
        '',
      paymentMethods: business?.orderSettings?.paymentMethods || {
        cash: true,
        upi: true,
        card: false,
      },
      razorpayConfigured: razorpayService.isConfigured(),
      preview: {
        profile: profilePreview,
        table_qr: tableQrPreview,
      },
    };
  }

  async _buildAsyncResponsePayload(business) {
    const base = this._buildResponsePayload(business);
    let paytmStatus = {
      connected: false,
      provider: 'paytm',
      environment: 'production',
      midMasked: '',
      upiId: '',
      gatewayVpa: '',
    };
    try {
      paytmStatus = await require('../services/storefrontPaytm').statusInfo(business._id);
    } catch (_) {}
    const upiGatewayProvider = paytmStatus.connected
      ? 'paytm'
      : (base.razorpayConfigured ? 'razorpay' : '');
    return {
      ...base,
      paytmStatus,
      paytmConnected: Boolean(paytmStatus.connected),
      storefrontUpiAvailable: Boolean(paytmStatus.connected || base.razorpayConfigured),
      upiGatewayProvider,
    };
  }

  /**
   * GET /api/v1/payment-settings
   */
  async getPaymentSettings(req, res, next) {
    try {
      const business = await this._resolveBusiness(req);
      const payload = await this._buildAsyncResponsePayload(business);
      return ApiResponse.success(
        res,
        payload,
        'Payment settings retrieved successfully'
      );
    } catch (error) {
      next(error);
    }
  }

  /**
   * PUT/PATCH /api/v1/payment-settings
   */
  async updatePaymentSettings(req, res, next) {
    try {
      const business = await this._resolveBusiness(req);
      const { paymentSettings, primaryUpiId, legacyPaymentMethods } =
        paymentSettingsService.validateAndNormalizePaymentPayload(req.body, business);

      const updates = {
        'orderSettings.paymentSettings': paymentSettings,
        'orderSettings.paymentMethods': legacyPaymentMethods,
      };
      if (primaryUpiId) {
        updates['orderSettings.upiId'] = primaryUpiId;
      }

      const updatedBusiness = await Business.findByIdAndUpdate(
        business._id,
        { $set: updates },
        { new: true }
      );

      const enriched = await this._buildAsyncResponsePayload(updatedBusiness);
      const payload = {
        ...enriched,
        business: updatedBusiness,
      };

      try {
        const socketService = require('../services/socketService');
        const bId = String(updatedBusiness._id);
        if (socketService && typeof socketService.broadcastToBusiness === 'function') {
          socketService.broadcastToBusiness(bId, 'payment_settings_updated', {
            businessId: bId,
            paymentSettings: payload.paymentSettings,
            upiId: payload.upiId,
            paymentMethods: payload.paymentMethods,
          });
        }
      } catch (socketErr) {
        console.warn('[PaymentSettingsController] Socket broadcast notice:', socketErr.message);
      }

      return ApiResponse.success(
        res,
        payload,
        'Payment settings updated successfully'
      );
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/v1/payment-settings/quote
   */
  async quoteCheckoutPayment(req, res, next) {
    try {
      const business = await this._resolveBusiness(req);
      const { channel, orderType, subtotal, paymentMethod } = req.body || {};
      const quote = paymentSettingsService.resolveCheckoutPaymentOptions(business, {
        channel: channel || (String(orderType || '').toLowerCase().includes('dine') ? 'table_qr' : 'profile'),
        orderType: orderType || 'delivery',
        subtotal: subtotal ?? 0,
        requestedMethod: paymentMethod ?? null,
      });

      return ApiResponse.success(res, quote, 'Payment quote calculated successfully');
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/v1/payment-settings/validate-upi
   */
  async validateUpiVpa(req, res, next) {
    try {
      const { upiId } = req.body || {};
      const result = paymentSettingsService.validateUpiVpa(upiId);
      return ApiResponse.success(res, result, result.message);
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new PaymentSettingsController();
