create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

create table public.wallets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  currency text not null check (currency in ('YER_OLD', 'YER_NEW')),
  available_balance numeric(20,2) not null default 0 check (available_balance >= 0),
  held_balance numeric(20,2) not null default 0 check (held_balance >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, currency),
  unique (id, currency)
);

create table public.deposit_channels (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  display_name text not null,
  currency text not null check (currency in ('YER_OLD', 'YER_NEW')),
  instructions jsonb not null default '{}'::jsonb,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (id, currency)
);

create table public.deposit_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  channel_id uuid not null,
  currency text not null check (currency in ('YER_OLD', 'YER_NEW')),
  amount numeric(20,2) not null check (amount > 0),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'cancelled')),
  external_reference text,
  created_at timestamptz not null default now(),
  foreign key (channel_id, currency) references public.deposit_channels(id, currency),
  unique (id, user_id)
);

create table public.services (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  display_name text not null,
  wallet_currency text not null check (wallet_currency in ('YER_OLD', 'YER_NEW')),
  settlement_currency text not null check (settlement_currency in ('YER_OLD', 'YER_NEW')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  constraint services_currency_match check (wallet_currency = settlement_currency)
);

create table public.wallet_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  wallet_id uuid not null,
  operation text not null check (operation in ('reserve', 'capture', 'release', 'credit', 'debit', 'refund')),
  status text not null check (status in ('reserved', 'completed', 'released')),
  amount numeric(20,2) not null check (amount > 0),
  currency text not null check (currency in ('YER_OLD', 'YER_NEW')),
  idempotency_key text not null check (length(idempotency_key) between 8 and 200),
  request_hash text not null,
  parent_transaction_id uuid references public.wallet_transactions(id) on delete restrict,
  created_at timestamptz not null default now(),
  unique (user_id, idempotency_key),
  constraint wallet_transaction_currency_match
    foreign key (wallet_id, currency)
    references public.wallets(id, currency)
);

create index wallet_transactions_wallet_created_idx on public.wallet_transactions(wallet_id, created_at desc);
create index deposit_requests_user_created_idx on public.deposit_requests(user_id, created_at desc);

alter table public.wallets enable row level security;
alter table public.deposit_channels enable row level security;
alter table public.deposit_requests enable row level security;
alter table public.services enable row level security;
alter table public.wallet_transactions enable row level security;

create policy "wallet owners can read wallets" on public.wallets
  for select to authenticated using ((select auth.uid()) = user_id);
create policy "authenticated users can read active deposit channels" on public.deposit_channels
  for select to authenticated using (is_active = true);
create policy "deposit owners can read requests" on public.deposit_requests
  for select to authenticated using ((select auth.uid()) = user_id);
create policy "authenticated users can read active services" on public.services
  for select to authenticated using (is_active = true);
create policy "transaction owners can read transactions" on public.wallet_transactions
  for select to authenticated using ((select auth.uid()) = user_id);

grant select on public.wallets, public.deposit_channels, public.deposit_requests, public.services, public.wallet_transactions to authenticated;
grant all on public.wallets, public.deposit_channels, public.deposit_requests, public.services, public.wallet_transactions to service_role;

create or replace function private.reserve_funds(p_wallet_id uuid, p_amount numeric, p_idempotency_key text)
returns uuid language plpgsql security definer set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_wallet public.wallets%rowtype;
  v_existing public.wallet_transactions%rowtype;
  v_txn_id uuid;
  v_hash text;
begin
  if v_user_id is null then raise exception 'authentication required' using errcode = '28000'; end if;
  if p_amount is null or p_amount <= 0 or p_amount <> round(p_amount, 2) then
    raise exception 'amount must be positive with at most 2 decimals' using errcode = '22023';
  end if;
  if p_idempotency_key is null or length(p_idempotency_key) not between 8 and 200 then
    raise exception 'invalid idempotency key' using errcode = '22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_user_id::text || ':' || p_idempotency_key, 0));
  v_hash := pg_catalog.md5('reserve|' || p_wallet_id::text || '|' || p_amount::text);
  select * into v_existing from public.wallet_transactions where user_id = v_user_id and idempotency_key = p_idempotency_key;
  if found then
    if v_existing.request_hash <> v_hash then raise exception 'idempotency key reused with different request' using errcode = '22023'; end if;
    return v_existing.id;
  end if;
  select * into v_wallet from public.wallets where id = p_wallet_id and user_id = v_user_id for update;
  if not found then raise exception 'wallet not found' using errcode = 'P0002'; end if;
  if v_wallet.available_balance < p_amount then raise exception 'insufficient available balance' using errcode = '22003'; end if;
  update public.wallets set available_balance = available_balance - p_amount,
    held_balance = held_balance + p_amount, updated_at = now() where id = v_wallet.id;
  insert into public.wallet_transactions(user_id, wallet_id, operation, status, amount, currency, idempotency_key, request_hash)
  values (v_user_id, v_wallet.id, 'reserve', 'reserved', p_amount, v_wallet.currency, p_idempotency_key, v_hash)
  returning id into v_txn_id;
  return v_txn_id;
end;
$$;

create or replace function private.finalize_reservation(p_reservation_id uuid, p_action text, p_idempotency_key text)
returns uuid language plpgsql security definer set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_reservation public.wallet_transactions%rowtype;
  v_existing public.wallet_transactions%rowtype;
  v_txn_id uuid;
  v_hash text;
begin
  if v_user_id is null then raise exception 'authentication required' using errcode = '28000'; end if;
  if p_action not in ('capture', 'release') then raise exception 'action must be capture or release' using errcode = '22023'; end if;
  if p_idempotency_key is null or length(p_idempotency_key) not between 8 and 200 then
    raise exception 'invalid idempotency key' using errcode = '22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_user_id::text || ':' || p_idempotency_key, 0));
  v_hash := pg_catalog.md5(p_action || '|' || p_reservation_id::text);
  select * into v_existing from public.wallet_transactions where user_id = v_user_id and idempotency_key = p_idempotency_key;
  if found then
    if v_existing.request_hash <> v_hash then raise exception 'idempotency key reused with different request' using errcode = '22023'; end if;
    return v_existing.id;
  end if;
  select * into v_reservation from public.wallet_transactions
    where id = p_reservation_id and user_id = v_user_id and operation = 'reserve' for update;
  if not found then raise exception 'reservation not found' using errcode = 'P0002'; end if;
  if v_reservation.status <> 'reserved' then raise exception 'reservation already finalized' using errcode = '55000'; end if;
  perform 1 from public.wallets where id = v_reservation.wallet_id and user_id = v_user_id for update;
  if not found then raise exception 'wallet not found' using errcode = 'P0002'; end if;
  if p_action = 'capture' then
    update public.wallets set held_balance = held_balance - v_reservation.amount, updated_at = now() where id = v_reservation.wallet_id;
    update public.wallet_transactions set status = 'completed' where id = p_reservation_id;
  else
    update public.wallets set held_balance = held_balance - v_reservation.amount,
      available_balance = available_balance + v_reservation.amount, updated_at = now() where id = v_reservation.wallet_id;
    update public.wallet_transactions set status = 'released' where id = p_reservation_id;
  end if;
  insert into public.wallet_transactions(user_id, wallet_id, operation, status, amount, currency, idempotency_key, request_hash, parent_transaction_id)
  values (v_user_id, v_reservation.wallet_id, p_action, 'completed', v_reservation.amount, v_reservation.currency, p_idempotency_key, v_hash, p_reservation_id)
  returning id into v_txn_id;
  return v_txn_id;
end;
$$;

revoke all on function private.reserve_funds(uuid, numeric, text) from public, anon;
revoke all on function private.finalize_reservation(uuid, text, text) from public, anon;
grant execute on function private.reserve_funds(uuid, numeric, text) to authenticated;
grant execute on function private.finalize_reservation(uuid, text, text) to authenticated;
