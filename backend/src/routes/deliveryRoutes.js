const express = require('express');
const deliveryController = require('../controllers/deliveryController');
const authMiddleware = require('../middleware/authMiddleware');
const { rejectControlUpdates } = require('../middleware/entitlementMiddleware');

const router = express.Router();

router.use(authMiddleware);
router.use(rejectControlUpdates);

router.get('/', (req, res, next) => deliveryController.getDeliverySettings(req, res, next));
router.put('/', (req, res, next) => deliveryController.updateDeliverySettings(req, res, next));
router.patch('/', (req, res, next) => deliveryController.updateDeliverySettings(req, res, next));
router.post('/quote', (req, res, next) => deliveryController.quoteDelivery(req, res, next));

module.exports = router;
