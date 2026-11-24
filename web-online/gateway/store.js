'use strict';
const fs=require('node:fs'); const path=require('node:path'); const crypto=require('node:crypto');
const idPattern=/^[A-Za-z0-9_-]{20,100}$/;
class Store {
 constructor(root){this.root=path.resolve(root);fs.mkdirSync(this.root,{recursive:true,mode:0o700});this.queues=new Map();}
 dir(id){if(!idPattern.test(id))throw Error('invalid_id');return path.join(this.root,id);}
 read(id){return JSON.parse(fs.readFileSync(path.join(this.dir(id),'state.json'),'utf8'));}
 save(id,state){const dir=this.dir(id), tmp=path.join(dir,'.state-'+crypto.randomUUID()); const fd=fs.openSync(tmp,'wx',0o600);try{fs.writeFileSync(fd,JSON.stringify(state));fs.fsyncSync(fd);}finally{fs.closeSync(fd);}fs.renameSync(tmp,path.join(dir,'state.json'));this.syncDir(dir);}
 syncDir(dir){if(process.platform==='win32')return;const fd=fs.openSync(dir,'r');try{fs.fsyncSync(fd);}finally{fs.closeSync(fd);}}
 create(id,state,buffer){const dir=this.dir(id);fs.mkdirSync(dir,{mode:0o700});this.writeVersion(dir,0,buffer);this.save(id,state);}
 writeVersion(dir,v,buffer){const tmp=path.join(dir,'.data-'+crypto.randomUUID()), dest=path.join(dir,'version-'+v);const fd=fs.openSync(tmp,'wx',0o600);try{fs.writeFileSync(fd,buffer);fs.fsyncSync(fd);}finally{fs.closeSync(fd);}fs.renameSync(tmp,dest);this.syncDir(dir);}
 async serial(id,fn){const prior=this.queues.get(id)||Promise.resolve();let release;const next=new Promise(r=>{release=r});this.queues.set(id,next);await prior;try{return await fn();}finally{release();if(this.queues.get(id)===next)this.queues.delete(id);}}
}
module.exports={Store};
