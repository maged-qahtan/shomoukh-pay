// Isolated integration only. Pool must authenticate as restricted gateway role.
const uuid=x=>typeof x==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(x);
export function createBuyerDb(pool){
 return async function withBuyerDb(user,work){
 if(!uuid(user?.id)||user.isAnonymous!==false)throw Error('forbidden');
 const c=await pool.connect();let broken=false;
 try{
 await c.query('BEGIN');
 await c.query("select set_config('statement_timeout','5000',true),set_config('lock_timeout','3000',true),set_config('test.uid',$1,true)",[user.id]);
 const one=async(sql,args)=>{const r=await c.query(sql,args);return r.rows[0]?.value};
 const db=Object.freeze({
 purchase:(p,w,k)=>one('select supplier_core.purchase($1,$2,$3) as value',[p,w,k]),
 delivery:async id=>(await c.query('select * from supplier_core.delivery($1)',[id])).rows[0],
 manageNetwork:(s,n,currency)=>one('select supplier_core.manage_network($1,$2,$3) as value',[s,n,currency]),
 managePackage:(n,p,name,price,amount,publish)=>one('select supplier_core.manage_package($1,$2,$3,$4,$5,$6) as value',[n,p,name,price,amount,publish]),
 ownedPackageNetwork:p=>one('select supplier_core.owned_package_network($1) as value',[p]),
 importVoucher:(p,id,f,cipher)=>one('select supplier_core.import_voucher($1,$2,$3,$4) as value',[p,id,f,cipher]),
 supplierSummary:async()=> (await c.query('select * from supplier_core.supplier_summary()')).rows,
 registerSupplier:n=>one('select supplier_core.register_supplier($1) as value',[n]),
 requestWithdrawal:(s,currency,a,k)=>one('select supplier_core.request_withdrawal($1,$2,$3,$4) as value',[s,currency,a,k])
 });
 const result=await work(db);await c.query('COMMIT');return result;
 }catch(e){try{await c.query('ROLLBACK')}catch{broken=true}throw e}finally{c.release(broken)}
 };
}
