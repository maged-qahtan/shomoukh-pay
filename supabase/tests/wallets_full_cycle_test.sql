-- FULL CYCLE SMOKE TEST — run in Supabase SQL Editor as postgres.
-- Replace the email below with a dedicated, confirmed Auth test user's email.
-- All test rows and balance changes are rolled back at the end.
-- This simulates deposit approval inside a trusted SQL Editor transaction;
-- it is NOT a production deposit-approval endpoint.

begin;

do $$
declare
  v_email text := 'test-user@example.com'; -- CHANGE THIS
  v_user_id uuid;
  v_wallet_old uuid;
  v_wallet_new uuid;
  v_channel_old uuid;
  v_channel_new uuid;
  v_service_old uuid;
  v_service_new uuid;
  v_deposit_old uuid;
  v_deposit_new uuid;
  v_reserve_old uuid;
  v_reserve_new uuid;
  v_capture_old uuid;
  v_release_new uuid;
  v_again uuid;
  v_avail numeric(20,2);
  v_held numeric(20,2);
  v_suffix text := replace(gen_random_uuid()::text, '-', '');
begin
  select id into v_user_id from auth.users where lower(email) = lower(v_email);
  if v_user_id is null then
    raise exception 'TEST SETUP: no auth.users row for %. Create this test user first.', v_email;
  end if;

  -- Make auth.uid() available to the SECURITY DEFINER wallet RPCs.
  perform set_config('request.jwt.claim.sub', v_user_id::text, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);

  -- Create the two separate test wallets. The test user should be dedicated.
  insert into public.wallets(user_id, currency)
  values (v_user_id, 'YER_OLD')
  on conflict (user_id, currency) do nothing;

  insert into public.wallets(user_id, currency)
  values (v_user_id, 'YER_NEW')
  on conflict (user_id, currency) do nothing;

  select id into v_wallet_old from public.wallets
    where user_id = v_user_id and currency = 'YER_OLD';
  select id into v_wallet_new from public.wallets
    where user_id = v_user_id and currency = 'YER_NEW';

  -- Avoid contaminating pre-existing test balances; use a fresh dedicated test account.
  if exists (
    select 1 from public.wallets
    where id in (v_wallet_old, v_wallet_new)
      and (available_balance <> 0 or held_balance <> 0)
  ) then
    raise exception 'TEST SETUP: both test wallets must start with zero available and held balances';
  end if;

  -- Test-only channel records, each bound to exactly one currency.
  insert into public.deposit_channels(code, display_name, currency)
  values ('test_old_' || v_suffix, 'TEST YER_OLD', 'YER_OLD')
  returning id into v_channel_old;

  insert into public.deposit_channels(code, display_name, currency)
  values ('test_new_' || v_suffix, 'TEST YER_NEW', 'YER_NEW')
  returning id into v_channel_new;

  -- A mismatched channel/currency pair must fail its composite foreign key.
  begin
    insert into public.deposit_requests(user_id, channel_id, currency, amount)
    values (v_user_id, v_channel_old, 'YER_NEW', 10);
    raise exception 'FAIL: deposit request accepted mismatched channel currency';
  exception when foreign_key_violation then
    raise notice 'PASS: mismatched deposit channel rejected';
  end;

  -- Matching deposit requests for both currencies.
  insert into public.deposit_requests(user_id, channel_id, currency, amount, status)
  values (v_user_id, v_channel_old, 'YER_OLD', 100, 'approved')
  returning id into v_deposit_old;

  insert into public.deposit_requests(user_id, channel_id, currency, amount, status)
  values (v_user_id, v_channel_new, 'YER_NEW', 200, 'approved')
  returning id into v_deposit_new;

  -- Trusted SQL Editor simulation of approved deposit credit.
  update public.wallets set available_balance = available_balance + 100
    where id = v_wallet_old;
  update public.wallets set available_balance = available_balance + 200
    where id = v_wallet_new;

  insert into public.wallet_transactions(
    user_id, wallet_id, operation, status, amount, currency, idempotency_key, request_hash
  ) values
    (v_user_id, v_wallet_old, 'credit', 'completed', 100, 'YER_OLD',
     'test-deposit-old-' || v_suffix, md5('deposit-old-' || v_suffix)),
    (v_user_id, v_wallet_new, 'credit', 'completed', 200, 'YER_NEW',
     'test-deposit-new-' || v_suffix, md5('deposit-new-' || v_suffix));

  -- Matching service definitions.
  insert into public.services(code, display_name, wallet_currency, settlement_currency)
  values ('test_service_old_' || v_suffix, 'TEST service OLD', 'YER_OLD', 'YER_OLD')
  returning id into v_service_old;

  insert into public.services(code, display_name, wallet_currency, settlement_currency)
  values ('test_service_new_' || v_suffix, 'TEST service NEW', 'YER_NEW', 'YER_NEW')
  returning id into v_service_new;

  -- Service table must reject an internally mismatched settlement currency.
  begin
    insert into public.services(code, display_name, wallet_currency, settlement_currency)
    values ('test_bad_service_' || v_suffix, 'MUST FAIL', 'YER_OLD', 'YER_NEW');
    raise exception 'FAIL: mismatched service definition accepted';
  exception when check_violation then
    raise notice 'PASS: service with mismatched wallet/settlement currency rejected';
  end;

  -- Service mismatch at reservation time must fail, even though the service itself is valid.
  begin
    perform private.reserve_funds(
      v_wallet_new, v_service_old, 10, 'test-wrong-service-' || v_suffix
    );
    raise exception 'FAIL: reservation accepted service with wrong currency';
  exception when sqlstate '22023' then
    raise notice 'PASS: reservation with wrong-currency service rejected';
  end;

  -- OLD wallet: reserve 30, retry same key, then capture/settle and retry.
  v_reserve_old := private.reserve_funds(
    v_wallet_old, v_service_old, 30, 'test-reserve-old-' || v_suffix
  );
  v_again := private.reserve_funds(
    v_wallet_old, v_service_old, 30, 'test-reserve-old-' || v_suffix
  );
  if v_again <> v_reserve_old then
    raise exception 'FAIL: reserve retry did not return original transaction';
  end if;

  select available_balance, held_balance into v_avail, v_held
    from public.wallets where id = v_wallet_old;
  if v_avail <> 70 or v_held <> 30 then
    raise exception 'FAIL: OLD reserve balances wrong: available %, held %', v_avail, v_held;
  end if;

  -- Reusing same key with a different amount must fail.
  begin
    perform private.reserve_funds(
      v_wallet_old, v_service_old, 31, 'test-reserve-old-' || v_suffix
    );
    raise exception 'FAIL: idempotency key accepted different payload';
  exception when sqlstate '22023' then
    raise notice 'PASS: same idempotency key with changed payload rejected';
  end;

  v_capture_old := private.finalize_reservation(
    v_reserve_old, 'capture', 'test-capture-old-' || v_suffix
  );
  v_again := private.finalize_reservation(
    v_reserve_old, 'capture', 'test-capture-old-' || v_suffix
  );
  if v_again <> v_capture_old then
    raise exception 'FAIL: capture retry did not return original transaction';
  end if;

  select available_balance, held_balance into v_avail, v_held
    from public.wallets where id = v_wallet_old;
  if v_avail <> 70 or v_held <> 0 then
    raise exception 'FAIL: OLD capture balances wrong: available %, held %', v_avail, v_held;
  end if;

  -- NEW wallet: reserve 50, retry same key, then release and retry.
  v_reserve_new := private.reserve_funds(
    v_wallet_new, v_service_new, 50, 'test-reserve-new-' || v_suffix
  );
  v_again := private.reserve_funds(
    v_wallet_new, v_service_new, 50, 'test-reserve-new-' || v_suffix
  );
  if v_again <> v_reserve_new then
    raise exception 'FAIL: NEW reserve retry did not return original transaction';
  end if;

  select available_balance, held_balance into v_avail, v_held
    from public.wallets where id = v_wallet_new;
  if v_avail <> 150 or v_held <> 50 then
    raise exception 'FAIL: NEW reserve balances wrong: available %, held %', v_avail, v_held;
  end if;

  v_release_new := private.finalize_reservation(
    v_reserve_new, 'release', 'test-release-new-' || v_suffix
  );
  v_again := private.finalize_reservation(
    v_reserve_new, 'release', 'test-release-new-' || v_suffix
  );
  if v_again <> v_release_new then
    raise exception 'FAIL: release retry did not return original transaction';
  end if;

  select available_balance, held_balance into v_avail, v_held
    from public.wallets where id = v_wallet_new;
  if v_avail <> 200 or v_held <> 0 then
    raise exception 'FAIL: NEW release balances wrong: available %, held %', v_avail, v_held;
  end if;

  -- Verify ledger state and currency isolation.
  if (select count(*) from public.wallet_transactions
      where user_id = v_user_id and idempotency_key in
        ('test-reserve-old-' || v_suffix, 'test-capture-old-' || v_suffix,
         'test-reserve-new-' || v_suffix, 'test-release-new-' || v_suffix)) <> 4 then
    raise exception 'FAIL: duplicate ledger rows detected or expected rows missing';
  end if;

  if exists (
    select 1 from public.wallet_transactions t
    join public.wallets w on w.id = t.wallet_id
    where t.user_id = v_user_id and t.currency <> w.currency
  ) then
    raise exception 'FAIL: cross-currency wallet transaction detected';
  end if;

  raise notice 'PASS: full cycle completed. OLD: 70 available / 0 held after capture. NEW: 200 available / 0 held after release.';
end;
$$;

rollback;

select 'PASS: all full-cycle checks completed; transaction rolled back and no test balance persisted' as result;
