'use strict';
// Isolated verification only. The signing key is read from the environment, never arguments.
const {sign,random}=require('./auth');
const [sub,tenantId]=process.argv.slice(2), key=process.env.OFFICE_ACTIVE_KEY,kid=process.env.OFFICE_ACTIVE_KID,iss=process.env.OFFICE_JWT_ISSUER;
if(!sub||!tenantId||!key||Buffer.byteLength(key)<32||!kid||!iss){console.error('Provide user and tenant arguments and signing environment');process.exit(2);}
console.log(sign({iss,aud:'collabora-web',sub,tenantId,jti:random(),scope:'office:edit',exp:Math.floor(Date.now()/1000)+300},key,kid));
