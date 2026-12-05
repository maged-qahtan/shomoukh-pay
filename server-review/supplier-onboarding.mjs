export async function supplierOnboarding(user,input,{withBuyerDb}){
 if(!user?.id||user.isAnonymous!==false)throw Error('forbidden');
 if(!input||typeof input!=='object')throw Error('invalid');
 return withBuyerDb(user,async db=>{
 if(input.action==='register'&&typeof input.name==='string'&&input.name.trim().length>=1&&input.name.trim().length<=120)return {id:await db.registerSupplier(input.name.trim())};
 if(input.action==='withdraw'&&typeof input.supplierId==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(input.supplierId)&&['YER_OLD','YER_NEW'].includes(input.currency)&&typeof input.amount==='string'&&/^(?:0|[1-9][0-9]{0,15})(?:\.[0-9]{1,2})?$/.test(input.amount)&&Number(input.amount)>0&&typeof input.key==='string'&&/^[A-Za-z0-9_-]{8,180}$/.test(input.key))return {id:await db.requestWithdrawal(input.supplierId,input.currency,input.amount,input.key)};
 throw Error('invalid');
 });
}
