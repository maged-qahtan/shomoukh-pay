import {createCipheriv,createDecipheriv,randomBytes,createHmac} from 'node:crypto';
export function createVoucherCrypto(keys,active,fingerprintKey){
 if(!/^[A-Za-z0-9_-]{1,32}$/.test(active)||!Buffer.isBuffer(fingerprintKey)||fingerprintKey.length!==32)throw Error('invalid keys');
 const key=id=>{const k=keys.get(id);if(!Buffer.isBuffer(k)||k.length!==32)throw Error('unknown key');return k};
 key(active);
 const aad=(id,k)=>Buffer.from(JSON.stringify(['voucher-v1',id,k]));
 return {
 encrypt(code,id){if(typeof code!=='string'||!code.length||Buffer.byteLength(code)>4096)throw Error('invalid code');const iv=randomBytes(12),c=createCipheriv('aes-256-gcm',key(active),iv);c.setAAD(aad(id,active));const ct=Buffer.concat([c.update(code,'utf8'),c.final()]);return Buffer.from(JSON.stringify({v:1,k:active,i:iv.toString('base64'),t:c.getAuthTag().toString('base64'),c:ct.toString('base64')}))},
 decrypt(blob,id){const x=JSON.parse(Buffer.from(blob).toString('utf8'));if(x.v!==1)throw Error('version');const iv=Buffer.from(x.i,'base64'),tag=Buffer.from(x.t,'base64');if(iv.length!==12||tag.length!==16)throw Error('invalid envelope');const d=createDecipheriv('aes-256-gcm',key(x.k),iv);d.setAAD(aad(id,x.k));d.setAuthTag(tag);return Buffer.concat([d.update(Buffer.from(x.c,'base64')),d.final()]).toString('utf8')},
 fingerprint(network,code){return createHmac('sha256',fingerprintKey).update(JSON.stringify([network,code])).digest()}
 };
}
