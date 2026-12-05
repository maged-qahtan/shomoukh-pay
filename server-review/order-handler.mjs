// Review-only framework-neutral server adapter. No network listener or credentials.
// Dependencies MUST verify session and preserve its identity in restricted DB execution.
const uuidPattern=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const validUuid=x=>typeof x==='string'&&uuidPattern.test(x);
export function createHandler({verifySession,withBuyerDb,decryptVoucher,rateLimit}){
 return async function handle(req){
 const headers={'Cache-Control':'no-store','Content-Type':'application/json'};
 const reply=(status,body)=>new Response(JSON.stringify(body),{status,headers});
 try{
 if(req.method!=='POST')return reply(405,{error:'method'});
 const token=req.headers.get('authorization');if(!token?.startsWith('Bearer '))return reply(401,{error:'auth'});
 const user=await verifySession(token.slice(7));if(!user?.id||user.isAnonymous!==false||!validUuid(user.id))return reply(401,{error:'auth'});
 if(!await rateLimit(user.id))return reply(429,{error:'rate'});
 const reader=req.body?.getReader();if(!reader)return reply(400,{error:'invalid'});let size=0;const chunks=[];while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>4096){await reader.cancel();return reply(413,{error:'size'})}chunks.push(value)}const raw=new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks));
 let x;try{x=JSON.parse(raw)}catch{return reply(400,{error:'invalid'})}
 if(!x||typeof x!=='object'||Array.isArray(x))return reply(400,{error:'invalid'});
 if(x.action==='purchase'&&validUuid(x.packageId)&&validUuid(x.walletId)&&typeof x.key==='string'&&/^[A-Za-z0-9_-]{8,180}$/.test(x.key)){
 const orderId=await withBuyerDb(user,db=>db.purchase(x.packageId,x.walletId,x.key));return reply(200,{orderId});
 }
 if(x.action==='delivery'&&validUuid(x.orderId)){
 const row=await withBuyerDb(user,db=>db.delivery(x.orderId));if(!row)return reply(404,{error:'not_found'});
 const code=await decryptVoucher(row.encrypted_code,row.voucher_id);return reply(200,{code});
 }
 return reply(400,{error:'invalid'});
 }catch{return reply(503,{error:'request_failed',retry:'reuse original purchase key'})}
 };
}
