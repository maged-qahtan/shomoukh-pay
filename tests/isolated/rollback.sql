-- Synthetic CI only. Existing fixture has one completed order.
begin;
insert into supplier_core.vouchers(id,network_id,package_id,code_fingerprint,encrypted_code,status)
values('00000000-0000-4000-8000-000000000099','00000000-0000-4000-8000-000000000022','00000000-0000-4000-8000-000000000031',decode(repeat('cd',32),'hex'),decode('abcd','hex'),'available');
create function pg_temp.reject_payable() returns trigger language plpgsql as $$begin raise exception 'injected payable failure'; end;$$;
create trigger reject_payable before insert on supplier_core.payables for each row execute function pg_temp.reject_payable();
do $$
declare w uuid; u uuid; before_balance numeric; before_orders bigint; before_tx bigint;
begin
select id,user_id,available_balance into w,u,before_balance from public.wallets where available_balance=500 limit 1;
select count(*) into before_orders from supplier_core.orders;
select count(*) into before_tx from public.wallet_transactions;
perform set_config('test.uid',u::text,true);
begin
perform supplier_core.purchase('00000000-0000-4000-8000-000000000031',w,'rollback-test');
raise exception 'expected failure absent';
exception when others then if sqlerrm <> 'injected payable failure' then raise; end if;
end;
if (select available_balance from public.wallets where id=w) <> before_balance or (select count(*) from supplier_core.orders) <> before_orders or (select count(*) from public.wallet_transactions) <> before_tx or (select status from supplier_core.vouchers where id='00000000-0000-4000-8000-000000000099') <> 'available' then raise exception 'rollback invariant failed'; end if;
end;$$;
rollback;
