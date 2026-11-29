-- Minimal browser RPC surface for the step-2 test tool.
-- Public wrappers are SECURITY INVOKER; the underlying private routines remain SECURITY DEFINER
-- and enforce auth.uid(), ownership, idempotency and currency equality.
create or replace function public.wallet_reserve(
  p_wallet_id uuid,
  p_service_id uuid,
  p_amount numeric,
  p_idempotency_key text
)
returns uuid
language sql
security invoker
set search_path = ''
as $$
  select private.reserve_funds(p_wallet_id, p_service_id, p_amount, p_idempotency_key);
$$;

create or replace function public.wallet_finalize_reservation(
  p_reservation_id uuid,
  p_action text,
  p_idempotency_key text
)
returns uuid
language sql
security invoker
set search_path = ''
as $$
  select private.finalize_reservation(p_reservation_id, p_action, p_idempotency_key);
$$;

revoke all on function public.wallet_reserve(uuid, uuid, numeric, text) from public, anon;
revoke all on function public.wallet_finalize_reservation(uuid, text, text) from public, anon;
grant execute on function public.wallet_reserve(uuid, uuid, numeric, text) to authenticated;
grant execute on function public.wallet_finalize_reservation(uuid, text, text) to authenticated;

-- RLS does not protect TRUNCATE and must not be paired with broad direct write grants.
-- Clients read only; all balance/ledger mutations go through the atomic RPC routines.
revoke all privileges on table public.wallets, public.wallet_transactions from anon, authenticated;
grant select on table public.wallets, public.wallet_transactions to authenticated;
revoke all privileges on table public.services from anon, authenticated;
grant select on table public.services to authenticated;
