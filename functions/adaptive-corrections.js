'use strict';

// Stable topic IDs mirror TopicPassages; the bundled edition is immutable.
// This module accepts no free text, question, answer, personal data or URL.
const {closedRef} = require('./adaptive-preferences');
const counts = [
  7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128,
  111, 110, 98, 135, 112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73,
  54, 45, 83, 182, 88, 75, 85, 54, 53, 89, 59, 37, 35, 38, 29, 18, 45, 60,
  49, 62, 55, 78, 96, 29, 22, 24, 13, 14, 11, 11, 18, 12, 12, 30, 52, 52,
  44, 28, 28, 20, 56, 40, 31, 50, 40, 46, 42, 29, 19, 36, 25, 22, 17,
  19, 26, 30, 20, 15, 21, 11, 8, 8, 19, 5, 8, 8, 11, 11, 8, 3, 9, 5,
  4, 7, 3, 6, 3, 5, 4, 5, 6,
];
const edition = 'tanzil-uthmani:0df03e1d6da4fc8138208fec1688f2b416f0dd4ebbd514179f3e5e0fbaf4195f';
const validTopic = (n) => Number.isInteger(n) && n >= 0 && n < 16;
const validRef = (chapter, verse) => Number.isInteger(chapter) &&
  chapter >= 1 && chapter <= counts.length &&
  Number.isInteger(verse) && verse >= 1 && verse <= counts[chapter - 1];
const keys = (data, expected) => data && typeof data === 'object' &&
  !Array.isArray(data) && Object.keys(data).sort().join(',') === expected;
const validId = (value) => typeof value === 'string' &&
  value.length === 20 && /^[A-Za-z0-9]+$/.test(value);

function suggestion(data) {
  if (!keys(data, 'action,chapter,consent,topic,verse') ||
      data.action !== 'submit' || data.consent !== true ||
      !validTopic(data.topic) || !validRef(data.chapter, data.verse)) {
    throw new TypeError('Invalid correction');
  }
  return {topic: data.topic, chapter: data.chapter, verse: data.verse, edition};
}

function approvedRefs(previous, proposal) {
  if (!validTopic(proposal.topic) || !validRef(proposal.chapter, proposal.verse) ||
      proposal.edition !== edition) throw new TypeError('Invalid evidence');
  const ref = {chapter: proposal.chapter, verse: proposal.verse};
  return [ref, ...previous.filter((r) =>
    r.chapter !== ref.chapter || r.verse !== ref.verse)].slice(0, 4);
}

async function correctionHandler(db, data, uid, reviewer, HttpsError) {
  const fail = (code, message) => {
    throw new HttpsError(code, message);
  };
  const proposals = db.collection('adaptiveCorrectionProposals');
  const heads = db.collection('adaptiveCorrectionCatalog');
  if (keys(data, 'action') && data.action === 'read') {
    const snap = await heads.limit(16).get();
    return {topics: snap.docs.filter((doc) => {
      const d = doc.data();
      return d.edition === edition && d.verified === true && d.active === true;
    }).map((doc) => {
      const d = doc.data();
      return {topic: d.topic, refs: d.refs, revision: d.revision};
    })};
  }
  if (data?.action === 'submit') {
    let entry;
    try {
      entry = suggestion(data);
    } catch {
      return fail('invalid-argument', 'Invalid correction.');
    }
    const quota = db.collection('adaptiveCorrectionQuota').doc(uid);
    const proposal = proposals.doc();
    const now = new Date();
    const day = now.toISOString().slice(0, 10);
    await db.runTransaction(async (tx) => {
      if ((await tx.get(closedRef(db, uid))).exists) fail('permission-denied', 'Account closed.');
      const snap = await tx.get(quota);
      const old = snap.data();
      const used = old?.day === day ? old.used : 0;
      if (used >= 3) fail('resource-exhausted', 'Daily submission limit.');
      tx.set(quota, {day, used: used + 1});
      // No user identity is stored in the proposal or public catalog.
      tx.create(proposal, {...entry, status: 'pending', createdAt: now});
    });
    return {submitted: true};
  }
  if (!reviewer) return fail('permission-denied', 'Reviewer required.');
  if (keys(data, 'action') && data.action === 'pending') {
    const snap = await proposals.where('status', '==', 'pending').limit(50).get();
    return {proposals: snap.docs.map((doc) => ({id: doc.id, ...doc.data()}))};
  }
  if (keys(data, 'action,topic') && data.action === 'history' && validTopic(data.topic)) {
    const snap = await heads.doc(String(data.topic)).collection('revisions')
      .orderBy('revision', 'desc').limit(30).get();
    return {revisions: snap.docs.map((doc) => {
      const row = doc.data();
      return {revision: row.revision, refs: row.refs, operation: row.operation};
    })};
  }
  if (keys(data, 'action,id') && data.action === 'reject' && validId(data.id)) {
    await db.runTransaction(async (tx) => {
      const ref = proposals.doc(data.id);
      const snap = await tx.get(ref);
      if (snap.data()?.status !== 'pending') fail('failed-precondition', 'Not pending.');
      tx.update(ref, {status: 'rejected', reviewedAt: new Date()});
    });
    return {rejected: true};
  }
  if (keys(data, 'action,expectedRevision,id,verified') && data.action === 'approve' &&
      validId(data.id) && data.verified === true &&
      Number.isInteger(data.expectedRevision) && data.expectedRevision >= 0) {
    return db.runTransaction(async (tx) => {
      const ref = proposals.doc(data.id);
      const p = (await tx.get(ref)).data();
      if (p?.status !== 'pending' || !validTopic(p.topic)) {
        return fail('failed-precondition', 'Not pending.');
      }
      const head = heads.doc(String(p.topic));
      const old = (await tx.get(head)).data();
      const revision = old?.revision ?? 0;
      if (revision !== data.expectedRevision) fail('aborted', 'Catalog changed.');
      const next = {topic: p.topic, revision: revision + 1,
        verified: true, active: true, refs: approvedRefs(old?.refs ?? [], p), edition};
      tx.create(head.collection('revisions').doc(String(next.revision)),
        {...next, proposalId: data.id, reviewedAt: new Date(), operation: 'approve'});
      tx.set(head, next);
      tx.update(ref, {status: 'approved', reviewedAt: new Date()});
      return {revision: next.revision};
    });
  }
  if (keys(data, 'action,expectedRevision,target,topic') && data.action === 'rollback' &&
      validTopic(data.topic) && Number.isInteger(data.expectedRevision) &&
      Number.isInteger(data.target) && data.target >= 0 &&
      data.target < data.expectedRevision) {
    return db.runTransaction(async (tx) => {
      const head = heads.doc(String(data.topic));
      const old = (await tx.get(head)).data();
      if (!old || old.revision !== data.expectedRevision) fail('aborted', 'Catalog changed.');
      const target = data.target === 0 ? {refs: []}
        : (await tx.get(head.collection('revisions').doc(String(data.target)))).data();
      if (data.target > 0 && (!target?.verified || target.edition !== edition)) {
        fail('failed-precondition', 'Unverified source.');
      }
      if (!target || !Array.isArray(target.refs)) fail('not-found', 'Revision missing.');
      const next = {topic: data.topic, refs: target.refs, verified: true,
        active: target.refs.length > 0, revision: old.revision + 1, edition};
      tx.create(head.collection('revisions').doc(String(next.revision)),
        {...next, target: data.target, operation: 'rollback', reviewedAt: new Date()});
      tx.set(head, next);
      return {revision: next.revision};
    });
  }
  return fail('invalid-argument', 'Invalid operation.');
}

module.exports = {suggestion, approvedRefs, validRef, correctionHandler};
