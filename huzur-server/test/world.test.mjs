import test from 'node:test';
import assert from 'node:assert/strict';
import { HuzurStore } from '../store.mjs';
import { createWorldPreview } from '../world-preview.mjs';
const clock=Date.parse('2026-12-12T22:30:00Z');
function fixture(t) {
  let time=clock;
  const now=()=>time;
  const store=new HuzurStore(':memory:',{now});
  t.after(()=>store.close());
  const world=createWorldPreview({store,now});
  const user=n=>store.accountForVerifiedAppleSubject('test-world-'+n);
  const call=(method,path,uid=null,input={})=>world.route(method,new URL(path,'http://local'),uid,async()=>input);
  return {world,user,call,tick:ms=>{time+=ms;}};
}
test('Istanbul ranking, country validation and exact retry deduplication',async t=>{
  const {user,call}=fixture(t); const a=user(1);
  const input={request_id:'batch-id-12345',day_key:'2026-12-13',country_code:'TR',count:50};
  assert.equal((await call('POST','/v1/dhikr/batches',a,input)).accepted,true);
  assert.equal((await call('POST','/v1/dhikr/batches',a,input)).duplicate,true);
  await assert.rejects(call('POST','/v1/dhikr/batches',a,{...input,count:51}),{status:409});
  await assert.rejects(call('POST','/v1/dhikr/batches',a,{...input,request_id:'batch-id-other',country_code:'ZZ'}),{status:400});
  const ranking=await call('GET','/v1/world/ranking');
  assert.equal(ranking.day_key,'2026-12-13');
  assert.equal(ranking.total_count,50);
  assert.equal(ranking.countries[0].country_code,'TR');
});
test('Pending posts require trusted moderation; blocks, amens and ownership',async t=>{
  const {world,user,call}=fixture(t); const a=user(1),b=user(2);
  const post=await call('POST','/v1/dua/posts',a,{body:'Herkese huzur ve iyilik dilerim.',country_code:'TR'});
  assert.equal(post.status,'pending');
  assert.equal((await call('GET','/v1/dua/posts')).posts.length,0);
  assert.equal(world.approve(post.id),true);
  assert.equal((await call('GET','/v1/dua/posts')).posts.length,1);
  const base='/v1/dua/posts/'+post.id;
  assert.equal((await call('POST',base+'/amin',b)).amin_count,1);
  assert.equal((await call('POST',base+'/amin',b)).duplicate,true);
  await assert.rejects(call('POST',base+'/amin',a),{status:400});
  await assert.rejects(call('DELETE',base,b),{status:404});
  await call('POST','/v1/dua/users/'+a+'/block',b);
  assert.equal((await call('GET','/v1/dua/posts',b)).posts.length,0);
  await assert.rejects(call('POST',base+'/amin',b),{status:404});
  await call('DELETE','/v1/dua/users/'+a+'/block',b);
  assert.equal((await call('GET','/v1/dua/posts',b)).posts.length,1);
  assert.equal((await call('DELETE',base,a)).deleted,true);
  assert.equal((await call('GET','/v1/dua/posts')).posts.length,0);
});
test('Distinct reports hide posts, duplicate reports do not count twice',async t=>{
  const {world,user,call}=fixture(t);
  const post=await call('POST','/v1/dua/posts',user(0),{body:'Hayırlı ve sağlıklı günler.',country_code:'TR'});
  world.approve(post.id);
  const path='/v1/dua/posts/'+post.id+'/report';
  assert.equal((await call('POST',path,user(1),{reason:'spam'})).hidden,false);
  assert.equal((await call('POST',path,user(1),{reason:'spam'})).duplicate,true);
  assert.equal((await call('POST',path,user(2),{reason:'spam'})).hidden,false);
  assert.equal((await call('POST',path,user(3),{reason:'spam'})).hidden,true);
  assert.equal((await call('GET','/v1/dua/posts')).posts.length,0);
});
test('Authentication, profile country, expiry and post throttling',async t=>{
  const {world,user,call,tick}=fixture(t); const a=user(1);
  await assert.rejects(call('POST','/v1/dua/posts',null,{}),{status:401});
  await call('PUT','/v1/me/country',a,{country_code:'TR'});
  assert.equal(world.profile(a).country_code,'TR');
  const input={body:'Huzurlu bir gün olsun.',country_code:'TR'};
  const post=await call('POST','/v1/dua/posts',a,input);
  await assert.rejects(call('POST','/v1/dua/posts',a,input),{status:429});
  world.approve(post.id); tick(7*86_400_000);
  assert.equal((await call('GET','/v1/dua/posts')).posts.length,0);
});
