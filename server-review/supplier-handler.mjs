import {randomUUID} from 'node:crypto';
// Trusted server adapter only; db methods must preserve verified buyer/supplier identity.
export async function supplierAction(user,input,{withBuyerDb,crypto}){
 if(!user?.id||user.isAnonymous!==false)throw Error('forbidden');
 if(!input||typeof input!=='object')throw Error('invalid');
 const uuid=x=>typeof x==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(x);
 const name=x=>typeof x==='string'&&x.trim().length>0&&x.trim().length<=120;
 const money=x=>typeof x==='string'&&/^(?:0|[1-9][0-9]{0,15})(?:\.[0-9]{1,2})?$/.test(x)&&Number(x)>0;
 return withBuyerDb(user,async db=>{
 switch(input.action){
 case 'network':if(!uuid(input.supplierId)||!name(input.name)||!['YER_OLD','YER_NEW'].includes(input.currency))throw Error('invalid');return {id:await db.manageNetwork(input.supplierId,input.name.trim(),input.currency)};
 case 'package':if(!uuid(input.networkId)||(input.packageId!=null&&!uuid(input.packageId))||!name(input.name)||!money(input.price)||!money(input.supplierAmount)||typeof input.publish!=='boolean')throw Error('invalid');return {id:await db.managePackage(input.networkId,input.packageId??null,input.name.trim(),input.price,input.supplierAmount,input.publish)};
 case 'summary':return db.supplierSummary();
 case 'import':{
 if(!uuid(input.packageId)||!Array.isArray(input.codes)||input.codes.length<1||input.codes.length>100||input.codes.some(c=>typeof c!=='string'||!c.trim()||Buffer.byteLength(c)>4096))throw Error('invalid');
 const network=await db.ownedPackageNetwork(input.packageId);if(!uuid(network))throw Error('forbidden');
 let added=0;for(const raw of input.codes){const code=raw.trim();const id=randomUUID();if(await db.importVoucher(input.packageId,id,crypto.fingerprint(network,code),crypto.encrypt(code,id)))added++}
 return {added,duplicates:input.codes.length-added};
 }
 default:throw Error('invalid');
 }
 });
}
