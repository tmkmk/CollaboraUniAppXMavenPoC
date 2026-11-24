'use strict';
const crypto = require('node:crypto');
function b64(x) { return Buffer.from(x).toString('base64url'); }
function sign(payload, key, kid) { const header=b64(JSON.stringify({alg:'HS256',typ:'JWT',kid})); const body=b64(JSON.stringify(payload)); const input=header+'.'+body; return input+'.'+crypto.createHmac('sha256',key).update(input).digest('base64url'); }
function verify(token, keys, required) {
  if (typeof token !== 'string' || token.length>8192) throw Error('invalid_token');
  const parts=token.split('.'); if(parts.length!==3) throw Error('invalid_token');
  let head, body; try { head=JSON.parse(Buffer.from(parts[0],'base64url')); body=JSON.parse(Buffer.from(parts[1],'base64url')); } catch { throw Error('invalid_token'); }
  const key=keys[head.kid]; if(head.alg!=='HS256' || !key) throw Error('invalid_token');
  const actual=Buffer.from(parts[2],'base64url'); const expected=crypto.createHmac('sha256',key).update(parts[0]+'.'+parts[1]).digest();
  if(actual.length!==expected.length || !crypto.timingSafeEqual(actual,expected)) throw Error('invalid_token');
  const now=Math.floor(Date.now()/1000); if(!Number.isInteger(body.exp)||body.exp<=now||body.exp>now+86400||body.iss!==required.iss||body.aud!==required.aud||typeof body.sub!=='string'||!body.sub||typeof body.jti!=='string'||!body.jti) throw Error('invalid_token');
  if(required.type && body.type!==required.type) throw Error('invalid_token');
  return body;
}
function random() { return crypto.randomBytes(32).toString('base64url'); }
module.exports={sign,verify,random};
