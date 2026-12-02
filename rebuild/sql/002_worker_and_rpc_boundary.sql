-- Worker lifecycle and public RPC boundary for clean core v1.
begin;

grant usage on schema wallet_core to service_role;

alter table wallet_core.payment_proofs
  add column outcome text not null default 'success'
  check (outcome in ('success','failure'));

create or replace function wallet_core.assert_service_worker()
returns void language plpgsql security definer
set search_path = pg_catalog
as $$
begin
  if coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'worker_only' using errcode='42501';
  end if;
end;
$$;

create or replace function wallet_core.start_order_execution(p_order_id uuid)
returns void language plpgsql security definer
set search_path = pg_catalog, wallet_core
as $$
begin
  perform wallet_core.assert_service_worker();
  update wallet_core.service_orders
     set status='executing',updated_at=now()
   where id=p_order_id and status='reserved';
  if not found then raise exception 'order_not_reservable_for_execution' using errcode='55000'; end if;
end;
$$;

create or replace function wallet_core.record_verified_provider_proof(
  p_order_id uuid,
  p_provider_code text,
  p_provider_reference text,
  p_evidence_digest text,
  p_outcome text
) returns void language plpgsql security definer
set search_path = pg_catalog, wallet_core
as $$
begin
  perform wallet_core.assert_service_worker();
  if p_order_id is null
     or p_provider_code is null or length(btrim(p_provider_code)) not between 1 and 80
     or p_provider_reference is null or length(btrim(p_provider_reference)) not between 1 and 200
     or p_evidence_digest is null or length(btrim(p_evidence_digest)) not between 20 and 256
     or p_outcome not in ('success','failure') then
    raise exception 'invalid_provider_evidence' using errcode='22023';
  end if;
  if not exists(select 1 from wallet_core.service_orders where id=p_order_id and status='executing') then
    raise exception 'order_not_executing' using errcode='55000';
  end if;
  insert into wallet_core.payment_proofs(
    order_id,provider_code,provider_reference,evidence_digest,outcome,verified_at
  ) values (
    p_order_id,p_provider_code,p_provider_reference,p_evidence_digest,p_outcome,now()
  );
end;
$$;

create or replace function wallet_core.capture_verified_order(p_order_id uuid)
returns void language plpgsql security definer
set search_path = pg_catalog, wallet_core
as $$
declare
  v_order wallet_core.service_orders%rowtype;
  v_proof wallet_core.payment_proofs%rowtype;
begin
  perform wallet_core.assert_service_worker();
  select * into v_order from wallet_core.service_orders where id=p_order_id for update;
  if not found then raise exception 'order_not_found' using errcode='P0002'; end if;
  if v_order.status <> 'executing' then raise exception 'order_not_executing' using errcode='55000'; end if;
  select * into v_proof from wallet_core.payment_proofs where order_id=p_order_id;
  if not found or v_proof.verified_at is null or v_proof.outcome <> 'success' then
    raise exception 'verified_success_proof_required' using errcode='55000';
  end if;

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

create or replace function wallet_core.release_failed_order(p_order_id uuid)
returns void language plpgsql security definer
set search_path = pg_catalog, wallet_core
as $$
declare
  v_order wallet_core.service_orders%rowtype;
  v_proof wallet_core.payment_proofs%rowtype;
begin
  perform wallet_core.assert_service_worker();
  select * into v_order from wallet_core.service_orders where id=p_order_id for update;
  if not found then raise exception 'order_not_found' using errcode='P0002'; end if;
  if v_order.status <> 'executing' then raise exception 'order_not_executing' using errcode='55000'; end if;
  select * into v_proof from wallet_core.payment_proofs where order_id=p_order_id;
  if not found or v_proof.verified_at is null or v_proof.outcome <> 'failure' then
    raise exception 'verified_failure_proof_required' using errcode='55000';
  end if;

  update wallet_core.wallets
     set available_minor=available_minor+v_order.amount_minor,
         reserved_minor=reserved_minor-v_order.amount_minor,
         updated_at=now()
   where user_id=v_order.user_id and currency=v_order.currency
     and reserved_minor >= v_order.amount_minor;
  if not found then raise exception 'wallet_reservation_invariant_failed' using errcode='23514'; end if;
  update wallet_core.service_orders set status='released',released_at=now(),updated_at=now()
   where id=p_order_id;
  insert into wallet_core.wallet_transactions(user_id,order_id,currency,kind,amount_minor,idempotency_key)
  values(v_order.user_id,p_order_id,v_order.currency,'release',v_order.amount_minor,gen_random_uuid());
  insert into wallet_core.reconciliation_events(order_id,event_type,actor_role,evidence_reference)
  values(p_order_id,'release','service_role',v_proof.provider_reference);
end;
$$;

-- PostgREST-facing wrappers. The wallet_core schema remains unexposed.
create or replace function public.reserve_order(
  p_idempotency_key uuid,p_service_code text,p_currency text,p_amount_minor bigint
) returns uuid language sql security invoker
set search_path = pg_catalog, wallet_core
as $$ select wallet_core.reserve_order(p_idempotency_key,p_service_code,p_currency,p_amount_minor); $$;

create or replace function public.release_order(
  p_order_id uuid,p_idempotency_key uuid
) returns void language sql security invoker
set search_path = pg_catalog, wallet_core
as $$ select wallet_core.release_order(p_order_id,p_idempotency_key); $$;

create or replace function public.worker_start_order_execution(p_order_id uuid)
returns void language sql security invoker
set search_path = pg_catalog, wallet_core
as $$ select wallet_core.start_order_execution(p_order_id); $$;

create or replace function public.worker_record_provider_proof(
  p_order_id uuid,p_provider_code text,p_provider_reference text,
  p_evidence_digest text,p_outcome text
) returns void language sql security invoker
set search_path = pg_catalog, wallet_core
as $$ select wallet_core.record_verified_provider_proof(
  p_order_id,p_provider_code,p_provider_reference,p_evidence_digest,p_outcome
); $$;

create or replace function public.worker_capture_order(p_order_id uuid)
returns void language sql security invoker
set search_path = pg_catalog, wallet_core
as $$ select wallet_core.capture_verified_order(p_order_id); $$;

create or replace function public.worker_release_failed_order(p_order_id uuid)
returns void language sql security invoker
set search_path = pg_catalog, wallet_core
as $$ select wallet_core.release_failed_order(p_order_id); $$;

revoke all on function wallet_core.assert_service_worker() from public, anon, authenticated;
revoke all on function wallet_core.start_order_execution(uuid) from public, anon, authenticated;
revoke all on function wallet_core.record_verified_provider_proof(uuid,text,text,text,text) from public, anon, authenticated;
revoke all on function wallet_core.release_failed_order(uuid) from public, anon, authenticated;
revoke all on function public.reserve_order(uuid,text,text,bigint) from public, anon;
revoke all on function public.release_order(uuid,uuid) from public, anon;
revoke all on function public.worker_start_order_execution(uuid) from public, anon, authenticated;
revoke all on function public.worker_record_provider_proof(uuid,text,text,text,text) from public, anon, authenticated;
revoke all on function public.worker_capture_order(uuid) from public, anon, authenticated;
revoke all on function public.worker_release_failed_order(uuid) from public, anon, authenticated;

grant execute on function public.reserve_order(uuid,text,text,bigint) to authenticated;
grant execute on function public.release_order(uuid,uuid) to authenticated;
grant execute on function wallet_core.start_order_execution(uuid) to service_role;
grant execute on function wallet_core.record_verified_provider_proof(uuid,text,text,text,text) to service_role;
grant execute on function wallet_core.release_failed_order(uuid) to service_role;
grant execute on function public.worker_start_order_execution(uuid) to service_role;
grant execute on function public.worker_record_provider_proof(uuid,text,text,text,text) to service_role;
grant execute on function public.worker_capture_order(uuid) to service_role;
grant execute on function public.worker_release_failed_order(uuid) to service_role;

commit;
