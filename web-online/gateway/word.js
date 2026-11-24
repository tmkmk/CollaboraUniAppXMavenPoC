'use strict';
// Bounded structural check; it does not certify that Word can open a document.
function isCompoundWord(data){
 const FREE=0xffffffff,END=0xfffffffe; if(data.length<512||!data.subarray(0,8).equals(Buffer.from('d0cf11e0a1b11ae1','hex')))return false;
 const major=data.readUInt16LE(26),shift=data.readUInt16LE(30);if(data.readUInt16LE(28)!==0xfffe||!((major===3&&shift===9)||(major===4&&shift===12)))return false;
 const sector=2**shift;if(data.length<sector||data.length%sector!==0)return false;const total=data.length/sector-1;
 const sectorAt=id=>{if(!Number.isInteger(id)||id>=total)throw Error('invalid sector');return (id+1)*sector;};
 try{
  const fatCount=data.readUInt32LE(44),firstDir=data.readUInt32LE(48),firstDif=data.readUInt32LE(68),difCount=data.readUInt32LE(72);if(!fatCount||fatCount>total||difCount>total)return false;
  const fatIds=[];for(let i=0;i<109;i++){const id=data.readUInt32LE(76+i*4);if(id!==FREE)fatIds.push(id)}
  let dif=firstDif;const seenDif=new Set();for(let i=0;i<difCount;i++){if(dif===END||seenDif.has(dif))return false;seenDif.add(dif);let pos=sectorAt(dif);for(let j=0;j<sector/4-1;j++){let id=data.readUInt32LE(pos+j*4);if(id!==FREE)fatIds.push(id)}dif=data.readUInt32LE(pos+sector-4);}if((difCount===0&&firstDif!==END)||(difCount>0&&dif!==END)||fatIds.length!==fatCount||new Set(fatIds).size!==fatIds.length)return false;
  let fat=[];for(const id of fatIds){const p=sectorAt(id);for(let j=0;j<sector;j+=4)fat.push(data.readUInt32LE(p+j));}
  let current=firstDir;const seen=new Set();let found=false,root=false;while(current!==END){if(seen.has(current)||seen.size>=total||current>=fat.length)return false;seen.add(current);const pos=sectorAt(current);for(let j=0;j<sector;j+=128){const base=pos+j,type=data[base+66],length=data.readUInt16LE(base+64);if(!type)continue;if(length<2||length>64||length%2!==0)return false;const name=data.subarray(base,base+length-2).toString('utf16le');if(type===5&&name==='Root Entry')root=true;if(type===2&&name==='WordDocument')found=true;}current=fat[current];}
  return root&&found;
 }catch{return false;}
}
module.exports={isCompoundWord};
