-- Shomoukh Pay clean core v1
-- Apply ONLY to a brand-new isolated Supabase project.
-- No provider adapter is implemented or assumed in this migration.

begin;

create schema if not exists wallet_core;
revoke all on schema wallet_core from public, anon, authenticated;
grant usage on schema wallet_core to authenticated;

create table wallet_core.wallets (
  user_id uuid not null references auth.users(id) on delete restrict,
  currency text not null check (currency in ('YER_OLD','YER_NEW')),
  available_minor bigint not null default 0 check (available_minor >= 0),
  reserved_minor bigint not null default 0 check (reserved_minor >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, currency)
);

create table wallet_core.service_orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  service_code text not null check (length(btrim(service_code)) between 1 and 80),
  currency text not null check (currency in ('YER_OLD','YER_NEW')),
  amount_minor bigint not null check (amount_minor > 0),
  status text not null default 'reserved'
    check (status in ('reserved','executing','captured','released','failed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  captured_at timestamptz,
  released_at timestamptz
);

create table wallet_core.wallet_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  order_id uuid not null references wallet_core.service_orders(id) on delete restrict,
  currency text not null check (currency in ('YER_OLD','YER_NEW')),
  kind text not null check (kind in ('reserve','release','capture','reversal')),
  amount_minor bigint not null check (amount_minor > 0),
  idempotency_key uuid not null,
  created_at timestamptz not null default now(),
  unique (user_id, idempotency_key)
);

create table wallet_core.idempotency_keys (
  user_id uuid not null references auth.users(id) on delete restrict,
  idempotency_key uuid not null,
  operation text not null check (operation in ('reserve','release')),
  request_fingerprint text not null,
  order_id uuid references wallet_core.service_orders(id) on delete restrict,
  created_at timestamptz not null default now(),
  primary key (user_id, idempotency_key)
);

create table wallet_core.payment_proofs (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references wallet_core.service_orders(id) on delete restrict,
  provider_code text not null check (length(btrim(provider_code)) between 1 and 80),
  provider_reference text not null check (length(btrim(provider_reference)) between 1 and 200),
  evidence_digest text not null check (length(btrim(evidence_digest)) between 20 and 256),
  verified_at timestamptz not null,
  created_at timestamptz not null default now(),
  unique (provider_code, provider_reference),
  unique (order_id)
);

create table wallet_core.reconciliation_events (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references wallet_core.service_orders(id) on delete restrict,
  event_type text not null check (event_type in ('capture','release','reversal')),
  actor_role text not null,
  evidence_reference text,
  created_at timestamptz not null default now()
);

create index service_orders_user_created_idx
  on wallet_core.service_orders(user_id, created_at desc);
create index wallet_transactions_user_created_idx
  on wallet_core.wallet_transactions(user_id, created_at desc);

alter table wallet_core.wallets enable row level security;
alter table wallet_core.service_orders enable row level security;
alter table wallet_core.wallet_transactions enable row level security;
alter table wallet_core.idempotency_keys enable row level security;
alter table wallet_core.payment_proofs enable row level security;
alter table wallet_core.reconciliation_events enable row level security;

-- Users may read only their own wallet, orders, and ledger.
create policy wallet_owner_read on wallet_core.wallets
  for select to authenticated using (user_id = (select auth.uid()));
create policy order_owner_read on wallet_core.service_orders
  for select to authenticated using (user_id = (select auth.uid()));
create policy ledger_owner_read on wallet_core.wallet_transactions
  for select to authenticated using (user_id = (select auth.uid()));

revoke all on all tables in schema wallet_core from public, anon, authenticated;
grant select on wallet_core.wallets, wallet_core.service_orders,
  wallet_core.wallet_transactions to authenticated;

-- Internal functions are SECURITY DEFINER only because authenticated users
-- must not receive direct UPDATE/INSERT rights on financial tables.
-- Each user-facing function binds the actor to auth.uid(), validates inputs,
-- uses a fixed search_path, and is explicitly revoked from PUBLIC/anon.
create or replace function wallet_core.reserve_order(
  p_idempotency_key uuid,
  p_service_code text,
  p_currency text,
  p_amount_minor bigint
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, wallet_core
as $$
declare
  v_user uuid := auth.uid();
  v_order_id uuid;
  v_fingerprint text;
  v_existing wallet_core.idempotency_keys%rowtype;
begin
  if v_user is null then raise exception 'authentication_required' using errcode='28000'; end if;
  if p_idempotency_key is null then raise exception 'idempotency_key_required' using errcode='22023'; end if;
  if p_service_code is null or length(btrim(p_service_code)) not between 1 and 80 then
    raise exception 'invalid_service_code' using errcode='22023';
  end if;
  if p_currency is null or p_currency not in ('YER_OLD','YER_NEW') then raise exception 'invalid_currency' using errcode='22023'; end if;
  if p_amount_minor is null or p_amount_minor <= 0 then raise exception 'invalid_amount' using errcode='22023'; end if;

  v_fingerprint := p_service_code || ':' || p_currency || ':' || p_amount_minor::text;
  insert into wallet_core.idempotency_keys(user_id,idempotency_key,operation,request_fingerprint)
  values(v_user,p_idempotency_key,'reserve',v_fingerprint)
  on conflict do nothing;

  select * into v_existing from wallet_core.idempotency_keys
   where user_id=v_user and idempotency_key=p_idempotency_key for update;
  if v_existing.operation <> 'reserve' or v_existing.request_fingerprint <> v_fingerprint then
    raise exception 'idempotency_key_reused_with_different_request' using errcode='23505';
  end if;
  if v_existing.order_id is not null then return v_existing.order_id; end if;

  update wallet_core.wallets
     set available_minor=available_minor-p_amount_minor,
         reserved_minor=reserved_minor+p_amount_minor,
         updated_at=now()
   where user_id=v_user and currency=p_currency and available_minor >= p_amount_minor;
  if not found then raise exception 'insufficient_funds_or_wallet_missing' using errcode='P0001'; end if;

  insert into wallet_core.service_orders(user_id,service_code,currency,amount_minor)
  values(v_user,p_service_code,p_currency,p_amount_minor) returning id into v_order_id;

  insert into wallet_core.wallet_transactions(user_id,order_id,currency,kind,amount_minor,idempotency_key)
  values(v_user,v_order_id,p_currency,'reserve',p_amount_minor,p_idempotency_key);

  update wallet_core.idempotency_keys set order_id=v_order_id
   where user_id=v_user and idempotency_key=p_idempotency_key;
  return v_order_id;
end;
$$;

create or replace function wallet_core.release_order(
  p_order_id uuid,
  p_idempotency_key uuid
) returns void
language plpgsql
security definer
set search_path = pg_catalog, wallet_core
as $$
declare
  v_user uuid := auth.uid();
  v_order wallet_core.service_orders%rowtype;
  v_fp text;
  v_existing wallet_core.idempotency_keys%rowtype;
begin
  if v_user is null then raise exception 'authentication_required' using errcode='28000'; end if;
  if p_order_id is null or p_idempotency_key is null then raise exception 'invalid_request' using errcode='22023'; end if;

  select * into v_order from wallet_core.service_orders
   where id=p_order_id and user_id=v_user for update;
  if not found then raise exception 'order_not_found' using errcode='P0002'; end if;

  v_fp := p_order_id::text;
  insert into wallet_core.idempotency_keys(user_id,idempotency_key,operation,request_fingerprint,order_id)
  values(v_user,p_idempotency_key,'release',v_fp,p_order_id)
  on conflict do nothing;
  select * into v_existing from wallet_core.idempotency_keys
   where user_id=v_user and idempotency_key=p_idempotency_key for update;
  if v_existing.operation <> 'release' or v_existing.request_fingerprint <> v_fp then
    raise exception 'idempotency_key_reused_with_different_request' using errcode='23505';
  end if;

  if exists(select 1 from wallet_core.wallet_transactions
    where user_id=v_user and idempotency_key=p_idempotency_key) then return; end if;
  if v_order.status <> 'reserved' then
    raise exception 'only_unstarted_reserved_orders_can_be_released_by_customer' using errcode='55000';
  end if;

  update wallet_core.wallets
     set available_minor=available_minor+v_order.amount_minor,
         reserved_minor=reserved_minor-v_order.amount_minor,
         updated_at=now()
   where user_id=v_user and currency=v_order.currency
     and reserved_minor >= v_order.amount_minor;
  if not found then raise exception 'wallet_reservation_invariant_failed' using errcode='23514'; end if;

  update wallet_core.service_orders set status='released',released_at=now(),updated_at=now()
   where id=p_order_id;
  insert into wallet_core.wallet_transactions(user_id,order_id,currency,kind,amount_minor,idempotency_key)
  values(v_user,p_order_id,v_order.currency,'release',v_order.amount_minor,p_idempotency_key);
  insert into wallet_core.reconciliation_events(order_id,event_type,actor_role)
  values(p_order_id,'release','authenticated_customer');
end;
$$;

-- Provider evidence insertion and capture are worker-only.
-- This does NOT define a provider protocol. A real adapter must verify evidence
-- out-of-band before calling this internal function.
create or replace function wallet_core.capture_verified_order(p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, wallet_core
as $$
declare
  v_order wallet_core.service_orders%rowtype;
  v_proof wallet_core.payment_proofs%rowtype;
begin
  if coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then raise exception 'worker_only' using errcode='42501'; end if;
  select * into v_order from wallet_core.service_orders where id=p_order_id for update;
  if not found then raise exception 'order_not_found' using errcode='P0002'; end if;
  if v_order.status <> 'executing' then raise exception 'order_not_executing' using errcode='55000'; end if;
  select * into v_proof from wallet_core.payment_proofs where order_id=p_order_id;
  if not found or v_proof.verified_at is null then raise exception 'verified_provider_proof_required' using errcode='55000'; end if;

  update wallet_core.wallets set reserved_minor=reserved_minor-v_order.amount_minor,updated_at=now()
   where user_id=v_order.user_id and currency=v_order.currency
     and reserved_minor >= v_order.amount_minor;
  if not found then raise exception 'wallet_reservation_invariant_failed' using errcode='23514'; end if;
  update wallet_core.service_orders set status='captured',captured_at=now(),updated_at=now()
   where id=p_order_id;
  insert into wallet_core.wallet_transactions(user_id,order_id,currency,kind,amount_minor,idempotency_key)
  values(v_order.user_id,p_order_id,v_order.currency,'capture',v_order.amount_minor,gen_random_uuid());
  insert into wallet_core.reconciliation_events(order_id,event_type,actor_role,evidence_reference)
  values(p_order_id,'capture','service_role',v_proof.provider_reference);
end;
$$;

revoke all on function wallet_core.reserve_order(uuid,text,text,bigint) from public, anon;
revoke all on function wallet_core.release_order(uuid,uuid) from public, anon;
revoke all on function wallet_core.capture_verified_order(uuid) from public, anon, authenticated;
grant execute on function wallet_core.reserve_order(uuid,text,text,bigint) to authenticated;
grant execute on function wallet_core.release_order(uuid,uuid) to authenticated;
grant execute on function wallet_core.capture_verified_order(uuid) to service_role;

commit;
