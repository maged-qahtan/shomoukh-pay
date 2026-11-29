-- Bind each reservation to a real service and enforce currency equality.
-- Apply after 20261128193631_initial_wallet_core.sql.

revoke all on function private.reserve_funds(uuid, numeric, text)
  from public, anon, authenticated;

create or replace function private.reserve_funds(
  p_wallet_id uuid,
  p_service_id uuid,
  p_amount numeric,
  p_idempotency_key text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_wallet public.wallets%rowtype;
  v_service public.services%rowtype;
  v_existing public.wallet_transactions%rowtype;
  v_txn_id uuid;
  v_hash text;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;

  if p_amount is null or p_amount <= 0 or p_amount <> round(p_amount, 2) then
    raise exception 'amount must be positive with at most 2 decimals' using errcode = '22023';
  end if;

  if p_idempotency_key is null or length(p_idempotency_key) not between 8 and 200 then
    raise exception 'invalid idempotency key' using errcode = '22023';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_user_id::text || ':' || p_idempotency_key, 0)
  );

  v_hash := pg_catalog.md5(
    'reserve|' || p_wallet_id::text || '|' || p_service_id::text || '|' || p_amount::text
  );

  select * into v_existing
  from public.wallet_transactions
  where user_id = v_user_id and idempotency_key = p_idempotency_key;

  if found then
    if v_existing.request_hash <> v_hash then
      raise exception 'idempotency key reused with different request' using errcode = '22023';
    end if;
    return v_existing.id;
  end if;

  select * into v_wallet
  from public.wallets
  where id = p_wallet_id and user_id = v_user_id
  for update;

  if not found then
    raise exception 'wallet not found' using errcode = 'P0002';
  end if;

  select * into v_service
  from public.services
  where id = p_service_id and is_active = true;

  if not found then
    raise exception 'active service not found' using errcode = 'P0002';
  end if;

  if v_wallet.currency <> v_service.wallet_currency
     or v_wallet.currency <> v_service.settlement_currency then
    raise exception 'wallet, service and settlement currencies must match; conversion is disabled'
      using errcode = '22023';
  end if;

  if v_wallet.available_balance < p_amount then
    raise exception 'insufficient available balance' using errcode = '22003';
  end if;

  update public.wallets
  set available_balance = available_balance - p_amount,
      held_balance = held_balance + p_amount,
      updated_at = now()
  where id = v_wallet.id;

  insert into public.wallet_transactions(
    user_id, wallet_id, operation, status, amount, currency,
    idempotency_key, request_hash
  )
  values (
    v_user_id, v_wallet.id, 'reserve', 'reserved', p_amount, v_wallet.currency,
    p_idempotency_key, v_hash
  )
  returning id into v_txn_id;

  return v_txn_id;
end;
$$;

grant execute on function private.reserve_funds(uuid, uuid, numeric, text)
  to authenticated;

-- Keep the old signature unavailable to client roles.
revoke all on function private.reserve_funds(uuid, numeric, text)
  from public, anon, authenticated;

-- Remove the superseded API signature after replacing it with the service-bound version.
drop function if exists private.reserve_funds(uuid, numeric, text);
