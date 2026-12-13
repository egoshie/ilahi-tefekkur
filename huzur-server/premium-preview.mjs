// Preview only: a verified Apple transaction is necessary but not sufficient
// for production entitlement. Reconciliation and notifications are mandatory.
import { randomUUID } from 'node:crypto';

export const BUNDLE_ID = 'com.ilahi.tefekkur.ilahiTefekkur';
export const PRODUCTS = Object.freeze({
  'com.ilahi.tefekkur.monthly': 'Auto-Renewable Subscription',
  'com.ilahi.tefekkur.annual': 'Auto-Renewable Subscription',
  'com.ilahi.tefekkur.lifetime_access': 'Non-Consumable',
});
const uuid = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i;
const txId = v => typeof v === 'string' && /^[0-9]{1,30}$/.test(v);
const timestamp = v => Number.isSafeInteger(v) && v > 0;

export class PremiumError extends Error {
  constructor(status, code) {
    super(code);
    this.status = status;
    this.code = code;
  }
}
const fail = (status, code) => { throw new PremiumError(status, code); };

// Dependency is provided by trusted server configuration. Do not implement
// certificate chain validation by hand. Use Apple's SignedDataVerifier with
// pinned Apple roots, online checks and Sandbox only for this preview.
export function appleSandboxVerifier({ SignedDataVerifier, rootCertificates }) {
  if (typeof SignedDataVerifier !== 'function' ||
      !Array.isArray(rootCertificates) || rootCertificates.length === 0 ||
      !rootCertificates.every(c => Buffer.isBuffer(c) && c.length > 0)) {
    throw new TypeError('Apple verification configuration required');
  }
  const verifier = new SignedDataVerifier(rootCertificates, true, 'Sandbox', BUNDLE_ID);
  return signed => verifier.verifyAndDecodeTransaction(signed);
}

export function createPremiumPreview({ store, verifySigned, now = Date.now }) {
  if (typeof verifySigned !== 'function') throw new TypeError('Verified Apple adapter required');
  const db = store.db;
  db.exec(`
    CREATE TABLE IF NOT EXISTS preview_purchase_accounts (
      uid TEXT PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
      token TEXT NOT NULL UNIQUE
    );
    CREATE TABLE IF NOT EXISTS preview_purchase_owners (
      original_id TEXT PRIMARY KEY,
      uid TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE
    );
    CREATE TABLE IF NOT EXISTS preview_purchase_transactions (
      tx_id TEXT PRIMARY KEY,
      original_id TEXT NOT NULL REFERENCES preview_purchase_owners(original_id) ON DELETE CASCADE,
      product_id TEXT NOT NULL, purchase_at INTEGER NOT NULL,
      expires_at INTEGER, revoked_at INTEGER, signed_at INTEGER NOT NULL
    );
    CREATE INDEX IF NOT EXISTS preview_purchase_chain ON preview_purchase_transactions(original_id,purchase_at);
  `);
  function accountToken(uid) {
    if (!db.prepare('SELECT 1 FROM accounts WHERE id=?').get(uid)) fail(401,'authentication_required');
    return store.transaction(() => {
      db.prepare('INSERT OR IGNORE INTO preview_purchase_accounts VALUES (?,?)').run(uid,randomUUID());
      return db.prepare('SELECT token FROM preview_purchase_accounts WHERE uid=?').get(uid).token;
    });
  }

  // This status is deliberately informational. It is never connected to
  // production authorization or premium AI access.
  function status(uid) {
    const rows = db.prepare(`SELECT t.* FROM preview_purchase_transactions t
      JOIN preview_purchase_owners o ON o.original_id=t.original_id
      WHERE o.uid=? AND t.revoked_at IS NULL AND
      (t.expires_at IS NULL OR t.expires_at>?)
      AND NOT EXISTS (SELECT 1 FROM preview_purchase_transactions newer
        WHERE newer.original_id=t.original_id AND
        (newer.purchase_at>t.purchase_at OR
          (newer.purchase_at=t.purchase_at AND newer.tx_id<>t.tx_id)))
      ORDER BY (t.expires_at IS NULL) DESC,t.expires_at DESC,t.signed_at DESC`).all(uid,now());
    const row=rows[0];
    return {preview_only:true,is_premium:false,
      candidate_active:Boolean(row),product_id:row?.product_id??null,
      expires_at:row?.expires_at??null};
  }

  async function record(uid, signed) {
    if (typeof signed !== 'string' || signed.length > 18000 ||
        !/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(signed)) fail(400,'invalid_signed_transaction');
    let v;
    try { v=await verifySigned(signed); } catch { fail(401,'unverified_transaction'); }
    if (!v || v.bundleId!==BUNDLE_ID || v.environment!=='Sandbox' ||
        !Object.hasOwn(PRODUCTS,v.productId) || v.type!==PRODUCTS[v.productId] ||
        v.inAppOwnershipType!=='PURCHASED' || !txId(v.transactionId) ||
        !txId(v.originalTransactionId) || !timestamp(v.signedDate) ||
        !timestamp(v.purchaseDate) || v.signedDate>now()+60_000 ||
        v.purchaseDate>v.signedDate+60_000 || v.isUpgraded===true ||
        (v.revocationDate!=null && (!timestamp(v.revocationDate)||v.revocationDate>now()+60_000))) {
      fail(400,'invalid_transaction_claims');
    }
    const lifetime=PRODUCTS[v.productId]==='Non-Consumable';
    if (lifetime ? v.expiresDate!=null : (!timestamp(v.expiresDate)||v.expiresDate<=v.purchaseDate)) {
      fail(400,'invalid_expiration');
    }
    // Missing tokens can only continue an existing, server-owned purchase.
    // Check and update under one transaction. A caller cannot transfer ownership.
    return store.transaction(()=>{
      const owner=db.prepare('SELECT uid FROM preview_purchase_owners WHERE original_id=?').get(v.originalTransactionId);
      if(owner && owner.uid!==uid) fail(409,'purchase_already_bound');
      if(v.appAccountToken==null) {
        if(!owner) fail(409,'legacy_claim_requires_review');
      } else {
        const token=db.prepare('SELECT token FROM preview_purchase_accounts WHERE uid=?').get(uid)?.token;
        if(typeof v.appAccountToken!=='string' || !uuid.test(v.appAccountToken) ||
            !token || v.appAccountToken.toLowerCase()!==token.toLowerCase()) fail(403,'purchase_account_mismatch');
      }
      const old=db.prepare('SELECT * FROM preview_purchase_transactions WHERE tx_id=?').get(v.transactionId);
      if(old && (old.original_id!==v.originalTransactionId||old.product_id!==v.productId||old.purchase_at!==v.purchaseDate)) fail(409,'transaction_conflict');
      db.prepare('INSERT OR IGNORE INTO preview_purchase_owners VALUES (?,?)').run(v.originalTransactionId,uid);
      // A revoked receipt cannot be resurrected by replaying an earlier JWS.
      if(!old || (v.signedDate>=old.signed_at && (old.revoked_at===null || v.revocationDate!=null))) {
        db.prepare(`INSERT INTO preview_purchase_transactions VALUES (?,?,?,?,?,?,?)
          ON CONFLICT(tx_id) DO UPDATE SET expires_at=excluded.expires_at,
            revoked_at=excluded.revoked_at,signed_at=excluded.signed_at`)
          .run(v.transactionId,v.originalTransactionId,v.productId,v.purchaseDate,v.expiresDate??null,v.revocationDate??null,v.signedDate);
      }
      return status(uid);
    });
  }
  return {accountToken,record,status};
}
