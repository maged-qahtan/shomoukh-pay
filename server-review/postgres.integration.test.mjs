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
