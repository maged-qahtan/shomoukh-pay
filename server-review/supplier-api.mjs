import {supplierAction} from './supplier-handler.mjs';
import {supplierOnboarding} from './supplier-onboarding.mjs';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function createSupplierApi({verifySession,rateLimit,withBuyerDb,crypto}){
 return async req=>{
 const reply=(status,data)=>new Response(JSON.stringify(data),{status,headers:{'Content-Type':'application/json','Cache-Control':'no-store','X-Content-Type-Options':'nosniff'}});
 try{
 if(new URL(req.url).pathname!=='/api/supplier')return reply(404,{error:'not_found'});
 if(req.method!=='POST')return reply(405,{error:'method'});
 const auth=req.headers.get('authorization');
 if(!auth?.startsWith('Bearer '))return reply(401,{error:'auth'});
 const user=await verifySession(auth.slice(7));
 if(!user||user.isAnonymous!==false||!uuid.test(user.id??''))return reply(401,{error:'auth'});
 if(!await rateLimit(user.id))return reply(429,{error:'rate'});
 if(req.headers.get('content-type')?.split(';')[0]!=='application/json')return reply(415,{error:'type'});
 const reader=req.body?.getReader();if(!reader)return reply(400,{error:'invalid'});
 let size=0;const chunks=[];
 while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>524288){await reader.cancel();return reply(413,{error:'size'})}chunks.push(value)}
 let input;try{input=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks)))}catch{return reply(400,{error:'invalid'})}
 if(!input||typeof input!=='object'||Array.isArray(input))return reply(400,{error:'invalid'});
 const result=await (['register','withdraw'].includes(input.action)?supplierOnboarding(user,input,{withBuyerDb}):supplierAction(user,input,{withBuyerDb,crypto}));
 return reply(200,result);
 }catch(e){return reply(e.message==='invalid'?400:e.message==='forbidden'?403:409,{error:'request_rejected'})}
 };
}
