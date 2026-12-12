const express = require('express');
const feedbackController = require('../controllers/feedbackController');
const authenticated = require('../middleware/authMiddleware');
const entitlement = require('../middleware/entitlementMiddleware');

const router = express.Router();
const guard = [authenticated, entitlement.subscription];

// --- Public Customer Web Form Routes (No merchant auth required) ---
router.get('/public/:token', (req, res, next) =>
  feedbackController.getPublicForm(req, res, next)
);
router.post('/public/:token/submit', (req, res, next) =>
  feedbackController.submitPublicForm(req, res, next)
);
router.post('/public/:token/google-claim', (req, res, next) =>
  feedbackController.claimGoogleReviewBonus(req, res, next)
);

// --- Authenticated Merchant Routes ---
router.use(...guard);

router.get('/overview', (req, res, next) =>
  feedbackController.getOverview(req, res, next)
);
router.get('/campaigns', (req, res, next) =>
  feedbackController.listCampaigns(req, res, next)
);
router.get('/campaigns/:id', (req, res, next) =>
  feedbackController.getCampaign(req, res, next)
);
router.post('/campaigns', (req, res, next) =>
  feedbackController.createCampaign(req, res, next)
);
router.put('/campaigns/:id', (req, res, next) =>
  feedbackController.updateCampaign(req, res, next)
);
router.patch('/campaigns/:id/status', (req, res, next) =>
  feedbackController.toggleStatus(req, res, next)
);
router.delete('/campaigns/:id', (req, res, next) =>
  feedbackController.deleteCampaign(req, res, next)
);

router.get('/whatsapp-template/status', (req, res, next) =>
  feedbackController.getWhatsAppTemplateStatus(req, res, next)
);
router.post('/whatsapp-template/submit', (req, res, next) =>
  feedbackController.submitWhatsAppTemplate(req, res, next)
);
router.post('/google-review/lookup', (req, res, next) =>
  feedbackController.lookupGoogleReview(req, res, next)
);

router.get('/performance', (req, res, next) =>
  feedbackController.getPerformance(req, res, next)
);
router.get('/summary', (req, res, next) =>
  feedbackController.getSummary(req, res, next)
);
router.get('/responses', (req, res, next) =>
  feedbackController.getResponses(req, res, next)
);
router.post('/responses/:id/ai-reply', (req, res, next) =>
  feedbackController.generateAiReply(req, res, next)
);
router.post('/responses/:id/reply', (req, res, next) =>
  feedbackController.replyToResponse(req, res, next)
);
router.get('/export', (req, res, next) =>
  feedbackController.exportReport(req, res, next)
);

module.exports = router;
