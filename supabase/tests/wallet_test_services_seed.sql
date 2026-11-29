-- Test-only service rows required by private.reserve_funds.
-- These are not providers, payment integrations, or production catalog entries.
insert into public.services(code, display_name, wallet_currency, settlement_currency, is_active)
values
  ('wallet_test_yer_old', 'TEST ONLY — Wallet reserve YER_OLD', 'YER_OLD', 'YER_OLD', true),
  ('wallet_test_yer_new', 'TEST ONLY — Wallet reserve YER_NEW', 'YER_NEW', 'YER_NEW', true)
on conflict (code) do nothing;

-- Verify the existing rows still have the intended isolated currency pairing.
do $$
begin
  if not exists (select 1 from public.services where code='wallet_test_yer_old' and wallet_currency='YER_OLD' and settlement_currency='YER_OLD' and is_active) then
    raise exception 'wallet_test_yer_old is missing or has an unexpected configuration';
  end if;
  if not exists (select 1 from public.services where code='wallet_test_yer_new' and wallet_currency='YER_NEW' and settlement_currency='YER_NEW' and is_active) then
    raise exception 'wallet_test_yer_new is missing or has an unexpected configuration';
  end if;
end $$;
