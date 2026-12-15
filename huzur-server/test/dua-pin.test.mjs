import test from 'node:test';
import assert from 'node:assert/strict';
import {createHmac} from 'node:crypto';
import {HuzurStore} from '../store.mjs';
import {createWorldPreview} from '../world-preview.mjs';
import {createDuaPinPreview,PIN_MS} from '../dua-pin-preview.mjs';

const secret = 'synthetic-test-only-secret';
async function fixture(t) {
  let time = Date.parse('2026-12-15T05:00:00Z');
  const now = () => time;
  const store = new HuzurStore(':memory:',{now});
  t.after(() => store.close());
  const world = createWorldPreview({store,now});
  const a = store.accountForVerifiedAppleSubject('pin-owner');
  const b = store.accountForVerifiedAppleSubject('pin-other');
  const pin = createDuaPinPreview({store,now,secret});
  async function create(uid) {
    const post = await world.route('POST',new URL('https://local/v1/dua/posts'),uid,
      async()=>({body:'Herkese sağlık ve huzur dilerim.',country_code:'TR'}));
    world.approve(post.id);
    return post.id;
  }
  function sign(sid,oid) {
    const query = {sid,oid,productid:'dua_pin_v1'};
    query.hmac = createHmac('md5',secret)
      .update('oid='+oid+',productid=dua_pin_v1,sid='+sid).digest('hex');
    return query;
  }
  return {pin,a,b,create,sign,now,advance:ms=>{time+=ms;},store};
}
test('Two signed events are required, five hours and no duplicate rewards',async t=>{
  const {pin,a,b,create,sign,now,advance}=await fixture(t);
  const post=await create(a);
  assert.throws(()=>pin.begin(b,post),{code:'post_unavailable'});
  const intent=pin.begin(a,post);
  assert.equal(pin.begin(a,post).id,intent.id);
  assert.throws(()=>pin.issue(b,intent.id),{code:'intent_unavailable'});
  const first=pin.issue(a,intent.id).sid;
  assert.equal(pin.issue(a,intent.id).sid,first);
  const valid=sign(first,'order-a');
  assert.throws(()=>pin.redeem({...valid,hmac:'0'.repeat(32)}),{code:'bad_signature'});
  assert.equal(pin.redeem(valid).ads,1);
  assert.equal(pin.pinned(post),null);
  assert.throws(()=>pin.redeem(valid),{code:'duplicate_order'});
  const second=pin.issue(a,intent.id).sid;
  assert.notEqual(second,first);
  assert.throws(()=>pin.redeem(sign(first,'order-replayed-sid')),{code:'intent_unavailable'});
  assert.equal(pin.redeem(sign(second,'order-b')).pinned_until,now()+PIN_MS);
  assert.equal(pin.pinned(post).pinned_until,now()+PIN_MS);
  assert.throws(()=>pin.begin(a,post),{code:'already_pinned'});
  advance(PIN_MS);
  assert.equal(pin.pinned(post),null);
});
test('Daily maximum, moderation removal, and UTC reset',async t=>{
  const {pin,a,create,sign,advance}=await fixture(t);
  const first=await create(a);
  advance(61000);
  const second=await create(a);
  advance(61000);
  const third=await create(a);
  for (const [n,post] of [first,second].entries()) {
    const intent=pin.begin(a,post);
    pin.redeem(sign(pin.issue(a,intent.id).sid,'order-'+n+'a'));
    pin.redeem(sign(pin.issue(a,intent.id).sid,'order-'+n+'b'));
  }
  assert.throws(()=>pin.begin(a,third),{code:'daily_limit'});
  pin.remove(first);
  assert.equal(pin.pinned(first),null);
  assert.throws(()=>pin.begin(a,third),{code:'daily_limit'});
  advance(24*60*60*1000);
  assert.equal(pin.begin(a,third).remaining,2);
});
test('Expired and moderated intents never award a pin',async t=>{
  const {pin,a,create,sign,advance,store}=await fixture(t);
  const post=await create(a);
  const intent=pin.begin(a,post);
  const sid=pin.issue(a,intent.id).sid;
  advance(16*60*1000);
  assert.throws(()=>pin.redeem(sign(sid,'expired')),{code:'intent_unavailable'});
  const retry=pin.begin(a,post);
  const fresh=pin.issue(a,retry.id).sid;
  store.db.prepare("UPDATE preview_duas SET status='hidden' WHERE id=?").run(post);
  assert.throws(()=>pin.redeem(sign(fresh,'hidden')),{code:'post_unavailable'});
});
