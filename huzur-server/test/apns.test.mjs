import test from 'node:test';
import assert from 'node:assert/strict';
import {generateKeyPairSync,verify} from 'node:crypto';
import {createProviderToken,createApnsPreview,TOPIC} from '../apns-preview.mjs';

test('Provider token uses valid ES256 signature and is cached for 50 minutes',()=>{
  const {privateKey,publicKey}=generateKeyPairSync('ec',{namedCurve:'prime256v1'});
  const pem=privateKey.export({type:'pkcs8',format:'pem'});
  let time=1800000000000;
  const token=createProviderToken({teamId:'TEAM123456',keyId:'KEY1234567',privateKey:pem,now:()=>time});
  const first=token();
  const [h,p,s]=first.split('.');
  assert.deepEqual(JSON.parse(Buffer.from(h,'base64url')),{alg:'ES256',kid:'KEY1234567'});
  assert.deepEqual(JSON.parse(Buffer.from(p,'base64url')),{iss:'TEAM123456',iat:1800000000});
  assert.equal(Buffer.from(s,'base64url').length,64);
  assert.equal(verify('sha256',Buffer.from(h+'.'+p),{key:publicKey,dsaEncoding:'ieee-p1363'},Buffer.from(s,'base64url')),true);
  time+=2999000;
  assert.equal(token(),first);
  time+=1000;
  assert.notEqual(token(),first);
});

test('Reject invalid keys and identifiers',()=>{
  const {privateKey}=generateKeyPairSync('ec',{namedCurve:'secp384r1'});
  const pem=privateKey.export({type:'pkcs8',format:'pem'});
  assert.throws(()=>createProviderToken({teamId:'TEAM123456',keyId:'KEY1234567',privateKey:pem}));
  assert.throws(()=>createProviderToken({teamId:'bad',keyId:'KEY1234567',privateKey:pem}));
});

test('APNs alert uses fixed topic, push type and generic body',async()=>{
  const token='ab'.repeat(32);
  const api=createApnsPreview({providerToken:()=> 'mock-jwt',now:()=>1800000000000,transport:{send:async({headers,payload})=>{
    assert.equal(headers[':path'],'/3/device/'+token);
    assert.equal(headers[':method'],'POST');
    assert.equal(headers['apns-topic'],TOPIC);
    assert.equal(headers['apns-push-type'],'alert');
    assert.equal(headers['apns-expiration'],'1800000060');
    assert.equal(headers.authorization,'bearer mock-jwt');
    assert.deepEqual(JSON.parse(payload),{aps:{alert:{title:'Huzur',body:'Bildirim testi.'},sound:'default'}});
    return {status:200};
  }}});
  assert.deepEqual(await api.sendTestAlert(token),{accepted:true,status:200,invalidToken:false,retryable:false});
});

test('Invalid token never reaches transport; invalidated and transient APNs results are distinct',async()=>{
  let calls=0;
  let response={status:410,reason:'Unregistered'};
  const api=createApnsPreview({providerToken:()=> 'mock',transport:{send:async()=>{calls++;return response;}}});
  await assert.rejects(api.sendTestAlert('../bad'));
  assert.equal(calls,0);
  assert.equal((await api.sendTestAlert('abcd')).invalidToken,true);
  response={status:429};
  assert.equal((await api.sendTestAlert('abcd')).retryable,true);
  response={status:403,reason:'ExpiredProviderToken'};
  const result=await api.sendTestAlert('abcd');
  assert.equal(result.invalidToken,false);
  assert.equal(result.retryable,false);
});
