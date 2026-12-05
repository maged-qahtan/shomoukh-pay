import test from 'node:test';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {createBuyerDb} from './isolated-adapter.mjs';
const {Pool}=createRequire(import.meta.url)('pg');
const a={id:'00000000-0000-4000-8000-000000000001',isAnonymous:false};
const b={id:'00000000-0000-4000-8000-000000000002',isAnonymous:false};
test('real restricted PostgreSQL adapter',async()=>{
 const pool=new Pool({host:'127.0.0.1',port:5432,database:'shomoukh_ci',user:'supplier_gateway_ci',password:'synthetic_gateway_ci',max:2});
 try {
 const withBuyer=createBuyerDb(pool);
 const role=await pool.query('select current_user as name,current_database() as db');
 assert.equal(role.rows[0].name,'supplier_gateway_ci');
 assert.equal(role.rows[0].db,'shomoukh_ci');
 assert.equal((await withBuyer(a,d=>d.supplierSummary())).length,1);
 assert.equal((await withBuyer(b,d=>d.supplierSummary())).length,0);
 await assert.rejects(withBuyer({...a,isAnonymous:true},d=>d.supplierSummary()),/forbidden/);
 await assert.rejects(pool.query('select * from supplier_core.vouchers'),{code:'42501'});
 await assert.rejects(withBuyer(a,async d=>{await d.manageNetwork('00000000-0000-4000-8000-000000000021','rollback integration','YER_OLD');throw Error('forced rollback')}),/forced rollback/);
 assert.equal((await withBuyer(a,d=>d.supplierSummary())).length,1);
 const results=await Promise.all([withBuyer(a,d=>d.supplierSummary()),withBuyer(b,d=>d.supplierSummary())]);
 assert.deepEqual(results.map(x=>x.length),[1,0]);
 }finally{await pool.end()}
});

import {createHandler} from './order-handler.mjs';
import {createVoucherCrypto} from './voucher-crypto.mjs';
test('isolated purchase, debit, replay and encrypted delivery',async()=>{
 const config={host:'127.0.0.1',port:5432,database:'shomoukh_ci',max:2};
 const pool=new Pool({...config,user:'supplier_gateway_ci',password:'synthetic_gateway_ci'});
 const admin=new Pool({...config,user:'postgres',password:'synthetic_ci_only'});
 try{
 const db=await admin.query('select current_database() as name');
 assert.equal(db.rows[0].name,'shomoukh_ci');
 const buyer=(await admin.query('select user_id as id,id as wallet from public.wallets where available_balance=500')).rows[0];
 assert.ok(buyer);
 const other=buyer.id===a.id?b:a;
 const pkg='00000000-0000-4000-8000-000000000031';
 const network='00000000-0000-4000-8000-000000000022';
 const voucher='00000000-0000-4000-8000-000000000099';
 const crypto=createVoucherCrypto(new Map([['ci',Buffer.alloc(32,7)]]),'ci',Buffer.alloc(32,8));
 const code='synthetic-ci-voucher';
 const withBuyerDb=createBuyerDb(pool);
 assert.equal(await withBuyerDb(a,d=>d.importVoucher(pkg,voucher,crypto.fingerprint(network,code),crypto.encrypt(code,voucher))),true);
 const handle=createHandler({withBuyerDb,verifySession:async t=>t==='buyer'?{id:buyer.id,isAnonymous:false}:t==='other'?other:null,rateLimit:async()=>true,decryptVoucher:crypto.decrypt});
 const call=(token,body)=>handle(new Request('http://localhost/order',{method:'POST',headers:{authorization:'Bearer '+token},body:JSON.stringify(body)}));
 const request={action:'purchase',packageId:pkg,walletId:buyer.wallet,key:'node-ci-purchase-001'};
 const replies=await Promise.all([call('buyer',request),call('buyer',request)]);
 assert.deepEqual(replies.map(r=>r.status),[200,200]);
 const [first,second]=await Promise.all(replies.map(r=>r.json()));
 assert.equal(first.orderId,second.orderId);
 const delivery=await call('buyer',{action:'delivery',orderId:first.orderId});
 assert.equal(delivery.status,200);
 assert.equal(delivery.headers.get('cache-control'),'no-store');
 assert.equal((await delivery.json()).code,code);
 assert.equal((await call('other',{action:'delivery',orderId:first.orderId})).status,404);
 assert.equal((await call('invalid',request)).status,401);
 const check=await admin.query('select w.available_balance,o.price,p.amount,v.status,(select count(*) from public.wallet_transactions where wallet_id=w.id) as debits from supplier_core.orders o join public.wallets w on w.id=o.wallet_id join supplier_core.payables p on p.order_id=o.id join supplier_core.vouchers v on v.id=o.voucher_id where o.id=$1',[first.orderId]);
 assert.equal(check.rowCount,1);
 const row=check.rows[0]; assert.equal(Number(row.available_balance),0); assert.equal(Number(row.price),500); assert.equal(Number(row.amount),450); assert.equal(row.status,'delivered'); assert.equal(Number(row.debits),1);
 }finally{await pool.end();await admin.end()}
});
