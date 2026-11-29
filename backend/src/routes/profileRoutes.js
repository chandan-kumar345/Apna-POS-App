const express = require('express');
const profileController = require('../controllers/profileController');
const deliveryController = require('../controllers/deliveryController');
const authMiddleware = require('../middleware/authMiddleware');

const router = express.Router();

router.use(authMiddleware);
router.use(require('../middleware/entitlementMiddleware').rejectControlUpdates);

router.get('/', (req, res, next) => profileController.getProfile(req, res, next));
router.put('/', (req, res, next) => profileController.updateProfile(req, res, next));
router.patch('/profile', (req, res, next) => profileController.updateProfile(req, res, next));
router.get('/history', (req, res, next) => profileController.getProfileHistory(req, res, next));
router.patch('/pos-settings', (req, res, next) => profileController.updatePosSettings(req, res, next));
router.patch('/settings', (req, res, next) => profileController.updateSettings(req, res, next));
router.get('/delivery-settings', (req, res, next) => deliveryController.getDeliverySettings(req, res, next));
router.put('/delivery-settings', (req, res, next) => deliveryController.updateDeliverySettings(req, res, next));
router.patch('/delivery-settings', (req, res, next) => deliveryController.updateDeliverySettings(req, res, next));

module.exports = router;
