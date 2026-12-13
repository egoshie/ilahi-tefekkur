import test from 'node:test';
import assert from 'node:assert/strict';
import { HuzurStore } from '../store.mjs';
import { BUNDLE_ID, createPremiumPreview, appleSandboxVerifier } from '../premium-preview.mjs';

function fixture(t) {
  let clock=1_800_000_000_000;
  const now=()=>clock;
  const store=new HuzurStore(':memory:',{now});
  t.after(()=>store.close());
  const a=store.accountForVerifiedAppleSubject('test-a');
  const b=store.accountForVerifiedAppleSubject('test-b');
  let claims;
  const premium=createPremiumPreview({store,now,verifySigned:async()=>claims});
  const token=premium.accountToken(a);
  premium.accountToken(b);
  const base={bundleId:BUNDLE_ID,environment:'Sandbox',productId:'com.ilahi.tefekkur.monthly',
    type:'Auto-Renewable Subscription',inAppOwnershipType:'PURCHASED',transactionId:'100',
    originalTransactionId:'100',signedDate:clock,purchaseDate:clock-1000,expiresDate:clock+60000,appAccountToken:token};
  const record=(uid=a,extra={})=>{claims={...base,...extra};return premium.record(uid,'a.b.c');};
  return {premium,a,b,base,record,tick:ms=>{clock+=ms;}};
}

test('Stable account token and verified candidate never enables production access',async t=>{
  const {premium,a,b,record}=fixture(t);
  assert.equal(premium.accountToken(a),premium.accountToken(a));
  assert.notEqual(premium.accountToken(a),premium.accountToken(b));
  const v=await record();
  assert.equal(v.candidate_active,true);
  assert.equal(v.is_premium,false);
  assert.equal((await record()).candidate_active,true);
});
test('Other accounts, legacy claims and invalid product or environment fail closed',async t=>{
  const {premium,a,b,record}=fixture(t);
  await assert.rejects(record(b),{code:'purchase_account_mismatch'});
  await assert.rejects(record(a,{appAccountToken:undefined}),{code:'legacy_claim_requires_review'});
  await assert.rejects(record(a,{productId:'unknown'}),{code:'invalid_transaction_claims'});
  await assert.rejects(record(a,{environment:'Production'}),{code:'invalid_transaction_claims'});
  await record();
  await assert.rejects(record(b,{appAccountToken:premium.accountToken(b)}),{code:'purchase_already_bound'});
});
test('Expired subscription loses candidate access; renewal restores it',async t=>{
  const {premium,a,base,record,tick}=fixture(t);
  await record();
  tick(60000);
  assert.equal(premium.status(a).candidate_active,false);
  await record(a,{transactionId:'101',purchaseDate:base.expiresDate,signedDate:base.expiresDate,expiresDate:base.expiresDate+60000});
  assert.equal(premium.status(a).candidate_active,true);
});
test('Lifetime refund remains revoked even after older receipt replay',async t=>{
  const {a,base,record,tick}=fixture(t);
  const lifetime={productId:'com.ilahi.tefekkur.lifetime_access',type:'Non-Consumable',expiresDate:undefined};
  assert.equal((await record(a,lifetime)).candidate_active,true);
  tick(1000);
  assert.equal((await record(a,{...lifetime,signedDate:base.signedDate+1000,revocationDate:base.signedDate+1000})).candidate_active,false);
  assert.equal((await record(a,lifetime)).candidate_active,false);
});
test('Official verifier adapter requires trusted roots and uses online checks',async()=>{
  const root=Buffer.from('fake-root-only-for-test');
  class FakeVerifier {
    constructor(roots,online,env,bundle){
      assert.deepEqual(roots,[root]);
      assert.equal(online,true);
      assert.equal(env,'Sandbox');
      assert.equal(bundle,BUNDLE_ID);
    }
    async verifyAndDecodeTransaction(value){assert.equal(value,'a.b.c');return {verified:true};}
  }
  assert.throws(()=>appleSandboxVerifier({SignedDataVerifier:FakeVerifier,rootCertificates:[]}));
  assert.deepEqual(await appleSandboxVerifier({SignedDataVerifier:FakeVerifier,rootCertificates:[root]})('a.b.c'),{verified:true});
});
test('Tokenless Apple renewal must belong to the established owner; no transfer or replay', async t=>{
  const {premium,a,b,record,base,tick}=fixture(t);
  await record();
  tick(60000);
  const renewal={transactionId:'101',purchaseDate:base.expiresDate,
    signedDate:base.expiresDate,expiresDate:base.expiresDate+60000,appAccountToken:undefined};
  await assert.rejects(record(b,renewal),{code:'purchase_already_bound'});
  await assert.rejects(record(a,{...renewal,appAccountToken:''}),{code:'purchase_account_mismatch'});
  await assert.rejects(record(a,{...renewal,appAccountToken:premium.accountToken(b)}),{code:'purchase_account_mismatch'});
  await assert.rejects(record(a,{...renewal,originalTransactionId:'201'}),{code:'legacy_claim_requires_review'});
  assert.equal((await record(a,renewal)).candidate_active,true);
  tick(100);
  const revoked=renewal.signedDate+100;
  assert.equal((await record(a,{...renewal,revocationDate:revoked,signedDate:revoked})).candidate_active,false);
  assert.equal((await record(a,renewal)).candidate_active,false);
  assert.equal(premium.status(b).candidate_active,false);
});
