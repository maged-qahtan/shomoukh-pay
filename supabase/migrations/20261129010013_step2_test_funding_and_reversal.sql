-- Step 2 only: tightly scoped, operator-only test funding and reversal.
-- Fixed account and fixed amount; no client/API execution is granted.
create or replace function private.post_wallet_test_funding(
  p_currency text,
  p_idempotency_key text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id constant uuid := '125384ca-9364-4ebf-9bbe-0916fa7d4c95';
  v_wallet public.wallets%rowtype;
  v_existing public.wallet_transactions%rowtype;
  v_txn_id uuid;
  v_hash text;
begin
  if p_currency not in ('YER_OLD', 'YER_NEW') then
    raise exception 'unsupported test currency' using errcode = '22023';
  end if;
  if p_idempotency_key is null
     or length(p_idempotency_key) not between 8 and 200
     or p_idempotency_key not like 'step2-test-fund:%' then
    raise exception 'test funding key must use step2-test-fund: prefix' using errcode = '22023';
  end if;

  v_hash := pg_catalog.md5('step2-test-fund|100.00|' || p_currency || '|' || v_user_id::text);
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_user_id::text || ':' || p_idempotency_key, 0)
  );

  select * into v_existing
  from public.wallet_transactions
  where user_id = v_user_id and idempotency_key = p_idempotency_key;
  if found then
    if v_existing.request_hash <> v_hash
       or v_existing.operation <> 'credit'
       or v_existing.amount <> 100.00
       or v_existing.currency <> p_currency then
      raise exception 'idempotency key reused with different test funding request' using errcode = '22023';
    end if;
    return v_existing.id;
  end if;

  select * into v_wallet
  from public.wallets
  where user_id = v_user_id and currency = p_currency
  for update;
  if not found then
    raise exception 'test wallet not found for user and currency' using errcode = 'P0002';
  end if;

  update public.wallets
  set available_balance = available_balance + 100.00,
      updated_at = pg_catalog.now()
  where id = v_wallet.id;

  insert into public.wallet_transactions(
    user_id, wallet_id, operation, status, amount, currency,
    idempotency_key, request_hash
  ) values (
    v_user_id, v_wallet.id, 'credit', 'completed', 100.00, p_currency,
    p_idempotency_key, v_hash
  )
  returning id into v_txn_id;

  return v_txn_id;
end;
$function$;

create or replace function private.reverse_wallet_test_funding(
  p_funding_transaction_id uuid,
  p_idempotency_key text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id constant uuid := '125384ca-9364-4ebf-9bbe-0916fa7d4c95';
  v_funding public.wallet_transactions%rowtype;
  v_wallet public.wallets%rowtype;
  v_existing public.wallet_transactions%rowtype;
  v_txn_id uuid;
  v_hash text;
begin
  if p_idempotency_key is null
     or length(p_idempotency_key) not between 8 and 200
     or p_idempotency_key not like 'step2-test-reverse:%' then
    raise exception 'test reversal key must use step2-test-reverse: prefix' using errcode = '22023';
  end if;

  v_hash := pg_catalog.md5('step2-test-reverse|' || p_funding_transaction_id::text || '|' || v_user_id::text);
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_user_id::text || ':' || p_idempotency_key, 0)
  );

  select * into v_existing
  from public.wallet_transactions
  where user_id = v_user_id and idempotency_key = p_idempotency_key;
  if found then
    if v_existing.request_hash <> v_hash
       or v_existing.operation <> 'debit'
       or v_existing.parent_transaction_id <> p_funding_transaction_id then
      raise exception 'idempotency key reused with different reversal request' using errcode = '22023';
    end if;
    return v_existing.id;
  end if;

  select * into v_funding
  from public.wallet_transactions
  where id = p_funding_transaction_id
    and user_id = v_user_id
    and operation = 'credit'
    and status = 'completed'
    and amount = 100.00
    and currency in ('YER_OLD', 'YER_NEW')
    and idempotency_key like 'step2-test-fund:%'
  for update;
  if not found then
    raise exception 'eligible step 2 test funding transaction not found' using errcode = 'P0002';
  end if;

  select * into v_wallet
  from public.wallets
  where id = v_funding.wallet_id
    and user_id = v_user_id
    and currency = v_funding.currency
  for update;
  if not found then
    raise exception 'funded test wallet not found' using errcode = 'P0002';
  end if;

  if v_wallet.available_balance < v_funding.amount then
    raise exception 'test funds are not fully available; release or settle test reservations before reversal' using errcode = '55000';
  end if;

  update public.wallets
  set available_balance = available_balance - v_funding.amount,
      updated_at = pg_catalog.now()
  where id = v_wallet.id;

  insert into public.wallet_transactions(
    user_id, wallet_id, operation, status, amount, currency,
    idempotency_key, request_hash, parent_transaction_id
  ) values (
    v_user_id, v_wallet.id, 'debit', 'completed', v_funding.amount, v_funding.currency,
    p_idempotency_key, v_hash, p_funding_transaction_id
  )
  returning id into v_txn_id;

  return v_txn_id;
end;
$function$;

revoke all on function private.post_wallet_test_funding(text, text) from public, anon, authenticated, service_role;
revoke all on function private.reverse_wallet_test_funding(uuid, text) from public, anon, authenticated, service_role;
grant execute on function private.post_wallet_test_funding(text, text) to postgres;
grant execute on function private.reverse_wallet_test_funding(uuid, text) to postgres;

comment on function private.post_wallet_test_funding(text, text) is
'Step 2 test-only funding: fixed test user, fixed 100.00 amount, YER_OLD/YER_NEW only; postgres operator only.';
comment on function private.reverse_wallet_test_funding(uuid, text) is
'Step 2 test-only reversal: reverses one eligible 100.00 test credit by linked debit; postgres operator only.';
