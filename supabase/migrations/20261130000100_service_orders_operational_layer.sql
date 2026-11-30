-- ============================================================================
-- Migration : 20261130000100_service_orders_operational_layer.sql
-- Project   : Shomoukh Pay (review branch only; do not alter main or prod)
-- Scope     : public.service_orders table, indexes, RLS policy,
--             public.service_order_create / service_order_transition,
--             private.service_order_create_impl / service_order_transition_impl
-- ============================================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS private;

-- 1. Table: public.service_orders (idempotent creation & constraints)
CREATE TABLE IF NOT EXISTS public.service_orders (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE RESTRICT,
  wallet_id uuid NOT NULL,
  service_id uuid NOT NULL REFERENCES public.services (id) ON DELETE RESTRICT,
  wallet_transaction_id uuid NULL REFERENCES public.wallet_transactions (id) ON DELETE RESTRICT,
  currency text NOT NULL,
  amount numeric(18, 2) NOT NULL,
  status text NOT NULL DEFAULT 'draft',
  idempotency_key text NOT NULL,
  request_payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  result_payload jsonb NULL,
  failure_code text NULL,
  failure_message text NULL,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);

DO $constraints$
BEGIN
  IF NOT EXISTS (
    SELECT 1
      FROM pg_catalog.pg_constraint
     WHERE conname = 'service_orders_wallet_currency_fkey'
       AND conrelid = 'public.service_orders'::regclass
  ) THEN
    ALTER TABLE public.service_orders
      ADD CONSTRAINT service_orders_wallet_currency_fkey
      FOREIGN KEY (wallet_id, currency)
      REFERENCES public.wallets (id, currency)
      ON DELETE RESTRICT;
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM pg_catalog.pg_constraint
     WHERE conname = 'service_orders_currency_check'
       AND conrelid = 'public.service_orders'::regclass
  ) THEN
    ALTER TABLE public.service_orders
      ADD CONSTRAINT service_orders_currency_check
      CHECK (currency IN ('YER_OLD', 'YER_NEW'));
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM pg_catalog.pg_constraint
     WHERE conname = 'service_orders_amount_check'
       AND conrelid = 'public.service_orders'::regclass
  ) THEN
    ALTER TABLE public.service_orders
      ADD CONSTRAINT service_orders_amount_check
      CHECK (amount > 0 AND amount = pg_catalog.round(amount, 2));
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM pg_catalog.pg_constraint
     WHERE conname = 'service_orders_status_check'
       AND conrelid = 'public.service_orders'::regclass
  ) THEN
    ALTER TABLE public.service_orders
      ADD CONSTRAINT service_orders_status_check
      CHECK (
        status IN (
          'draft',
          'reserving',
          'reserved',
          'executing',
          'completed',
          'failed',
          'reversed'
        )
      );
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM pg_catalog.pg_constraint
     WHERE conname = 'service_orders_idempotency_len_check'
       AND conrelid = 'public.service_orders'::regclass
  ) THEN
    ALTER TABLE public.service_orders
      ADD CONSTRAINT service_orders_idempotency_len_check
      CHECK (pg_catalog.char_length(idempotency_key) BETWEEN 8 AND 200);
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM pg_catalog.pg_constraint
     WHERE conname = 'service_orders_idempotency_no_vch_check'
       AND conrelid = 'public.service_orders'::regclass
  ) THEN
    ALTER TABLE public.service_orders
      ADD CONSTRAINT service_orders_idempotency_no_vch_check
      CHECK (pg_catalog.lower(pg_catalog.left(idempotency_key, 4)) <> 'vch:');
  END IF;
END;
$constraints$;

CREATE UNIQUE INDEX IF NOT EXISTS service_orders_user_idempotency_uidx
  ON public.service_orders (user_id, idempotency_key);

CREATE INDEX IF NOT EXISTS service_orders_user_created_idx
  ON public.service_orders (user_id, created_at DESC);

CREATE INDEX IF NOT EXISTS service_orders_wallet_status_idx
  ON public.service_orders (wallet_id, status);

CREATE INDEX IF NOT EXISTS service_orders_service_id_idx
  ON public.service_orders (service_id);

CREATE INDEX IF NOT EXISTS service_orders_wallet_tx_idx
  ON public.service_orders (wallet_transaction_id)
  WHERE wallet_transaction_id IS NOT NULL;

-- 2. RLS & Table Privileges on public.service_orders
ALTER TABLE public.service_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.service_orders FORCE ROW LEVEL SECURITY;

DO $policies$
BEGIN
  IF NOT EXISTS (
    SELECT 1
      FROM pg_catalog.pg_policies
     WHERE schemaname = 'public'
       AND tablename = 'service_orders'
       AND policyname = 'service_orders_select_owner'
  ) THEN
    CREATE POLICY service_orders_select_owner
      ON public.service_orders
      AS PERMISSIVE
      FOR SELECT
      TO authenticated
      USING ((SELECT auth.uid() AS uid) = user_id);
  END IF;
END;
$policies$;

REVOKE ALL ON TABLE public.service_orders
  FROM PUBLIC, anon, authenticated, service_role;

GRANT SELECT ON TABLE public.service_orders TO authenticated;

-- 3. Private SECURITY DEFINER Implementations
CREATE OR REPLACE FUNCTION private.service_order_create_impl(
  p_wallet_id uuid,
  p_service_id uuid,
  p_amount numeric,
  p_idempotency_key text,
  p_request_payload jsonb DEFAULT '{}'::jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
 v_user_id uuid:=auth.uid(); v_wallet_user_id uuid; v_currency text;
 v_service_wallet_currency text; v_service_settlement_currency text; v_service_active boolean;
 v_existing public.service_orders%ROWTYPE; v_order_id uuid;
BEGIN
 IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
 IF p_idempotency_key IS NULL OR pg_catalog.char_length(p_idempotency_key) NOT BETWEEN 8 AND 200
    OR pg_catalog.lower(pg_catalog.left(p_idempotency_key,4))='vch:' THEN
   RAISE EXCEPTION 'Invalid or reserved idempotency key' USING ERRCODE='22023';
 END IF;
 IF p_amount IS NULL OR p_amount<=0 OR p_amount<>pg_catalog.round(p_amount,2) THEN
   RAISE EXCEPTION 'Amount must be positive with at most two decimal places' USING ERRCODE='22023';
 END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_user_id::text||':'||p_idempotency_key,0));
 SELECT w.user_id,w.currency INTO v_wallet_user_id,v_currency
 FROM public.wallets w WHERE w.id=p_wallet_id FOR UPDATE;
 IF NOT FOUND OR v_wallet_user_id IS DISTINCT FROM v_user_id THEN
   RAISE EXCEPTION 'Wallet not found or not owned by caller' USING ERRCODE='22023';
 END IF;
 IF v_currency NOT IN ('YER_OLD','YER_NEW') THEN
   RAISE EXCEPTION 'Unsupported wallet currency' USING ERRCODE='22023';
 END IF;
 SELECT s.wallet_currency,s.settlement_currency,s.is_active
 INTO v_service_wallet_currency,v_service_settlement_currency,v_service_active
 FROM public.services s WHERE s.id=p_service_id;
 IF NOT FOUND OR v_service_active IS DISTINCT FROM true
    OR v_service_wallet_currency IS DISTINCT FROM v_currency
    OR v_service_settlement_currency IS DISTINCT FROM v_currency
    OR v_service_wallet_currency NOT IN ('YER_OLD','YER_NEW') THEN
   RAISE EXCEPTION 'Service and wallet currencies must match exactly (YER_OLD or YER_NEW)' USING ERRCODE='22023';
 END IF;
 SELECT so.* INTO v_existing FROM public.service_orders so
 WHERE so.user_id=v_user_id AND so.idempotency_key=p_idempotency_key FOR UPDATE;
 IF FOUND THEN
   IF v_existing.wallet_id IS DISTINCT FROM p_wallet_id
      OR v_existing.service_id IS DISTINCT FROM p_service_id
      OR v_existing.amount IS DISTINCT FROM p_amount
      OR v_existing.currency IS DISTINCT FROM v_currency
      OR v_existing.request_payload IS DISTINCT FROM COALESCE(p_request_payload,'{}'::jsonb) THEN
     RAISE EXCEPTION 'Idempotency key reused with different request data' USING ERRCODE='22023';
   END IF;
   RETURN v_existing.id;
 END IF;
 INSERT INTO public.service_orders(user_id,wallet_id,service_id,currency,amount,status,idempotency_key,request_payload)
 VALUES(v_user_id,p_wallet_id,p_service_id,v_currency,p_amount,'draft',p_idempotency_key,COALESCE(p_request_payload,'{}'::jsonb))
 RETURNING id INTO v_order_id;
 RETURN v_order_id;
END;
$function$;

ALTER FUNCTION private.service_order_create_impl(uuid, uuid, numeric, text, jsonb)
  OWNER TO postgres;

CREATE OR REPLACE FUNCTION private.service_order_transition_impl(
  p_order_id uuid,
  p_target_status text,
  p_idempotency_key text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
 v_user_id uuid:=auth.uid(); v_order public.service_orders%ROWTYPE;
 v_reservation_id uuid; v_finalization_id uuid; v_internal_key text;
BEGIN
 IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
 IF p_idempotency_key IS NULL OR pg_catalog.char_length(p_idempotency_key) NOT BETWEEN 8 AND 200
    OR pg_catalog.lower(pg_catalog.left(p_idempotency_key,4))='vch:' THEN
   RAISE EXCEPTION 'Invalid or reserved idempotency key' USING ERRCODE='22023';
 END IF;
 SELECT so.* INTO v_order FROM public.service_orders so
 WHERE so.id=p_order_id AND so.user_id=v_user_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Service order not found or not owned by caller' USING ERRCODE='22023'; END IF;
 -- Fail closed: authenticated callers cannot assert provider completion.
 -- No signed provider webhook or trusted reconciliation service is configured yet.
 IF p_target_status = 'completed' THEN
   RAISE EXCEPTION 'Service-order completion is disabled until trusted provider verification is configured'
     USING ERRCODE='42501';
 END IF;
 -- A reservation may be released before execution; after execution, only a
 -- trusted provider outcome may authorize failure/reversal and release.
 IF p_target_status IN ('failed', 'reversed')
    AND v_order.status <> 'reserved' THEN
   RAISE EXCEPTION 'Post-execution failure/reversal requires trusted provider verification'
     USING ERRCODE='42501';
 END IF;
 IF p_target_status = 'reversed' THEN
   RAISE EXCEPTION 'Reversal is disabled until a trusted provider verification path is configured'
     USING ERRCODE='42501';
 END IF;
 IF p_target_status='reserved' AND v_order.status='draft' THEN
   UPDATE public.service_orders SET status='reserving',updated_at=pg_catalog.now() WHERE id=v_order.id;
   v_internal_key:='so-reserve-'||pg_catalog.md5(v_order.id::text||':'||p_idempotency_key);
   v_reservation_id:=public.wallet_reserve(v_order.wallet_id,v_order.service_id,v_order.amount,v_internal_key);
   UPDATE public.service_orders SET status='reserved',wallet_transaction_id=v_reservation_id,updated_at=pg_catalog.now()
   WHERE id=v_order.id;
   RETURN v_reservation_id;
 END IF;
 IF p_target_status='executing' AND v_order.status='reserved' THEN
   IF v_order.wallet_transaction_id IS NULL THEN RAISE EXCEPTION 'Missing original reservation UUID' USING ERRCODE='55000'; END IF;
   UPDATE public.service_orders SET status='executing',updated_at=pg_catalog.now() WHERE id=v_order.id;
   RETURN v_order.wallet_transaction_id;
 END IF;
 IF p_target_status='completed' AND v_order.status='executing' THEN
   IF v_order.wallet_transaction_id IS NULL THEN RAISE EXCEPTION 'Missing original reservation UUID' USING ERRCODE='55000'; END IF;
   v_internal_key:='so-capture-'||pg_catalog.md5(v_order.id::text||':'||v_order.wallet_transaction_id::text);
   v_finalization_id:=public.wallet_finalize_reservation(v_order.wallet_transaction_id,'capture',v_internal_key);
   UPDATE public.service_orders SET status='completed',
     result_payload=COALESCE(result_payload,'{}'::jsonb)||pg_catalog.jsonb_build_object(
       'final_action','capture','finalization_transaction_id',v_finalization_id),
     updated_at=pg_catalog.now() WHERE id=v_order.id;
   RETURN v_finalization_id;
 END IF;
 IF p_target_status = 'failed' AND v_order.status = 'reserved' THEN
   IF v_order.wallet_transaction_id IS NULL THEN RAISE EXCEPTION 'Missing original reservation UUID' USING ERRCODE='55000'; END IF;
   v_internal_key:='so-release-'||pg_catalog.md5(v_order.id::text||':'||v_order.wallet_transaction_id::text);
   v_finalization_id:=public.wallet_finalize_reservation(v_order.wallet_transaction_id,'release',v_internal_key);
   UPDATE public.service_orders SET status=p_target_status,
     result_payload=COALESCE(result_payload,'{}'::jsonb)||pg_catalog.jsonb_build_object(
       'final_action','release','finalization_transaction_id',v_finalization_id),
     updated_at=pg_catalog.now() WHERE id=v_order.id;
   RETURN v_finalization_id;
 END IF;
 RAISE EXCEPTION 'Disallowed service order transition: % -> %',v_order.status,p_target_status USING ERRCODE='22023';
END;
$function$;

ALTER FUNCTION private.service_order_transition_impl(uuid, text, text)
  OWNER TO postgres;

-- 4. Public SECURITY INVOKER Wrappers
CREATE OR REPLACE FUNCTION public.service_order_create(
  p_wallet_id uuid,
  p_service_id uuid,
  p_amount numeric,
  p_idempotency_key text,
  p_request_payload jsonb DEFAULT '{}'::jsonb
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path TO ''
AS $function$ SELECT private.service_order_create_impl(p_wallet_id,p_service_id,p_amount,p_idempotency_key,p_request_payload); $function$;

ALTER FUNCTION public.service_order_create(uuid, uuid, numeric, text, jsonb)
  OWNER TO postgres;

CREATE OR REPLACE FUNCTION public.service_order_transition(
  p_order_id uuid,
  p_target_status text,
  p_idempotency_key text
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path TO ''
AS $function$ SELECT private.service_order_transition_impl(p_order_id,p_target_status,p_idempotency_key); $function$;

ALTER FUNCTION public.service_order_transition(uuid, text, text)
  OWNER TO postgres;

-- 5. Schema & Function ACLs
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, service_role;
GRANT USAGE ON SCHEMA private TO authenticated;

REVOKE ALL ON FUNCTION public.service_order_create(uuid, uuid, numeric, text, jsonb) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.service_order_create(uuid, uuid, numeric, text, jsonb) TO authenticated;

REVOKE ALL ON FUNCTION public.service_order_transition(uuid, text, text) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.service_order_transition(uuid, text, text) TO authenticated;

REVOKE ALL ON FUNCTION private.service_order_create_impl(uuid, uuid, numeric, text, jsonb) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION private.service_order_create_impl(uuid, uuid, numeric, text, jsonb) TO authenticated;

REVOKE ALL ON FUNCTION private.service_order_transition_impl(uuid, text, text) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION private.service_order_transition_impl(uuid, text, text) TO authenticated;

COMMIT;