const express = require('express');
const { rateLimit } = require('express-rate-limit');
const { checkRegistrationAvailability } = require('../controllers/registrationAvailabilityController');

const authenticateUser = require('../middleware/authMiddleware');
const { db } = require('../config/firebase');
const { requireActiveAccount } = require('../services/accountSuspensionService');
const {
  addRole,
  createUserProfile,
  switchRole,
  updateProfileAddress,
  updateProfilePhoto,
} = require('../controllers/userController');

const router = express.Router();
const active = requireActiveAccount({ db });
// Registration is also used to finish an authenticated account that does not
// yet have a profile. Existing profiles must pass the same suspension gate so
// this endpoint cannot overwrite restriction fields.
const activeIfProfileExists = async (req, res, next) => {
  try {
    if (!(await db.collection('users').doc(req.user.uid).get()).exists) return next();
    return active(req, res, next);
  } catch (error) { return next(error); }
};

router.post('/registration-availability', rateLimit({
  windowMs: 60 * 1000,
  limit: 30,
  standardHeaders: 'draft-8',
  legacyHeaders: false,
  message: { message: 'Too many availability checks. Please wait a minute and try again.' },
}), (req, res, next) => req.headers.authorization ? authenticateUser(req, res, next) : next(), checkRegistrationAvailability);

router.post('/profile', authenticateUser, activeIfProfileExists, createUserProfile);
router.post('/profile/address', authenticateUser, active, updateProfileAddress);
router.post('/profile/details', authenticateUser, active, updateProfileAddress);
router.patch('/profile/photo', authenticateUser, active, updateProfilePhoto);
router.post('/roles', authenticateUser, active, addRole);
router.post('/role', authenticateUser, active, switchRole);

module.exports = router;
