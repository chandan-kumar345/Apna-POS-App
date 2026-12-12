const feedbackService = require('../services/feedbackService');
const ApiResponse = require('../utils/ApiResponse');

class FeedbackController {
  // --- Public Customer Endpoints (/api/v1/feedback/public/:token) ---
  async getPublicForm(req, res, next) {
    try {
      const data = await feedbackService.getPublicFeedbackByToken(req.params.token);
      return ApiResponse.success(res, data, 'Feedback form fetched');
    } catch (error) {
      next(error);
    }
  }

  async submitPublicForm(req, res, next) {
    try {
      const result = await feedbackService.submitPublicFeedback(
        req.params.token,
        req.body
      );
      return ApiResponse.success(
        res,
        result,
        result.alreadySubmitted
          ? 'Feedback already submitted'
          : 'Thank you for your feedback!'
      );
    } catch (error) {
      next(error);
    }
  }

  async claimGoogleReviewBonus(req, res, next) {
    try {
      const result = await feedbackService.claimGoogleReviewBonus(req.params.token);
      return ApiResponse.success(res, result, 'Google review bonus processed');
    } catch (error) {
      next(error);
    }
  }

  // --- Authenticated Merchant Endpoints ---
  async getOverview(req, res, next) {
    try {
      const data = await feedbackService.getOverview(req.businessId);
      return ApiResponse.success(res, data, 'Feedback overview fetched');
    } catch (error) {
      next(error);
    }
  }

  async listCampaigns(req, res, next) {
    try {
      const campaigns = await feedbackService.listCampaigns(req.businessId);
      return ApiResponse.success(res, { campaigns }, 'Feedback campaigns fetched');
    } catch (error) {
      next(error);
    }
  }

  async getCampaign(req, res, next) {
    try {
      const campaign = await feedbackService.getCampaignById(
        req.businessId,
        req.params.id
      );
      return ApiResponse.success(res, { campaign }, 'Feedback campaign fetched');
    } catch (error) {
      next(error);
    }
  }

  async createCampaign(req, res, next) {
    try {
      const campaign = await feedbackService.createCampaign(
        req.businessId,
        req.body
      );
      return ApiResponse.created(
        res,
        { campaign },
        'Feedback campaign saved cleanly'
      );
    } catch (error) {
      next(error);
    }
  }

  async updateCampaign(req, res, next) {
    try {
      const campaign = await feedbackService.updateCampaign(
        req.businessId,
        req.params.id,
        req.body
      );
      return ApiResponse.success(res, { campaign }, 'Feedback campaign updated');
    } catch (error) {
      next(error);
    }
  }

  async toggleStatus(req, res, next) {
    try {
      const campaign = await feedbackService.toggleCampaignStatus(
        req.businessId,
        req.params.id,
        req.body.isActive
      );
      return ApiResponse.success(
        res,
        { campaign },
        campaign.isActive ? 'Feedback campaign activated' : 'Feedback campaign paused'
      );
    } catch (error) {
      next(error);
    }
  }

  async deleteCampaign(req, res, next) {
    try {
      const result = await feedbackService.deleteCampaign(
        req.businessId,
        req.params.id
      );
      return ApiResponse.success(res, result, 'Feedback campaign deleted');
    } catch (error) {
      next(error);
    }
  }

  async getWhatsAppTemplateStatus(req, res, next) {
    try {
      const status = await feedbackService.getTemplateStatus(
        req.businessId,
        req.query.channelType
      );
      return ApiResponse.success(res, status, 'WhatsApp template status fetched');
    } catch (error) {
      next(error);
    }
  }

  async submitWhatsAppTemplate(req, res, next) {
    try {
      const result = await feedbackService.submitFeedbackUtilityTemplate(
        req.businessId,
        req.body?.channelType || req.query.channelType
      );
      return ApiResponse.success(
        res,
        result,
        'Feedback UTILITY template submitted cleanly'
      );
    } catch (error) {
      next(error);
    }
  }

  async lookupGoogleReview(req, res, next) {
    try {
      const result = await feedbackService.lookupGoogleReviewLink(
        req.businessId,
        req.body?.query || req.query?.query
      );
      return ApiResponse.success(res, result, 'Google review link suggestions ready');
    } catch (error) {
      next(error);
    }
  }

  async getPerformance(req, res, next) {
    try {
      const result = await feedbackService.getPerformance(req.businessId, req.query);
      return ApiResponse.success(res, result, 'Feedback performance fetched');
    } catch (error) {
      next(error);
    }
  }

  async getSummary(req, res, next) {
    try {
      const result = await feedbackService.getSummary(req.businessId, req.query);
      return ApiResponse.success(res, result, 'Feedback summary fetched');
    } catch (error) {
      next(error);
    }
  }

  async getResponses(req, res, next) {
    try {
      const result = await feedbackService.getResponses(req.businessId, req.query);
      return ApiResponse.success(res, result, 'Feedback responses fetched');
    } catch (error) {
      next(error);
    }
  }

  async generateAiReply(req, res, next) {
    try {
      const result = await feedbackService.generateAiReply(
        req.businessId,
        req.params.id
      );
      return ApiResponse.success(res, result, 'AI reply generated');
    } catch (error) {
      next(error);
    }
  }

  async replyToResponse(req, res, next) {
    try {
      const result = await feedbackService.saveMerchantReply(
        req.businessId,
        req.params.id,
        req.body
      );
      return ApiResponse.success(res, result, 'Reply saved');
    } catch (error) {
      next(error);
    }
  }

  async exportReport(req, res, next) {
    try {
      const csv = await feedbackService.exportFeedbackReportCsv(req.businessId);
      res.setHeader('Content-Type', 'text/csv; charset=utf-8');
      res.setHeader(
        'Content-Disposition',
        'attachment; filename="feedback-report.csv"'
      );
      return res.status(200).send(csv);
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new FeedbackController();
