import { createPrivateKey, sign, randomUUID } from 'node:crypto';
import { connect } from 'node:http2';

export const TOPIC = 'com.ilahi.tefekkur.ilahiTefekkur';
const HOST = 'https://api.sandbox.push.apple.com';
const idPattern = /^[A-Z0-9]{10}$/;
const tokenPattern = /^(?:[a-f0-9]{2}){1,256}$/;
const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url');

export function createProviderToken({teamId,keyId,privateKey,now=Date.now}) {
  if(!idPattern.test(teamId)||!idPattern.test(keyId)) throw new TypeError('Invalid APNs configuration');
  const key=createPrivateKey(privateKey);
  if(key.asymmetricKeyType!=='ec'||key.asymmetricKeyDetails?.namedCurve!=='prime256v1') throw new TypeError('P-256 key required');
  let cached, issuedAt;
  return ()=>{
    const seconds=Math.floor(now()/1000);
    if(!cached||seconds<issuedAt||seconds-issuedAt>=3000) {
      const data=encode({alg:'ES256',kid:keyId})+'.'+encode({iss:teamId,iat:seconds});
      cached=data+'.'+sign('sha256',Buffer.from(data),{key,dsaEncoding:'ieee-p1363'}).toString('base64url');
      issuedAt=seconds;
    }
    return cached;
  };
}

// Reusable TLS/HTTP2 connection to Apple's sandbox only. No retries are
// performed automatically: an ambiguous outcome may already be delivered.
export function sandboxTransport() {
  let session;
  function getSession(){
    if(session&&!session.closed&&!session.destroyed)return session;
    const current=connect(HOST,{minVersion:'TLSv1.2'});
    current.on('error',()=>current.destroy());
    current.on('goaway',()=>current.close());
    session=current;
    return current;
  }
  return {
    async send({headers,payload}){
      const active=getSession();
      return new Promise((resolve,reject)=>{
        let req;
        try{req=active.request(headers);}catch(error){reject(error);return;}
        let status, body='', bytes=0, done=false;
        const finish=(error,result)=>{
          if(done)return;
          done=true;clearTimeout(timer);
          if(error){req.destroy();reject(error);}else resolve(result);
        };
        const timer=setTimeout(()=>finish(new Error('APNs request timeout')),10000);
        req.setEncoding('utf8');
        req.on('response',h=>{status=Number(h[':status']);});
        req.on('data',chunk=>{
          bytes+=Buffer.byteLength(chunk);
          if(bytes>8192)finish(new Error('APNs response too large'));
          else body+=chunk;
        });
        req.on('error',()=>finish(new Error('APNs transport failed')));
        req.on('aborted',()=>finish(new Error('APNs request aborted')));
        req.on('close',()=>{if(!done)finish(new Error('APNs stream closed'));});
        req.on('end',()=>{
          let result={};
          try{if(body)result=JSON.parse(body);}catch{finish(new Error('Invalid APNs response'));return;}
          if(!Number.isInteger(status)){finish(new Error('Missing APNs status'));return;}
          finish(null,{status,reason:typeof result.reason==='string'?result.reason:null,timestamp:result.timestamp});
        });
        req.end(payload);
      });
    },
    close(){session?.destroy();session=undefined;}
  };
}

export function createApnsPreview({providerToken,transport,now=Date.now}) {
  if(typeof providerToken!=='function'||typeof transport?.send!=='function')throw new TypeError('APNs configuration required');
  return {
    async sendTestAlert(deviceToken){
      if(typeof deviceToken!=='string'||!tokenPattern.test(deviceToken))throw new TypeError('Invalid device token');
      // Fixed generic content, no prayer text, user identity or private data.
      const payload=JSON.stringify({aps:{alert:{title:'Huzur',body:'Bildirim testi.'},sound:'default'}});
      const headers={
        ':method':'POST',':path':'/3/device/'+deviceToken,
        authorization:'bearer '+providerToken(),
        'apns-topic':TOPIC,'apns-push-type':'alert',
        'apns-priority':'10','apns-expiration':String(Math.floor(now()/1000)+60),
        'apns-id':randomUUID(),'content-type':'application/json'
      };
      const result=await transport.send({headers,payload});
      return {accepted:result.status===200,status:result.status,
        invalidToken:result.status===410&&['Unregistered','ExpiredToken'].includes(result.reason),
        retryable:[429,500,503].includes(result.status)};
    }
  };
}
