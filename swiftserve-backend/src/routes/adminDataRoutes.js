const express = require('express');
const { FieldValue, Timestamp } = require('firebase-admin/firestore');
const { db, auth } = require('../config/firebase');
const requireAdmin = require('../middleware/adminMiddleware');
const { rolesOf } = require('../controllers/userController');
const { PERMISSIONS, can, actorOf, addAudit, auditData } = require('../services/adminAccessService');
const { suspended, suspensionPayload } = require('../services/accountSuspensionService');

const router = express.Router();
router.use(requireAdmin);
router.get('/session', (req, res) => res.json({ access: req.adminAccess, catalog: PERMISSIONS }));
router.use((req, res, next) => {
  const kind = req.path.split('/')[1];
  if (['profile', 'notifications'].includes(kind)) return next();
  const permissions = kind === 'overview' ? ['dashboard.view', 'analytics.view']
    : kind === 'users' ? (req.method === 'GET' ? ['users.view', 'workers.view', 'clients.view'] : ['users.manage', 'workers.manage', 'clients.manage', 'users.edit'])
      : [`${kind}.${req.method === 'GET' ? 'view' : 'manage'}`];
  return requireAdmin.permission(...permissions)(req, res, next);
});
const collections = { users: 'users', bookings: 'service_requests', categories: 'service_categories', reports: 'reports', sos: 'sos_alerts' };
const title = value => String(value || '').replace(/_/g, ' ').replace(/\b\w/g, c => c.toUpperCase());
const iso = value => value?.toDate ? value.toDate().toISOString() : value || '';
function normalize(kind, document) {
  const data = document.data();
  const base = { ...data, id: document.id, createdAt: iso(data.createdAt), updatedAt: iso(data.updatedAt) };
  if (kind === 'users') return { ...base, name: data.fullName || data.name || data.email || document.id,
    role: title(data.role), roles: rolesOf(data).map(title), location: data.address || '', phone: data.phoneNumber || '',
    status: suspended(data) ? 'Suspended' : rolesOf(data).includes('worker') ? title(data.verificationStatus || 'pending') : 'Active',
    suspension: data.accountStatus === 'suspended' ? (() => {
      const details = suspensionPayload(data);
      return { ...details, startedAt: iso(details.startedAt), recoveryAt: iso(details.recoveryAt), expired: !suspended(data) };
    })() : null,
    dateJoined: iso(data.createdAt).slice(0, 10), joinDate: iso(data.createdAt).slice(0, 10) };
  if (kind === 'bookings') { const schedule = iso(data.schedule);
    const requiredWorkers = Number.isInteger(data.requiredWorkers) && data.requiredWorkers > 0 ? data.requiredWorkers : 1;
    const legacyAccepted = Boolean(data.workerId) && ['accepted', 'ongoing', 'completed'].includes(data.status);
    const acceptedWorkersCount = Math.max(Number.isInteger(data.acceptedWorkersCount) && data.acceptedWorkersCount >= 0 ? data.acceptedWorkersCount : 0, legacyAccepted ? 1 : 0);
    const hiringStatus = ['cancelled', 'expired'].includes(data.status) ? 'closed'
      : acceptedWorkersCount >= requiredWorkers ? 'fully_staffed'
      : acceptedWorkersCount > 0 ? 'partially_filled' : 'open';
    return { ...base,
    serviceTitle: data.title || '', providerName: data.workerName || 'Unassigned', clientName: data.clientName || '',
    date: schedule.slice(0, 10), time: schedule.slice(11, 16), amount: data.budget || 0,
    status: title(data.status), schedule, requiredWorkers, acceptedWorkersCount,
    remainingWorkerPositions: Math.max(0, requiredWorkers - acceptedWorkersCount), hiringStatus,
    cancelReason: typeof data.cancelReason === 'string' ? data.cancelReason : '',
    cancelNote: typeof data.cancelNote === 'string' ? data.cancelNote : '',
    // Label only: raw uids stay out of the dashboard payload.
    cancelledBy: !data.cancelledBy ? '' : data.cancelledBy === data.clientId ? 'Client' : 'Admin' }; }
  if (kind === 'sos') return { ...base, statusKey: data.status || 'active', status: title(data.status || 'active'),
    positionUpdatedAt: iso(data.positionUpdatedAt), safeAt: iso(data.safeAt), handledAt: iso(data.handledAt),
    workerIdentity: data.workerIdentity ? { ...data.workerIdentity, reviewedAt: iso(data.workerIdentity.reviewedAt) } : null };
  if (kind === 'categories') return { ...base, status: title(data.status || 'active'), dateCreated: iso(data.createdAt).slice(0, 10) };
  return { ...base, status: title(data.status || 'pending'), date: iso(data.createdAt).slice(0, 10),
    reporter: data.reporterName || data.reporter || '', reportedUser: data.reportedUserName || data.reportedUser || '' };
}
// One dashboard refresh needs each collection several times. Sharing the read
// keeps a refresh from multiplying Firestore usage. Permissions are applied per
// request after this, so the shared data never reaches a restricted admin.
const READ_CACHE_MS = 60000;
const SOS_READ_CACHE_MS = 8000; // Below the dashboard's 10-second SOS refresh.
const readCache = new Map();
function readCollection(name) {
  const cached = readCache.get(name);
  if (cached && Date.now() < cached.expires) return cached.snapshot;
  const snapshot = db.collection(name).get();
  const entry = { snapshot, expires: Date.now() + (name === collections.sos ? SOS_READ_CACHE_MS : READ_CACHE_MS) };
  readCache.set(name, entry);
  snapshot.catch(() => { if (readCache.get(name) === entry) readCache.delete(name); });
  return snapshot;
}
router.clearOnWrite = (req, res, next) => {
  if (req.method !== 'GET') res.on('finish', () => readCache.clear());
  next();
};
async function list(kind) {
  const snapshot = await readCollection(collections[kind]);
  let items = snapshot.docs.map(document => normalize(kind, document));
  if (kind === 'users') {
    const [bookingSnapshot, verificationSnapshot] = await Promise.all([readCollection('service_requests'), readCollection('worker_verifications')]);
    const verificationByUser = new Map(verificationSnapshot.docs.map(document => [document.id, document.data()]));
    const bookings = bookingSnapshot.docs.map(document => document.data());
    items = items.map(user => {
      const verification = verificationByUser.get(user.id);
      return { ...user, bookingsMade: bookings.filter(booking => booking.clientId === user.id).length,
        completedJobs: bookings.filter(booking => booking.workerId === user.id && booking.status === 'completed').length,
        idSubmitted: verification ? Boolean(verification.governmentIdPath || verification.governmentIdUrl) : null,
        faceVerified: verification?.faceVerified ?? null };
    });
  }
  if (kind === 'bookings') {
    const userSnapshot = await readCollection('users');
    const users = new Map(userSnapshot.docs.map(document => [document.id, document.data()]));
    items = items.map(booking => {
      const client = users.get(booking.clientId) || {};
      const worker = users.get(booking.workerId) || {};
      return { ...booking, clientEmail: client.email || '', clientPhone: client.phoneNumber || '',
        providerName: worker.fullName || booking.providerName, providerEmail: worker.email || '', providerPhone: worker.phoneNumber || '' };
    });
  }
  items.sort((a, b) => String(b.createdAt).localeCompare(String(a.createdAt)));
  // Alerts still needing attention come first.
  if (kind === 'sos') items.sort((a, b) => Number(['resolved'].includes(a.statusKey)) - Number(['resolved'].includes(b.statusKey)));
  return items;
}
async function categories() {
  const [items, users, bookings] = await Promise.all([list('categories'), list('users'), list('bookings')]);
  return items.map(item => ({ ...item,
    workerCount: users.filter(user => user.role === 'Worker' && user.category === item.name).length,
    bookingCount: bookings.filter(booking => booking.category === item.name).length }));
}
router.get('/overview', async (req, res, next) => {
  try {
    const [users, bookings, reports, categoryItems, verifications] = await Promise.all([
      list('users'), list('bookings'), list('reports'), categories(), readCollection('worker_verifications'),
    ]);
    if (!req.adminAccess.fullAccess) {
      return res.json({ users: users.map(({ role, createdAt }) => ({ role, createdAt })),
        bookings: can(req.adminAccess, 'bookings.view') ? bookings : bookings.map(({ status, createdAt }) => ({ status, createdAt })),
        reports: reports.map(({ status, createdAt }) => ({ status, createdAt })), categories: categoryItems.map(({ name, workerCount, bookingCount }) => ({ name, workerCount, bookingCount })),
        verifications: verifications.docs.map(document => ({ status: document.data().status, createdAt: iso(document.data().submittedAt || document.data().createdAt) })) });
    }
    res.json({ users, bookings, reports, categories: categoryItems,
      verifications: verifications.docs.map(document => ({ id: document.id, status: document.data().status, createdAt: iso(document.data().submittedAt || document.data().createdAt), idSubmitted: Boolean(document.data().governmentIdPath), faceVerified: document.data().faceVerified ?? null })) });
  } catch (error) { next(error); }
});
router.get('/profile', async (req, res, next) => {
  try {
    const [user, document] = await Promise.all([auth.getUser(req.user.uid), db.collection('users').doc(req.user.uid).get()]);
    const data = document.data() || {};
    const names = (req.adminAccess.name || data.fullName || user.displayName || '').split(' ');
    res.json({ item: { firstName: (req.adminAccess.fullAccess ? data.firstName : '') || names[0] || '', lastName: (req.adminAccess.fullAccess ? data.lastName : '') || names.slice(1).join(' '),
      email: user.email || '', phone: data.phoneNumber || '', role: req.adminAccess.role, status: user.disabled ? 'Disabled' : 'Active',
      avatarInitials: (names.map(name => name[0] || '').join('').slice(0, 2) || 'A').toUpperCase(),
      createdAt: user.metadata.creationTime, lastLogin: user.metadata.lastSignInTime } });
  } catch (error) { next(error); }
});
router.get('/notifications', async (req, res, next) => {
  try {
    const snapshot = await db.collection('notifications').where('recipientId', '==', req.user.uid).get();
    const items = snapshot.docs.map(document => ({ id: document.id, title: document.data().title || 'Update', body: document.data().body || '', read: document.data().read === true, createdAt: iso(document.data().createdAt) })).sort((a, b) => b.createdAt.localeCompare(a.createdAt)).slice(0, 30);
    // Nothing writes a notification when a worker submits ID + selfie, so the
    // waiting queue is counted live (one aggregation read) for admins who can see it.
    if (can(req.adminAccess, 'verification.view')) {
      const waiting = (await db.collection('worker_verifications').where('status', 'in', ['pending', 'under_review']).count().get()).data().count;
      if (waiting) items.unshift({ id: 'pending-verifications', title: 'Users waiting for review', body: `${waiting} verification${waiting === 1 ? '' : 's'} need a decision`, read: false, createdAt: '', route: '/dashboard/verification' });
    }
    res.json({ items });
  } catch (error) { next(error); }
});
router.patch('/profile', async (req, res, next) => {
  try {
    const { firstName, lastName, phone, email } = req.body;
    const user = await auth.getUser(req.user.uid);
    if (email !== user.email) return res.status(400).json({ message: 'Email changes require Firebase account verification. Keep your current email.' });
    if (![firstName, lastName, phone].every(value => typeof value === 'string' && value.length <= 200)) return res.status(400).json({ message: 'Invalid profile fields.' });
    const batch = db.batch();
    batch.set(db.collection('users').doc(req.user.uid), { firstName, lastName, fullName: `${firstName} ${lastName}`.trim(), phoneNumber: phone, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
    if (!req.adminAccess.fullAccess) batch.update(db.collection('admin_accounts').doc(req.user.uid), { fullName: `${firstName} ${lastName}`.trim(), version: FieldValue.increment(1), updatedAt: FieldValue.serverTimestamp() });
    addAudit(batch, actorOf(req), 'admin.profile_updated', req.user.uid, { fields: ['firstName', 'lastName', 'phone'] });
    await batch.commit();
    await auth.updateUser(req.user.uid, { displayName: `${firstName} ${lastName}`.trim() });
    res.json({ success: true });
  } catch (error) { next(error); }
});
router.get('/:kind', async (req, res, next) => {
  try {
    if (!collections[req.params.kind]) return res.sendStatus(404);
    let items = req.params.kind === 'categories' ? await categories() : await list(req.params.kind);
    if (req.params.kind === 'users' && !req.adminAccess.fullAccess) {
      const protectedIds = new Set((await db.collection('admin_accounts').get()).docs.map(document => document.id));
      for (let offset = 0; offset < items.length; offset += 100) {
        const result = await auth.getUsers(items.slice(offset, offset + 100).map(user => ({ uid: user.id })));
        for (const user of result.users) if (user.customClaims?.admin || user.customClaims?.staff) protectedIds.add(user.uid);
      }
      items = items.filter(user => !protectedIds.has(user.id) && user.role !== 'Admin');
    }
    if (req.params.kind === 'users' && !can(req.adminAccess, 'users.view')) {
      items = items.filter(user => (can(req.adminAccess, 'workers.view') && user.roles.includes('Worker')) || (can(req.adminAccess, 'clients.view') && user.roles.includes('Client')));
    }
    res.json({ items });
  } catch (error) { next(error); }
});
function categoryFields(body) {
  if (typeof body.name !== 'string' || !body.name.trim() || body.name.length > 100 || typeof body.description !== 'string' || body.description.length > 2000 || !['Active', 'Inactive'].includes(body.status)) return null;
  return { name: body.name.trim(), description: body.description, status: body.status.toLowerCase() };
}
router.post('/categories', async (req, res, next) => {
  try {
    const data = categoryFields(req.body);
    if (!data) return res.status(400).json({ message: 'Invalid category fields.' });
    const now = Timestamp.now();
    const reference = db.collection('service_categories').doc();
    const batch = db.batch();
    batch.set(reference, {
      ...data,
      createdAt: now,
      updatedAt: now,
    });
    addAudit(batch, actorOf(req), 'category.created', reference.id, { name: data.name });
    await batch.commit();
    res.status(201).json({ item: { ...normalize('categories', await reference.get()), workerCount: 0, bookingCount: 0 } });
  } catch (error) { next(error); }
});
const SUSPENSION_REASONS = [
  'Violation of Community Guidelines', 'Fraudulent or Suspicious Activity',
  'Harassment or Inappropriate Behavior', 'False or Misleading Information',
  'Multiple User Reports', 'Payment-Related Violation', 'Misuse of the Platform',
  'Security or Account Safety Concern', 'Other',
];
const history = id => db.collection('users').doc(id).collection('suspension_history');
function suspensionInput(body, { allowMissing = false } = {}) {
  const reason = body.reason;
  const note = body.note === undefined ? '' : body.note;
  const permanent = body.permanent;
  const recoveryAt = body.recoveryAt;
  if (!allowMissing && (!SUSPENSION_REASONS.includes(reason) || typeof note !== 'string' || note.length > 5000 || typeof permanent !== 'boolean')) return null;
  if (reason === 'Other' && (!body.customReason || typeof body.customReason !== 'string' || body.customReason.trim().length > 300)) return null;
  if (permanent === false) {
    const date = new Date(recoveryAt);
    if (!Number.isFinite(date.getTime()) || date.getTime() <= Date.now()) return null;
    return { reason: reason === 'Other' ? body.customReason.trim() : reason, reasonCategory: reason, note, permanent: false, recoveryAt: Timestamp.fromDate(date) };
  }
  if (permanent === true) return { reason: reason === 'Other' ? body.customReason.trim() : reason, reasonCategory: reason, note, permanent: true, recoveryAt: null };
  return allowMissing ? {} : null;
}
async function managedUser(req, res, id) {
  if (id === req.user.uid) { res.status(400).json({ message: 'You cannot change your own account status.' }); return null; }
  const [profile, user] = await Promise.all([db.collection('users').doc(id).get(), auth.getUser(id)]);
  if (!profile.exists) { res.status(404).json({ message: 'User not found.' }); return null; }
  if (user.customClaims?.admin || user.customClaims?.staff) { res.status(400).json({ message: 'Administrator accounts cannot be managed here.' }); return null; }
  const roles = rolesOf(profile.data());
  if (!can(req.adminAccess, 'users.manage') && !roles.some(role => can(req.adminAccess, `${role === 'worker' ? 'workers' : 'clients'}.manage`))) { res.sendStatus(403); return null; }
  return { profile, roles };
}
router.get('/users/:id/suspensions', async (req, res, next) => {
  try {
    if (!await managedUser(req, res, req.params.id)) return;
    const snapshot = await history(req.params.id).orderBy('occurredAt', 'desc').limit(100).get();
    res.json({ items: snapshot.docs.map(doc => ({ id: doc.id, ...doc.data(), occurredAt: iso(doc.data().occurredAt), recoveryAt: iso(doc.data().recoveryAt) })) });
  } catch (error) { next(error); }
});
router.post('/users/:id/suspension', async (req, res, next) => {
  try {
    const managed = await managedUser(req, res, req.params.id); if (!managed) return;
    const input = suspensionInput(req.body); if (!input) return res.status(400).json({ message: 'Choose a valid reason, note, and future recovery date.' });
    const ref = db.collection('users').doc(req.params.id), now = Timestamp.now(), record = history(req.params.id).doc();
    const event = { action: 'suspended', userId: req.params.id, roles: managed.roles, ...input, startedAt: now, occurredAt: now, performedBy: req.user.uid, performedByEmail: req.user.email || '' };
    const batch = db.batch();
    batch.update(ref, { accountStatus: 'suspended', suspensionReason: input.reason, suspensionReasonCategory: input.reasonCategory, suspensionNote: input.note, suspensionPermanent: input.permanent, suspensionStartedAt: now, suspensionRecoveryAt: input.recoveryAt, suspensionUpdatedBy: req.user.uid, updatedAt: now });
    batch.set(record, event);
    batch.set(db.collection('notifications').doc(), { recipientId: req.params.id, senderId: 'system', requestId: '', title: 'Your account has been suspended', body: 'Open SwiftServe to view your account status and recovery information.', type: 'accountSuspended', read: false, createdAt: now });
    addAudit(batch, actorOf(req), 'user.suspended', req.params.id, { reason: input.reason, permanent: input.permanent, recoveryAt: input.recoveryAt?.toDate().toISOString() || '' });
    await batch.commit();
    res.json({ item: normalize('users', await ref.get()) });
  } catch (error) { next(error); }
});
router.patch('/users/:id/suspension', async (req, res, next) => {
  try {
    const managed = await managedUser(req, res, req.params.id); if (!managed) return;
    if (!suspended(managed.profile.data())) return res.status(409).json({ message: 'This user does not have an active suspension.' });
    const input = suspensionInput(req.body); if (!input) return res.status(400).json({ message: 'Choose a valid reason, note, and future recovery date.' });
    const ref = db.collection('users').doc(req.params.id), now = Timestamp.now(), record = history(req.params.id).doc();
    const prior = suspensionPayload(managed.profile.data());
    const batch = db.batch();
    batch.update(ref, { suspensionReason: input.reason, suspensionReasonCategory: input.reasonCategory, suspensionNote: input.note, suspensionPermanent: input.permanent, suspensionRecoveryAt: input.recoveryAt, suspensionUpdatedBy: req.user.uid, updatedAt: now });
    batch.set(record, { action: 'modified', userId: req.params.id, roles: managed.roles, ...input, startedAt: managed.profile.data().suspensionStartedAt || now, occurredAt: now, previous: prior, performedBy: req.user.uid, performedByEmail: req.user.email || '' });
    batch.set(db.collection('notifications').doc(), { recipientId: req.params.id, senderId: 'system', requestId: '', title: 'Your suspension has been updated', body: 'Open SwiftServe to view your current recovery information.', type: 'accountSuspensionUpdated', read: false, createdAt: now });
    addAudit(batch, actorOf(req), 'user.suspension_modified', req.params.id, { reason: input.reason, permanent: input.permanent });
    await batch.commit(); res.json({ item: normalize('users', await ref.get()) });
  } catch (error) { next(error); }
});
router.delete('/users/:id/suspension', async (req, res, next) => {
  try {
    const managed = await managedUser(req, res, req.params.id); if (!managed) return;
    if (!managed.profile.data().accountStatus || managed.profile.data().accountStatus !== 'suspended') return res.status(409).json({ message: 'This user is not suspended.' });
    const ref = db.collection('users').doc(req.params.id), now = Timestamp.now(), batch = db.batch();
    batch.update(ref, { accountStatus: 'active', suspensionLiftedAt: now, suspensionLiftedBy: req.user.uid, updatedAt: now });
    batch.set(history(req.params.id).doc(), { action: 'lifted', userId: req.params.id, roles: managed.roles, occurredAt: now, prior: suspensionPayload(managed.profile.data()), performedBy: req.user.uid, performedByEmail: req.user.email || '' });
    batch.set(db.collection('notifications').doc(), { recipientId: req.params.id, senderId: 'system', requestId: '', title: 'Account access restored', body: 'An administrator has lifted your account suspension.', type: 'accountRecovered', read: false, createdAt: now });
    addAudit(batch, actorOf(req), 'user.suspension_lifted', req.params.id, {}); await batch.commit();
    res.json({ item: normalize('users', await ref.get()) });
  } catch (error) { next(error); }
});
router.patch('/:kind/:id', async (req, res, next) => {
  try {
    const { kind, id } = req.params;
    if (!collections[kind]) return res.sendStatus(404);
    const reference = db.collection(collections[kind]).doc(id);
    const snapshot = await reference.get();
    if (!snapshot.exists) return res.status(404).json({ message: 'Record not found.' });
    let update;
    if (kind === 'users') {
      if (id === req.user.uid) return res.status(400).json({ message: 'You cannot change your own account status.' });
      if (!Object.hasOwn(req.body, 'fullName') && !['Suspended', 'Approved'].includes(req.body.status)) return res.status(400).json({ message: 'Use User Verification to approve or reject verification.' });
      const user = await auth.getUser(id);
      if (user.customClaims?.admin || user.customClaims?.staff) return res.status(400).json({ message: 'Administrator accounts cannot be managed here.' });
      if (Object.hasOwn(req.body, 'fullName')) {
        if (!can(req.adminAccess, 'users.edit')) return res.sendStatus(403);
        if (Object.keys(req.body).some(key => key !== 'fullName') || typeof req.body.fullName !== 'string' || !req.body.fullName.trim() || req.body.fullName.length > 120) return res.status(400).json({ message: 'Only a valid full name may be edited here.' });
        update = { fullName: req.body.fullName.trim() };
      } else {
        if (!['Suspended', 'Approved'].includes(req.body.status)) return res.status(400).json({ message: 'Use User Verification to approve or reject verification.' });
        const roles = rolesOf(snapshot.data());
        if (!can(req.adminAccess, 'users.manage') && !roles.some(role => can(req.adminAccess, `${role === 'worker' ? 'workers' : 'clients'}.manage`))) return res.sendStatus(403);
        await db.collection('admin_audit_logs').add(auditData(actorOf(req), 'user.status_requested', id, { status: req.body.status }));
        if (req.body.status === 'Suspended') return res.status(400).json({ message: 'Use the suspension form to choose a reason and duration.' });
        update = { accountStatus: 'active' };
      }
    } else if (kind === 'bookings') {
      if (req.body.status !== 'Cancelled') return res.status(400).json({ message: 'Only cancellation is supported.' });
      await db.runTransaction(async transaction => {
        const current = await transaction.get(reference);
        if (!['pending', 'accepted', 'ongoing'].includes(current.data()?.status)) { const error = new Error('This booking can no longer be cancelled.'); error.status = 409; throw error; }
        if (current.data().status !== 'pending' && req.body.override !== true) { const error = new Error('Accepted or ongoing bookings require an admin override.'); error.status = 409; throw error; }
        transaction.update(reference, { status: 'cancelled', cancelledBy: req.user.uid, updatedAt: FieldValue.serverTimestamp() });
        addAudit(transaction, actorOf(req), 'booking.cancelled', id, { override: req.body.override === true });
      });
    } else if (kind === 'sos') {
      if (!['acknowledged', 'resolved'].includes(req.body.status) || (req.body.adminNotes !== undefined && (typeof req.body.adminNotes !== 'string' || req.body.adminNotes.length > 5000))) return res.status(400).json({ message: 'Invalid SOS alert fields.' });
      update = { status: req.body.status, ...(req.body.adminNotes !== undefined ? { adminNotes: req.body.adminNotes } : {}), handledBy: req.user.email || req.user.uid, handledAt: FieldValue.serverTimestamp() };
    } else if (kind === 'reports') {
      if (!['Pending', 'Under Review', 'Resolved', 'Dismissed'].includes(req.body.status) || !['adminNotes', 'resolution'].every(field => typeof req.body[field] === 'string' && req.body[field].length <= 5000)) return res.status(400).json({ message: 'Invalid report fields.' });
      if (req.body.adminAction && req.body.adminAction !== 'No Action') return res.status(400).json({ message: 'Manage account restrictions through User Management.' });
      update = { status: req.body.status.toLowerCase().replace(/ /g, '_'), adminNotes: req.body.adminNotes, resolution: req.body.resolution, adminAction: 'No Action', reviewedBy: req.user.uid };
    } else {
      update = categoryFields({ ...snapshot.data(), status: title(snapshot.data().status), ...req.body });
      if (!update) return res.status(400).json({ message: 'Invalid category fields.' });
    }
    if (update) {
      const batch = db.batch();
      batch.update(reference, { ...update, updatedAt: FieldValue.serverTimestamp() });
      if (kind === 'users' && update.fullName) {
        for (const name of ['public_profiles', 'worker_profiles']) {
          const projection = db.collection(name).doc(id);
          if ((await projection.get()).exists) batch.update(projection, { fullName: update.fullName, updatedAt: FieldValue.serverTimestamp() });
        }
      }
      addAudit(batch, actorOf(req), `${kind}.updated`, id, { fields: Object.keys(update), status: update.status || update.accountStatus || '' });
      await batch.commit();
    }
    res.json({ item: normalize(kind, await reference.get()) });
  } catch (error) { if (error.status) return res.status(error.status).json({ message: error.message }); next(error); }
});
router.delete('/categories/:id', async (req, res, next) => {
  try {
    readCache.clear(); // The in-use check below must not rely on shared data.
    const item = (await categories()).find(category => category.id === req.params.id);
    if (!item) return res.sendStatus(404);
    if (item.workerCount || item.bookingCount) return res.status(409).json({ message: 'Category is in use. Deactivate it instead.' });
    const batch = db.batch();
    batch.delete(db.collection('service_categories').doc(item.id));
    addAudit(batch, actorOf(req), 'category.deleted', item.id, {});
    await batch.commit();
    res.json({ success: true });
  } catch (error) { next(error); }
});
module.exports = router;
