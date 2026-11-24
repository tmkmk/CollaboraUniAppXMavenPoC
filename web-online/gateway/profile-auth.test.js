'use strict';
const test=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),os=require('node:os'),path=require('node:path'),cp=require('node:child_process');
const {once}=require('node:events');
const {Store}=require('./store');

function configuration(dir){
 return {...process.env,OFFICE_DATA_DIR:dir,OFFICE_PORT:'0',OFFICE_BIND:'127.0.0.1',OFFICE_PUBLIC_ORIGIN:'https://office.example',OFFICE_DISCOVERY_URL:'https://office.example/collabora/hosting/discovery',OFFICE_ACTIVE_KID:'test',OFFICE_ACTIVE_KEY:'test-only-profile-key-0123456789abcdef',OFFICE_JWT_ISSUER:'test',OFFICE_AUTH_MODE:'profile',OFFICE_PROFILE_URL:'https://oa.example/admin-api/system/user/profile/get',OFFICE_PROFILE_FIXED_TENANT_ID:'1',OFFICE_PROFILE_TENANT_FILTER_CONFIRMED:''};
}

test('profile authentication binds verified users to the fixed tenant',async(t)=>{
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'office-profile-')),callsPath=path.join(dir,'profile-calls.jsonl'),preload=path.join(dir,'fetch-stub.cjs');
 // Stub only the child process HTTPS profile request; TLS verification remains enabled.
 fs.writeFileSync(preload,`
 const fs=require('node:fs'),http=require('node:http');
 const listen=http.Server.prototype.listen;
 http.Server.prototype.listen=function(...args){this.once('listening',()=>console.log('READY '+this.address().port));return listen.apply(this,args)};
 global.fetch=async(url,options)=>{
  if(String(url)!=='https://oa.example/admin-api/system/user/profile/get')throw Error('unexpected upstream');
  fs.appendFileSync(process.env.PROFILE_CALLS,JSON.stringify({tenant:options.headers['tenant-id'],redirect:options.redirect,method:options.method})+'\\n');
  return new Response(JSON.stringify(options.headers.Authorization==='Bearer valid-token'?{code:0,data:{id:42}}:{code:401}),{status:200});
 };
 `);
 const child=cp.spawn(process.execPath,['--require',preload,path.join(__dirname,'server.js')],{env:{...configuration(dir),PROFILE_CALLS:callsPath},stdio:['ignore','pipe','pipe']});
 let stderr='';child.stderr.on('data',chunk=>{stderr+=chunk});
 t.after(async()=>{if(child.exitCode===null){const closed=once(child,'close');child.kill();await closed;}fs.rmSync(dir,{recursive:true,force:true,maxRetries:10,retryDelay:50});});
 const port=await new Promise((resolve,reject)=>{
  const timer=setTimeout(()=>reject(Error('gateway startup timed out: '+stderr)),5000);
  child.once('error',error=>{clearTimeout(timer);reject(error)});
  child.once('exit',code=>{clearTimeout(timer);reject(Error('gateway exited '+code+': '+stderr))});
  let output='';child.stdout.on('data',chunk=>{output+=chunk;const match=/READY (\d+)/.exec(output);if(match){clearTimeout(timer);resolve(Number(match[1]))}});
 });
 const base='http://127.0.0.1:'+port,store=new Store(dir),importId='profile-import-fixture-1234';
 // This test targets authentication and ownership, not the separate file parser.
 store.create(importId,{type:'import',user:'42',tenant:'1',name:'sample.docx',expires:Date.now()+60000},Buffer.from('authentication fixture'));
 const request=(authorization,tenant)=>fetch(base+'/collabora/api/v1/sessions',{method:'POST',headers:{...(authorization?{Authorization:authorization}:{}),'tenant-id':tenant,'Content-Type':'application/json'},body:JSON.stringify({importId,mode:'edit',userName:'tester'})});
 const calls=()=>fs.existsSync(callsPath)?fs.readFileSync(callsPath,'utf8').trim().split('\n').filter(Boolean).map(line=>JSON.parse(line)):[];

 const accepted=await request('Bearer valid-token','1');assert.equal(accepted.status,201);
 const session=await accepted.json(),state=store.read(session.sessionId);
 assert.equal(state.user,'42');assert.equal(state.tenant,'1');
 assert.deepEqual(calls(),[{tenant:'1',redirect:'error',method:'GET'}]);

 assert.equal((await request('Bearer valid-token','999999999')).status,401);
 assert.equal(calls().length,1,'wrong tenant must be rejected before contacting profile');
 assert.equal((await request('','1')).status,401);
 assert.equal((await request('Basic invalid','1')).status,401);
 assert.equal(calls().length,1,'malformed authorization must not contact profile');
 assert.equal((await request('Bearer expired-token','1')).status,401);
 assert.equal(calls().length,2,'a well-formed invalid token must be rejected by profile');
});

test('profile startup rejects an unconfirmed tenant binding',()=>{
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'office-profile-config-'));
 try{
  const result=cp.spawnSync(process.execPath,[path.join(__dirname,'server.js')],{env:{...configuration(dir),OFFICE_PROFILE_FIXED_TENANT_ID:'',OFFICE_PROFILE_TENANT_FILTER_CONFIRMED:''},encoding:'utf8',timeout:5000});
  assert.equal(result.error,undefined);assert.notEqual(result.status,0);
  assert.match(result.stderr,/profile tenant enforcement not confirmed/);
 }finally{fs.rmSync(dir,{recursive:true,force:true,maxRetries:10,retryDelay:50});}
});
