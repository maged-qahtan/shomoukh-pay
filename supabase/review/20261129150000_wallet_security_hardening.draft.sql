-- REVIEW DRAFT ONLY — DO NOT APPLY.
-- Prepared from the live definitions/ACL snapshot on 2026-11-29.
-- Requires security review and a separately approved deployment plan.
-- Reject vch: idempotency keys case-insensitively inside both wallet routines.
-- Deliberately do not add a CHECK constraint to wallet_transactions.

CREATE OR REPLACE FUNCTION private.reserve_funds(p_wallet_id uuid, p_service_id uuid, p_amount numeric, p_idempotency_key text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  if p_idempotency_key is not null
     and pg_catalog.lower(pg_catalog.left(p_idempotency_key, 4)) = 'vch:' then
    raise exception 'voucher idempotency keys are not accepted by wallet reservations'
      using errcode = '22023';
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

  select * into v_existing from public.wallet_transactions
    where user_id = v_user_id and idempotency_key = p_idempotency_key;
  if found then
    if v_existing.request_hash <> v_hash then
      raise exception 'idempotency key reused with different request' using errcode = '22023';
    end if;
    return v_existing.id;
  end if;

  select * into v_wallet from public.wallets
    where id = p_wallet_id and user_id = v_user_id for update;
  if not found then raise exception 'wallet not found' using errcode = 'P0002'; end if;

  select * into v_service from public.services
    where id = p_service_id and is_active = true;
  if not found then raise exception 'active service not found' using errcode = 'P0002'; end if;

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
    user_id, wallet_id, operation, status, amount, currency, idempotency_key, request_hash
  ) values (
    v_user_id, v_wallet.id, 'reserve', 'reserved', p_amount, v_wallet.currency,
    p_idempotency_key, v_hash
  ) returning id into v_txn_id;
  return v_txn_id;
end;
$function$;

CREATE OR REPLACE FUNCTION private.finalize_reservation(p_reservation_id uuid, p_action text, p_idempotency_key text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_reservation public.wallet_transactions%rowtype;
  v_existing public.wallet_transactions%rowtype;
  v_txn_id uuid;
  v_hash text;
begin
  if v_user_id is null then raise exception 'authentication required' using errcode = '28000'; end if;
  if p_idempotency_key is not null
     and pg_catalog.lower(pg_catalog.left(p_idempotency_key, 4)) = 'vch:' then
    raise exception 'voucher idempotency keys are not accepted by wallet reservations'
      using errcode = '22023';
  end if;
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
$function$;

CREATE OR REPLACE FUNCTION public.wallet_reserve(p_wallet_id uuid, p_service_id uuid, p_amount numeric, p_idempotency_key text)
 RETURNS uuid
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO ''
AS $function$
  select private.reserve_funds(p_wallet_id, p_service_id, p_amount, p_idempotency_key);
$function$;

CREATE OR REPLACE FUNCTION public.wallet_finalize_reservation(p_reservation_id uuid, p_action text, p_idempotency_key text)
 RETURNS uuid
 LANGUAGE sql
 SECURITY INVOKER
 SET search_path TO ''
AS $function$
  select private.finalize_reservation(p_reservation_id, p_action, p_idempotency_key);
$function$;

-- Internal routines: revoke inherited/public execution; retain authenticated
-- execution required by the SECURITY INVOKER public wrappers.
REVOKE ALL ON FUNCTION private.reserve_funds(uuid, uuid, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.reserve_funds(uuid, uuid, numeric, text) TO authenticated;
REVOKE ALL ON FUNCTION private.finalize_reservation(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.finalize_reservation(uuid, text, text) TO authenticated;

-- Public wrappers remain SECURITY INVOKER and callable by authenticated users only.
REVOKE ALL ON FUNCTION public.wallet_reserve(uuid, uuid, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wallet_reserve(uuid, uuid, numeric, text) TO authenticated;
REVOKE ALL ON FUNCTION public.wallet_finalize_reservation(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wallet_finalize_reservation(uuid, text, text) TO authenticated;

-- Remove anon and broad authenticated table ACLs; restore SELECT only.
-- Existing RLS policies remain responsible for row-level access.
REVOKE ALL PRIVILEGES ON TABLE public.wallets, public.wallet_transactions,
  public.deposit_channels, public.deposit_requests, public.services FROM anon;
REVOKE ALL PRIVILEGES ON TABLE public.wallets, public.wallet_transactions,
  public.deposit_channels, public.deposit_requests, public.services FROM authenticated;
GRANT SELECT ON TABLE public.wallets, public.wallet_transactions,
  public.deposit_channels, public.deposit_requests, public.services TO authenticated;


-- SP-002 finalizer lockdown: this draft must not re-enable direct client capture.
-- The service-order SECURITY DEFINER owner retains internal execution.
REVOKE ALL ON FUNCTION private.finalize_reservation(uuid, text, text)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.wallet_finalize_reservation(uuid, text, text)
  FROM PUBLIC, anon, authenticated, service_role;
