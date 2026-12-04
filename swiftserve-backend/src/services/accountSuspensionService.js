const { FieldValue } = require('firebase-admin/firestore');

const suspended = (profile, now = Date.now()) => {
  if (profile?.accountStatus !== 'suspended') return false;
  const recovery = profile.suspensionRecoveryAt;
  if (!recovery) return true;
  const at = typeof recovery.toMillis === 'function' ? recovery.toMillis() : new Date(recovery).getTime();
  return !Number.isFinite(at) || at > now;
};

const suspensionPayload = profile => ({
  status: 'suspended',
  reason: profile.suspensionReason || 'Other',
  reasonCategory: profile.suspensionReasonCategory || profile.suspensionReason || 'Other',
  note: profile.suspensionNote || '',
  startedAt: profile.suspensionStartedAt || null,
  recoveryAt: profile.suspensionRecoveryAt || null,
  permanent: profile.suspensionPermanent === true,
});

// This intentionally does not run on admin routes. A temporary suspension is
// recovered against server time on the first authenticated request after expiry.
const requireActiveAccount = ({ db }) => async (req, res, next) => {
  try {
    const ref = db.collection('users').doc(req.user.uid);
    const snapshot = await ref.get();
    if (!snapshot.exists) return res.status(403).json({ code: 'ACCOUNT_REQUIRED', message: 'A SwiftServe profile is required.' });
    const profile = snapshot.data();
    if (suspended(profile)) {
      return res.status(403).json({
        code: 'ACCOUNT_SUSPENDED',
        message: 'This account is currently suspended.',
        suspension: suspensionPayload(profile),
      });
    }
    if (profile.accountStatus === 'suspended') {
      await ref.update({
        accountStatus: 'active',
        suspensionRecoveredAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      await db.collection('notifications').add({
        recipientId: req.user.uid, senderId: 'system', requestId: '',
        title: 'Account access restored',
        body: 'Your temporary suspension has ended. You can use SwiftServe again.',
        type: 'accountRecovered', read: false, createdAt: FieldValue.serverTimestamp(),
      });
    }
    req.account = profile;
    next();
  } catch (error) { next(error); }
};

module.exports = { suspended, suspensionPayload, requireActiveAccount };
