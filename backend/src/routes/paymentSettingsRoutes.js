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
router.get('/paytm', async (req, res, next) => {
  try {
    const business = await paymentSettingsController._resolveBusiness(req);
    const result = await require('../services/storefrontPaytm').statusInfo(business._id);
    return require('../utils/ApiResponse').success(res, result, 'Paytm status retrieved');
  } catch (err) { next(err); }
});
router.post('/paytm', async (req, res, next) => {
  try {
    const business = await paymentSettingsController._resolveBusiness(req);
    if (String(business.ownerId) !== String(req.user._id)) {
      throw require('../utils/ApiError').forbidden('Only the business owner can connect a payment account.');
    }
    const reqOrigin = req.get('host') ? `${req.protocol}://${req.get('host')}` : '';
    const result = await require('../services/storefrontPaytm').connect(business._id, req.body, { reqOrigin });
    return require('../utils/ApiResponse').success(res, result, 'Paytm merchant connected');
  } catch (err) { next(err); }
});
router.delete('/paytm', async (req, res, next) => {
  try {
    const business = await paymentSettingsController._resolveBusiness(req);
    if (String(business.ownerId) !== String(req.user._id)) {
      throw require('../utils/ApiError').forbidden('Only the business owner can disconnect a payment account.');
    }
    const result = await require('../services/storefrontPaytm').disconnect(business._id);
    return require('../utils/ApiResponse').success(res, result, 'Paytm merchant disconnected');
  } catch (err) { next(err); }
});
router.post('/quote', (req, res, next) =>
  paymentSettingsController.quoteCheckoutPayment(req, res, next)
);
router.post('/validate-upi', (req, res, next) =>
  paymentSettingsController.validateUpiVpa(req, res, next)
);

module.exports = router;
