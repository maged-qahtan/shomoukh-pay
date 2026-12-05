-- REVIEW ONLY; requires supplier_core schema draft in same isolated review transaction.
begin;
create table supplier_core.orders (
 id uuid primary key default gen_random_uuid(),
 buyer_id uuid not null references auth.users(id),
 request_key text not null check(length(request_key) between 8 and 180),
 package_id uuid not null references supplier_core.packages(id),
 voucher_id uuid not null unique references supplier_core.vouchers(id),
 wallet_id uuid not null references public.wallets(id),
 debit_id uuid not null unique references public.wallet_transactions(id),
 currency text not null check(currency in ('YER_OLD','YER_NEW')),
 price numeric(18,2) not null check(price>0),
 supplier_amount numeric(18,2) not null check(supplier_amount>0 and supplier_amount<=price),
 created_at timestamptz not null default now(),
 unique(buyer_id,request_key)
);
create table supplier_core.payables (
 order_id uuid primary key references supplier_core.orders(id),
 supplier_id uuid not null references supplier_core.suppliers(id),
 currency text not null check(currency in ('YER_OLD','YER_NEW')),
 amount numeric(18,2) not null check(amount>0),
 created_at timestamptz not null default now()
);
alter table supplier_core.orders enable row level security;
alter table supplier_core.payables enable row level security;
revoke all on supplier_core.orders,supplier_core.payables from public,anon,authenticated;
-- Internal only. No client grants; trusted server integration pending.
create function supplier_core.purchase(p_package uuid,p_wallet uuid,p_key text)
returns uuid language plpgsql security definer set search_path='' as $$
declare
 u uuid := auth.uid();
 o supplier_core.orders%rowtype;
 p supplier_core.packages%rowtype;
 n supplier_core.networks%rowtype;
 s supplier_core.suppliers%rowtype;
 w public.wallets%rowtype;
 v supplier_core.vouchers%rowtype;
 d uuid; v_order_id uuid;
begin
 if u is null or p_key is null or length(p_key) not between 8 and 180 or p_package is null or p_wallet is null then raise exception 'invalid request'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(u::text||':vch:'||p_key,0));
 select * into o from supplier_core.orders where buyer_id=u and request_key=p_key;
 if found then
  if o.package_id<>p_package or o.wallet_id<>p_wallet then raise exception 'idempotency conflict'; end if;
  return o.id;
 end if;
 select * into p from supplier_core.packages where id=p_package and published for share;
 if not found then raise exception 'package unavailable'; end if;
 select * into n from supplier_core.networks where id=p.network_id for share;
 select * into s from supplier_core.suppliers where id=n.supplier_id and status='approved' for share;
 if not found then raise exception 'supplier unavailable'; end if;
 select * into w from public.wallets where id=p_wallet and user_id=u for update;
 if not found or w.currency<>p.currency or w.available_balance<p.price then raise exception 'wallet unavailable or insufficient funds'; end if;
 select * into v from supplier_core.vouchers where package_id=p.id and status='available' order by id limit 1 for update;
 if not found then raise exception 'out of stock'; end if;
 update public.wallets set available_balance=available_balance-p.price,updated_at=pg_catalog.now() where id=w.id;
 insert into public.wallet_transactions(user_id,wallet_id,operation,status,amount,currency,idempotency_key,request_hash)
 values(u,w.id,'debit','completed',p.price,p.currency,'vch:'||p_key,pg_catalog.md5(p.id::text||':'||w.id::text||':'||p.price::text)) returning id into d;
 update supplier_core.vouchers set status='delivered' where id=v.id;
 insert into supplier_core.orders(buyer_id,request_key,package_id,voucher_id,wallet_id,debit_id,currency,price,supplier_amount)
 values(u,p_key,p.id,v.id,w.id,d,p.currency,p.price,p.supplier_amount) returning id into v_order_id;
 insert into supplier_core.payables(order_id,supplier_id,currency,amount) values(v_order_id,s.id,p.currency,p.supplier_amount);
 return v_order_id;
end; $$;
revoke all on function supplier_core.purchase(uuid,uuid,text) from public,anon,authenticated;
rollback;
