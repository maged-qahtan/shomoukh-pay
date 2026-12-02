-- Read-only API views and isolated wallet provisioning.
begin;

grant usage on schema wallet_core to service_role;

create or replace view public.my_wallets with (security_invoker = true) as
select currency, available_minor, reserved_minor, created_at, updated_at
from wallet_core.wallets
where user_id = (select auth.uid());

create or replace view public.my_service_orders with (security_invoker = true) as
select id, service_code, currency, amount_minor, status, created_at, updated_at,
       captured_at, released_at
from wallet_core.service_orders
where user_id = (select auth.uid());

create or replace view public.my_wallet_transactions with (security_invoker = true) as
select id, order_id, currency, kind, amount_minor, created_at
from wallet_core.wallet_transactions
where user_id = (select auth.uid());

grant select on public.my_wallets, public.my_service_orders,
  public.my_wallet_transactions to authenticated;

create or replace function wallet_core.provision_user_wallets(p_user_id uuid)
returns void language plpgsql security definer
set search_path = pg_catalog, wallet_core
as $$
begin
  perform wallet_core.assert_service_worker();
  if p_user_id is null or not exists(select 1 from auth.users where id=p_user_id) then
    raise exception 'valid_user_required' using errcode='22023';
  end if;
  insert into wallet_core.wallets(user_id,currency)
  values(p_user_id,'YER_OLD'),(p_user_id,'YER_NEW')
  on conflict (user_id,currency) do nothing;
end;
$$;

create or replace function public.worker_provision_user_wallets(p_user_id uuid)
returns void language sql security invoker
set search_path = pg_catalog, wallet_core
as $$ select wallet_core.provision_user_wallets(p_user_id); $$;

revoke all on function wallet_core.provision_user_wallets(uuid) from public, anon, authenticated;
revoke all on function public.worker_provision_user_wallets(uuid) from public, anon, authenticated;
grant execute on function wallet_core.provision_user_wallets(uuid) to service_role;
grant execute on function public.worker_provision_user_wallets(uuid) to service_role;

commit;
