const loyaltyService = require('../services/loyaltyService');

class LoyaltyController {
  _getBusinessId(req) {
    return req.businessId || req.business?._id || req.user?.businessId;
  }

  async getChannels(req, res, next) {
    try {
      const businessId = this._getBusinessId(req);
      const channels = await loyaltyService.getLoyaltyChannels(businessId);
      res.json({
        success: true,
        data: channels,
      });
    } catch (err) {
      next(err);
    }
  }

  async getPrograms(req, res, next) {
    try {
      const businessId = this._getBusinessId(req);
      const data = await loyaltyService.getLoyaltyPrograms(businessId);
      res.json({
        success: true,
        data,
      });
    } catch (err) {
      next(err);
    }
  }

  async getVisitConfig(req, res, next) {
    try {
      const businessId = this._getBusinessId(req);
      const config = await loyaltyService.getVisitConfig(businessId);
      res.json({
        success: true,
        data: config,
      });
    } catch (err) {
      next(err);
    }
  }

  async saveVisitConfig(req, res, next) {
    try {
      const businessId = this._getBusinessId(req);
      const configData = req.body;
      const savedConfig = await loyaltyService.saveVisitConfig(businessId, configData);
      res.json({
        success: true,
        message: 'Loyalty configuration saved successfully',
        data: savedConfig,
      });
    } catch (err) {
      next(err);
    }
  }

  async getCustomerLoyalty(req, res, next) {
    try {
      const businessId = this._getBusinessId(req);
      const { phone } = req.params;
      const { name } = req.query;
      const data = await loyaltyService.getCustomerLoyalty(businessId, phone, name);
      res.json({
        success: true,
        data,
      });
    } catch (err) {
      next(err);
    }
  }

  async awardPoints(req, res, next) {
    try {
      const businessId = this._getBusinessId(req);
      const { order } = req.body;
      const result = await loyaltyService.awardPointsForCompletedOrder(businessId, order);
      res.json({
        success: true,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  async sendOtp(req, res, next) {
    try {
      const businessId = this._getBusinessId(req);
      const { phone, stageId, pointsToRedeem, amountToRedeem } = req.body;
      const result = await loyaltyService.sendLoyaltyRedemptionOtp(businessId, phone, {
        stageId,
        pointsToRedeem: pointsToRedeem != null ? Number(pointsToRedeem) : undefined,
        amountToRedeem: amountToRedeem != null ? Number(amountToRedeem) : undefined,
      });
      res.json({
        success: true,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  async verifyOtp(req, res, next) {
    try {
      const businessId = this._getBusinessId(req);
      const { phone, otp } = req.body;
      const result = await loyaltyService.verifyLoyaltyRedemptionOtp(businessId, phone, otp);
      res.json({
        success: true,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  async redeemPoints(req, res, next) {
    try {
      const businessId = this._getBusinessId(req);
      const { phone, orderId, stageId, discountAmount, pointsToRedeem, orderNumber } = req.body;
      const result = await loyaltyService.redeemLoyaltyPoints(
        businessId,
        phone,
        orderId,
        stageId,
        discountAmount,
        pointsToRedeem,
        orderNumber
      );
      res.json({
        success: true,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  async getPerformance(req, res, next) {
    try {
      const businessId = this._getBusinessId(req);
      const data = await loyaltyService.getLoyaltyPerformance(businessId, req.query);
      res.json({
        success: true,
        data,
      });
    } catch (err) {
      next(err);
    }
  }

  async updateProgram(req, res, next) {
    try {
      const businessId = this._getBusinessId(req);
      const programData = req.body;
      const result = await loyaltyService.updateLoyaltyProgram(businessId, programData);
      res.json({
        success: true,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  async toggleProgram(req, res, next) {
    try {
      const businessId = this._getBusinessId(req);
      const { id } = req.params;
      const { isActive } = req.body;
      const result = await loyaltyService.toggleProgramStatus(businessId, id, isActive);
      res.json({
        success: true,
        message: `Program ${result.isActive ? 'activated' : 'deactivated'} successfully`,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  async deleteProgram(req, res, next) {
    try {
      const businessId = this._getBusinessId(req);
      const { id } = req.params;
      const result = await loyaltyService.deleteLoyaltyProgram(businessId, id);
      res.json({
        success: true,
        message: 'Loyalty program deleted successfully',
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  async getCashbackNotifications(req, res, next) {
    try {
      const businessId = this._getBusinessId(req);
      const { status = '', type = '', limit = 50 } = req.query;
      const result = await loyaltyService.getCashbackNotifications(businessId, { status, type, limit });
      res.json({
        success: true,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }

  async retryCashbackNotification(req, res, next) {
    try {
      const businessId = this._getBusinessId(req);
      const { id } = req.params;
      const { force = false } = req.body || {};
      const result = await loyaltyService.retryCashbackNotification(businessId, id, {
        force: force === true || force === 'true',
      });
      res.json({
        success: result.success,
        message: result.alreadySent
          ? result.message
          : result.success
            ? 'Cashback WhatsApp notification retried successfully without double-crediting'
            : `Cashback notification retry failed: ${result.notification?.error || 'WhatsApp error'}`,
        data: result,
      });
    } catch (err) {
      next(err);
    }
  }
}

module.exports = new LoyaltyController();
