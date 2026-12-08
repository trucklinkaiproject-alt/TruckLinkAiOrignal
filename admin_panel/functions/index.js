/**
 * TruckLink AI – Admin Cloud Functions (v2)
 *
 * Hardened:
 * - Node 20 runtime (see package.json engines.node)
 * - firebase-functions v2 onCall API
 * - Caller verified via custom claim, NOT just Admins collection presence
 * - deleteAuthUser restricted to superadmin, cannot self-delete, writes audit log
 * - setAdminClaim also writes email + displayName to Admins doc
 * - sendBroadcastNotification moved server-side (batched writes, admin-only)
 * - Audit logs use real caller UID
 */

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const admin = require('firebase-admin');

if (!admin.apps.length) {
  admin.initializeApp();
}

const db = admin.firestore();
const auth = admin.auth();

// ─── Helper: verify caller is admin via custom claim ────────────────────────
async function requireAdmin(authContext) {
  if (!authContext) {
    throw new HttpsError('unauthenticated', 'Authentication required.');
  }
  // Verify claim from token — not from Firestore doc (prevents TOCTOU)
  if (!authContext.token || authContext.token.admin !== true) {
    throw new HttpsError('permission-denied', 'Caller does not have admin privileges.');
  }
  return authContext.uid;
}

async function requireSuperAdmin(authContext) {
  const callerUid = await requireAdmin(authContext);
  if (authContext.token.role !== 'superadmin') {
    throw new HttpsError('permission-denied', 'Only superadmin can perform this action.');
  }
  return callerUid;
}

// ─── Helper: write audit log ─────────────────────────────────────────────────
async function writeAuditLog(callerUid, callerEmail, action, targetCollection, targetId, details = {}) {
  try {
    await db.collection('AuditLogs').add({
      adminId: callerUid,
      adminEmail: callerEmail || '',
      action,
      targetCollection,
      targetId,
      timestamp: admin.firestore.FieldValue.serverTimestamp(),
      details,
    });
  } catch (err) {
    console.error('[AuditLog] Failed to write audit log:', err);
  }
}

/**
 * setAdminClaim
 * Assigns Firebase Auth custom claims and creates/updates the Admins doc.
 * Restricted to superadmin callers.
 */
exports.setAdminClaim = onCall({ enforceAppCheck: false }, async (request) => {
  const callerUid = await requireSuperAdmin(request.auth);
  const callerEmail = request.auth.token.email || '';

  const { targetUid, role, email, displayName } = request.data;

  if (!targetUid || typeof targetUid !== 'string' || targetUid.trim() === '') {
    throw new HttpsError('invalid-argument', 'targetUid is required and must be a non-empty string.');
  }
  if (!['admin', 'moderator', 'superadmin'].includes(role || 'admin')) {
    throw new HttpsError('invalid-argument', 'role must be one of: admin, moderator, superadmin.');
  }

  const assignedRole = role || 'admin';

  // Set custom claims on the target user
  await auth.setCustomUserClaims(targetUid, {
    admin: true,
    role: assignedRole,
  });

  // Create or update the Admins doc
  await db.collection('Admins').doc(targetUid).set({
    uid: targetUid,
    email: email || '',
    displayName: displayName || 'Admin User',
    role: assignedRole,
    status: 'active',
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  }, { merge: true });

  await writeAuditLog(callerUid, callerEmail, 'SET_ADMIN_CLAIM', 'Admins', targetUid, {
    role: assignedRole,
    email,
  });

  return { success: true, message: `Admin privileges (${assignedRole}) granted to ${targetUid}` };
});

/**
 * deleteAuthUser
 * Securely deletes a Firebase Auth user account.
 * Restricted to superadmin. Cannot delete self.
 * Writes audit log.
 * Also deletes the Admins doc if one exists.
 */
exports.deleteAuthUser = onCall({ enforceAppCheck: false }, async (request) => {
  const callerUid = await requireSuperAdmin(request.auth);
  const callerEmail = request.auth.token.email || '';

  const { uid } = request.data;

  if (!uid || typeof uid !== 'string' || uid.trim() === '') {
    throw new HttpsError('invalid-argument', 'Target uid is required and must be a non-empty string.');
  }

  if (uid === callerUid) {
    throw new HttpsError('failed-precondition', 'You cannot delete your own account.');
  }

  // Delete Auth account
  await auth.deleteUser(uid);

  // Clean up Admins doc if it exists
  const adminDocRef = db.collection('Admins').doc(uid);
  const adminSnap = await adminDocRef.get();
  if (adminSnap.exists) {
    await adminDocRef.delete();
  }

  await writeAuditLog(callerUid, callerEmail, 'AUTH_USER_DELETED', 'Auth', uid, {
    note: 'Auth account and Admins doc deleted',
  });

  return { success: true, message: `Auth account ${uid} deleted successfully.` };
});

/**
 * deleteUserProfile
 * Server-side deletion of a User/Broker/Driver profile including subcollections.
 * Restricted to admin callers.
 */
exports.deleteUserProfile = onCall({ enforceAppCheck: false }, async (request) => {
  const callerUid = await requireAdmin(request.auth);
  const callerEmail = request.auth.token.email || '';

  const { uid, role } = request.data;

  if (!uid || !role) {
    throw new HttpsError('invalid-argument', 'uid and role are required.');
  }
  if (!['User', 'Broker', 'Driver'].includes(role)) {
    throw new HttpsError('invalid-argument', 'role must be one of: User, Broker, Driver.');
  }

  // Define subcollections per role
  const subcollectionsByRole = {
    User: ['Requests', 'Notifications', 'fcmTokens'],
    Broker: ['IncomingRequests', 'DriverNetwork', 'Reviews', 'Notifications', 'fcmTokens'],
    Driver: ['ReceivedOffers', 'DriverTrips', 'Reviews', 'Notifications', 'fcmTokens'],
  };

  const subcollections = subcollectionsByRole[role] || [];
  const batch = db.batch();

  // Delete subcollection docs (Firestore does not auto-delete subcollections)
  for (const sub of subcollections) {
    const subRef = db.collection(role).doc(uid).collection(sub);
    const subSnap = await subRef.limit(500).get();
    subSnap.docs.forEach((d) => batch.delete(d.ref));
  }

  // Delete root doc
  const rootRef = db.collection(role).doc(uid);
  batch.delete(rootRef);

  await batch.commit();

  // Delete Auth account
  try {
    await auth.deleteUser(uid);
  } catch (authErr) {
    console.warn(`[deleteUserProfile] Auth delete failed for ${uid}:`, authErr.message);
  }

  await writeAuditLog(callerUid, callerEmail, `${role.toUpperCase()}_PROFILE_DELETED`, role, uid, {
    subcollectionsDeleted: subcollections,
  });

  return { success: true, message: `${role} profile ${uid} and subcollections deleted.` };
});

/**
 * sendBroadcastNotification
 * Server-side fan-out broadcast to all users/brokers/drivers.
 * Restricted to admin callers. Uses batched writes.
 */
exports.sendBroadcastNotification = onCall({ enforceAppCheck: false }, async (request) => {
  const callerUid = await requireAdmin(request.auth);
  const callerEmail = request.auth.token.email || '';

  const { title, message, targetAudience } = request.data;

  if (!title || !message) {
    throw new HttpsError('invalid-argument', 'title and message are required.');
  }
  if (!['all', 'users', 'brokers', 'drivers'].includes(targetAudience)) {
    throw new HttpsError('invalid-argument', 'targetAudience must be one of: all, users, brokers, drivers.');
  }

  // Record broadcast in SystemNotifications
  const notifDocRef = await db.collection('SystemNotifications').add({
    title,
    message,
    targetAudience,
    sentBy: callerEmail,
    sentByUid: callerUid,
    sentAt: admin.firestore.FieldValue.serverTimestamp(),
    status: 'sent',
  });

  const rolesToTarget = [];
  if (targetAudience === 'all') rolesToTarget.push('User', 'Broker', 'Driver');
  else if (targetAudience === 'users') rolesToTarget.push('User');
  else if (targetAudience === 'brokers') rolesToTarget.push('Broker');
  else if (targetAudience === 'drivers') rolesToTarget.push('Driver');

  let totalSent = 0;

  for (const role of rolesToTarget) {
    const snap = await db.collection(role).get();
    const docs = snap.docs;

    // Write in batches of 500
    for (let i = 0; i < docs.length; i += 500) {
      const batch = db.batch();
      const chunk = docs.slice(i, i + 500);
      chunk.forEach((recDoc) => {
        const notifId = `broadcast_${notifDocRef.id}_${recDoc.id}`;
        const notifRef = db.collection(role).doc(recDoc.id).collection('Notifications').doc(notifId);
        batch.set(notifRef, {
          id: notifId,
          title,
          body: message,
          subtitle: message,
          type: 'admin_broadcast',
          order_id: '',
          order_no: '',
          chat_id: '',
          sender_id: callerUid,
          sender_name: 'TruckLink AI Admin',
          recipient_id: recDoc.id,
          recipient_role: role,
          is_read: false,
          timestamp: admin.firestore.FieldValue.serverTimestamp(),
          created_at: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        totalSent++;
      });
      await batch.commit();
    }
  }

  await writeAuditLog(callerUid, callerEmail, 'BROADCAST_NOTIFICATION_SENT', 'SystemNotifications', notifDocRef.id, {
    title,
    targetAudience,
    totalSent,
  });

  return { success: true, notificationId: notifDocRef.id, totalSent };
});


/**
 * createShipperAccount
 * Securely creates a Firebase Auth Shipper/User account (emailVerified: true)
 * and its corresponding Firestore User/{uid} document without signing out the Admin.
 */
exports.createShipperAccount = onCall({ enforceAppCheck: false }, async (request) => {
  const callerUid = await requireAdmin(request.auth);
  const callerEmail = request.auth.token.email || '';

  const { name, email, phone, password, generatePassword } = request.data || {};
  const trimmedName = typeof name === 'string' ? name.trim() : '';
  const trimmedEmail = typeof email === 'string' ? email.trim().toLowerCase() : '';
  const trimmedPhone = typeof phone === 'string' ? phone.trim() : '';

  if (!trimmedName || !trimmedEmail || !trimmedPhone) {
    throw new HttpsError('invalid-argument', 'Full name, email, and phone number are required.');
  }

  let effectivePassword = typeof password === 'string' ? password : '';
  let temporaryPassword = null;
  if (generatePassword || !effectivePassword) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789!@#$';
    effectivePassword = Array.from({ length: 12 }, () => chars[Math.floor(Math.random() * chars.length)]).join('');
    temporaryPassword = effectivePassword;
  } else if (effectivePassword.length < 8) {
    throw new HttpsError('invalid-argument', 'Password must be at least 8 characters long.');
  }

  let userRecord;
  try {
    userRecord = await auth.createUser({
      email: trimmedEmail,
      password: effectivePassword,
      displayName: trimmedName,
      emailVerified: true,
    });
  } catch (err) {
    if (err && err.code === 'auth/email-already-exists') {
      throw new HttpsError('already-exists', 'An account with this email address already exists.');
    }
    throw new HttpsError('internal', err?.message || 'Failed to create Firebase Auth user.');
  }

  await db.collection('User').doc(userRecord.uid).set({
    uid: userRecord.uid,
    user_id: userRecord.uid,
    name: trimmedName,
    email: trimmedEmail,
    phone: trimmedPhone,
    role: 'User',
    status: 'active',
    email_verified: true,
    admin_created: true,
    created_by: callerUid,
    created_at: admin.firestore.FieldValue.serverTimestamp(),
    updated_at: admin.firestore.FieldValue.serverTimestamp(),
  }, { merge: true });

  await writeAuditLog(callerUid, callerEmail, 'CREATE_SHIPPER', 'User', userRecord.uid, {
    name: trimmedName,
    email: trimmedEmail,
    admin_created: true,
  });

  return {
    success: true,
    uid: userRecord.uid,
    role: 'User',
    email: trimmedEmail,
    email_verified: true,
    temporary_password: temporaryPassword,
    message: `Shipper account created for ${trimmedName} (${trimmedEmail}).`,
  };
});

/**
 * cleanupStaleDriverPresence
 * Scheduled Cloud Function running every 2 minutes to detect unexpectedly
 * terminated or disconnected Driver sessions whose heartbeat (last_heartbeat,
 * last_seen, or last_location_update) is older than 120 seconds.
 *
 * Preserves active 'on_ride' assignment states while marking stale connections
 * offline across both Driver and linked Broker/DriverNetwork documents.
 */
const STALE_DRIVER_HEARTBEAT_MS = 120 * 1000;

function parseFirestoreTimestampMs(raw) {
  if (!raw) return null;
  if (typeof raw === 'number' && Number.isFinite(raw)) return raw;
  if (raw instanceof Date) return raw.getTime();
  if (typeof raw.toMillis === 'function') return raw.toMillis();
  if (typeof raw.seconds === 'number') return raw.seconds * 1000;
  if (typeof raw === 'string') {
    const parsed = Date.parse(raw);
    return Number.isNaN(parsed) ? null : parsed;
  }
  return null;
}

exports.cleanupStaleDriverPresence = onSchedule(
  { schedule: 'every 2 minutes', retryCount: 0 },
  async () => {
    const [onlineFlagSnap, availOnlineSnap] = await Promise.all([
      db.collection('Driver').where('is_online', '==', true).get(),
      db.collection('Driver').where('availability_status', '==', 'online').get(),
    ]);

    const candidates = new Map();
    for (const doc of onlineFlagSnap.docs) candidates.set(doc.id, doc);
    for (const doc of availOnlineSnap.docs) candidates.set(doc.id, doc);

    if (candidates.size === 0) return null;

    const nowMs = Date.now();
    const staleWrites = [];

    for (const [driverId, docSnap] of candidates.entries()) {
      const data = docSnap.data() || {};
      const hbCandidates = [
        parseFirestoreTimestampMs(data.last_heartbeat),
        parseFirestoreTimestampMs(data.last_seen),
        parseFirestoreTimestampMs(data.last_location_update),
      ].filter((ms) => ms !== null);

      const latestHbMs =
        hbCandidates.length > 0
          ? Math.max(...hbCandidates)
          : parseFirestoreTimestampMs(data.updated_at);

      if (latestHbMs !== null && nowMs - latestHbMs <= STALE_DRIVER_HEARTBEAT_MS) {
        continue;
      }

      const avail = String(data.availability_status || '').toLowerCase().trim();
      const isOnRide =
        avail === 'on_ride' ||
        data.has_active_ride === true ||
        Boolean(String(data.current_order_id || '').trim());

      const updatePayload = isOnRide
        ? {
            is_online: false,
            gps_status: 'connection_lost',
            stale_timeout_at: admin.firestore.FieldValue.serverTimestamp(),
            updated_at: admin.firestore.FieldValue.serverTimestamp(),
          }
        : {
            is_online: false,
            tracking_enabled: false,
            availability_status: 'offline',
            vehicle_available: false,
            gps_status: 'offline',
            stale_timeout_at: admin.firestore.FieldValue.serverTimestamp(),
            updated_at: admin.firestore.FieldValue.serverTimestamp(),
          };

      staleWrites.push({
        driverId,
        brokerId: String(data.broker_id || data.brokerId || '').trim(),
        payload: updatePayload,
      });
    }

    for (let i = 0; i < staleWrites.length; i += 200) {
      const batch = db.batch();
      const chunk = staleWrites.slice(i, i + 200);
      for (const item of chunk) {
        batch.set(db.collection('Driver').doc(item.driverId), item.payload, {
          merge: true,
        });
        if (item.brokerId) {
          batch.set(
            db
              .collection('Broker')
              .doc(item.brokerId)
              .collection('DriverNetwork')
              .doc(item.driverId),
            item.payload,
            { merge: true }
          );
        }
      }
      await batch.commit();
    }

    return null;
  }
);
