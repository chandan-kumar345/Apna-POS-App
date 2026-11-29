const express = require('express');
const paymentSettingsController = require('../controllers/paymentSettingsController');
const authMiddleware = require('../middleware/authMiddleware');
const { rejectControlUpdates } = require('../middleware/entitlementMiddleware');

const router = express.Router();

router.use(authMiddleware);
router.use(rejectControlUpdates);

router.get('/', (req, res, next) =>
  paymentSettingsController.getPaymentSettings(req, res, next)
);
router.put('/', (req, res, next) =>
  paymentSettingsController.updatePaymentSettings(req, res, next)
);
router.patch('/', (req, res, next) =>
  paymentSettingsController.updatePaymentSettings(req, res, next)
);
router.post('/quote', (req, res, next) =>
  paymentSettingsController.quoteCheckoutPayment(req, res, next)
);
router.post('/validate-upi', (req, res, next) =>
  paymentSettingsController.validateUpiVpa(req, res, next)
);

module.exports = router;
