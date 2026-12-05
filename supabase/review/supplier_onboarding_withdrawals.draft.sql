-- REVIEW ONLY. No external payout or production grants.
begin;
create table supplier_core.withdrawals(
 id uuid primary key default gen_random_uuid(),
 supplier_id uuid not null references supplier_core.suppliers(id),
 currency text not null check(currency in ('YER_OLD','YER_NEW')),
 amount numeric(18,2) not null check(amount>0),
 request_key text not null check(length(request_key) between 8 and 180),
 status text not null default 'pending' check(status in ('pending','approved','rejected')),
 created_at timestamptz not null default now(),
 unique(supplier_id,request_key)
);
alter table supplier_core.withdrawals enable row level security;
revoke all on supplier_core.withdrawals from public,anon,authenticated;
create function supplier_core.register_supplier(p_name text) returns uuid language plpgsql security definer set search_path='' as $$
declare result_id uuid; u uuid:=auth.uid();
begin
 if u is null then raise exception 'forbidden'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('supplier-register:'||u::text,0));
 if exists(select 1 from supplier_core.suppliers where owner_id=u) then raise exception 'already registered'; end if;
 insert into supplier_core.suppliers(owner_id,name,status) values(u,trim(p_name),'pending') returning id into result_id;
 return result_id;
end; $$;
create function supplier_core.request_withdrawal(p_supplier uuid,p_currency text,p_amount numeric,p_key text) returns uuid language plpgsql security definer set search_path='' as $$
declare result_id uuid; existing supplier_core.withdrawals%rowtype; earned numeric; committed numeric;
begin
 if auth.uid() is null or p_amount is null or p_amount<=0 or p_amount<>round(p_amount,2) or p_currency is null or p_currency not in ('YER_OLD','YER_NEW') or p_key is null or length(p_key) not between 8 and 180 then raise exception 'invalid'; end if;
 perform 1 from supplier_core.suppliers where id=p_supplier and owner_id=auth.uid() and status='approved' for update;
 if not found then raise exception 'forbidden'; end if;
 select * into existing from supplier_core.withdrawals where supplier_id=p_supplier and request_key=p_key;
 if found then
 if existing.currency<>p_currency or existing.amount<>p_amount then raise exception 'idempotency conflict'; end if;
 return existing.id;
 end if;
 select coalesce(sum(amount),0) into earned from supplier_core.payables where supplier_id=p_supplier and currency=p_currency;
 select coalesce(sum(amount),0) into committed from supplier_core.withdrawals where supplier_id=p_supplier and currency=p_currency and status in ('pending','approved');
 if p_amount>earned-committed then raise exception 'insufficient payable'; end if;
 insert into supplier_core.withdrawals(supplier_id,currency,amount,request_key) values(p_supplier,p_currency,p_amount,p_key) returning id into result_id;
 return result_id;
end; $$;
-- Administrative operations deliberately restricted to database owner until a reviewed admin role exists.
create function supplier_core.review_supplier(p_id uuid,p_approve boolean) returns void language plpgsql security invoker set search_path='' as $$
begin
 update supplier_core.suppliers set status=case when p_approve then 'approved' else 'suspended' end where id=p_id and status='pending' and p_approve is not null;
 if not found then raise exception 'invalid review'; end if;
end; $$;
create function supplier_core.review_withdrawal(p_id uuid,p_approve boolean) returns void language plpgsql security invoker set search_path='' as $$
begin
 update supplier_core.withdrawals set status=case when p_approve then 'approved' else 'rejected' end where id=p_id and status='pending' and p_approve is not null;
 if not found then raise exception 'invalid review'; end if;
end; $$;
revoke all on function supplier_core.register_supplier(text),supplier_core.request_withdrawal(uuid,text,numeric,text),supplier_core.review_supplier(uuid,boolean),supplier_core.review_withdrawal(uuid,boolean) from public,anon,authenticated;
rollback;
