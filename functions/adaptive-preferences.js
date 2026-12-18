'use strict';

function validatePreferences(data) {
  if (!data || typeof data !== 'object' || Array.isArray(data) ||
      !['detail,format', 'answerLanguage,detail,format,learning']
        .includes(Object.keys(data).sort().join(',')) ||
      !['brief', 'balanced', 'detailed'].includes(data.detail) ||
      !['paragraphs', 'steps'].includes(data.format)) {
    throw new TypeError('Invalid preferences');
  }
  const result = {detail: data.detail, format: data.format};
  if (Object.hasOwn(data, 'answerLanguage')) {
    if (!['app', 'tr', 'en', 'ar'].includes(data.answerLanguage) ||
        !['balanced', 'examples', 'concepts'].includes(data.learning)) {
      throw new TypeError('Invalid preferences');
    }
    return {...result, answerLanguage: data.answerLanguage, learning: data.learning};
  }
  return result;
}

module.exports = {validatePreferences};

const {createHash} = require('node:crypto');
function closedRef(db, uid) {
  const id = createHash('sha256').update('adaptive:v1:' + uid).digest('hex');
  return db.collection('adaptiveClosed').doc(id);
}

async function removePersonalData(db, uid) {
  const batch = db.batch();
  batch.set(closedRef(db, uid), {closed: true});
  for (const collection of ['adaptivePreferences', 'adaptiveCorrectionQuota']) {
    batch.delete(db.collection(collection).doc(uid));
  }
  await batch.commit();
}

async function changeSettings(db, uid, data, ErrorType) {
  const fail = () => {
    throw new ErrorType('invalid-argument', 'Invalid preferences.');
  };
  const fields = Object.keys(data ?? {}).sort().join(',');
  const action = data?.action;
  const reading = action === 'read' && fields === 'action';
  const saving = action === 'save' && fields === 'action,expectedRevision,preferences';
  const deleting = action === 'delete' && fields === 'action,expectedRevision';
  if (!reading && ((!saving && !deleting) ||
    !Number.isSafeInteger(data.expectedRevision) || data.expectedRevision < 0)) fail();
  let preferences = null;
  if (saving) {
    try {
      preferences = validatePreferences(data.preferences);
    } catch {
      fail();
    }
  }
  return db.runTransaction(async (tx) => {
    if ((await tx.get(closedRef(db, uid))).exists) {
      throw new ErrorType('permission-denied', 'Account closed.');
    }
    const ref = db.collection('adaptivePreferences').doc(uid);
    const current = (await tx.get(ref)).data();
    const revision = current?.revision ?? 0;
    if (reading) {
      return {revision, preferences: current?.preferences ?? null};
    }
    if (revision !== data.expectedRevision) {
      throw new ErrorType('aborted', 'Settings changed.');
    }
    // A tombstone has no preference values. Old offline edits cannot resurrect them.
    const next = {revision: revision + 1, preferences};
    tx.set(ref, next);
    return next;
  });
}

module.exports = {validatePreferences, changeSettings, removePersonalData, closedRef};

