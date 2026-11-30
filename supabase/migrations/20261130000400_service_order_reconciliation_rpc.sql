-- Service-order provider reconciliation RPC.
-- Review branch only. Apply through an explicitly approved migration workflow.
-- The public RPC is SECURITY INVOKER; the private implementation is SECURITY DEFINER.
-- Authenticated may EXECUTE the private helper only because the invoker wrapper
-- executes with the caller's privileges. The helper independently enforces auth.uid()
-- and row ownership before making any state change.

CREATE OR REPLACE FUNCTION private.service_order_record_reconciliation_impl(
  p_order_id uuid,
  p_target_status text,
  p_idempotency_key text,
  p_provider_code text DEFAULT NULL,
  p_provider_reference text DEFAULT NULL,
  p_provider_tx_id text DEFAULT NULL,
  p_provider_status text DEFAULT NULL,
  p_provider_response jsonb DEFAULT NULL,
  p_reconciliation_reason text DEFAULT NULL,
  p_next_retry_at timestamptz DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_order public.service_orders%ROWTYPE;
  v_wallet_currency text;
  v_service_wallet_currency text;
  v_service_settlement_currency text;
  v_result_id uuid;
  v_reconciliation_status text;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF p_order_id IS NULL
     OR p_idempotency_key IS NULL
     OR pg_catalog.char_length(p_idempotency_key) NOT BETWEEN 8 AND 200
     OR pg_catalog.lower(pg_catalog.left(pg_catalog.btrim(p_idempotency_key), 4)) = 'vch:' THEN
    RAISE EXCEPTION 'Invalid or reserved service-order idempotency key'
      USING ERRCODE = '22023';
  END IF;

  IF p_target_status IS NOT NULL
     AND p_target_status NOT IN ('completed', 'failed', 'reversed') THEN
    RAISE EXCEPTION 'Unsupported reconciliation target'
      USING ERRCODE = '22023';
  END IF;

  IF p_provider_code IS NOT NULL AND pg_catalog.btrim(p_provider_code) = '' THEN
    RAISE EXCEPTION 'Provider code must not be blank'
      USING ERRCODE = '22023';
  END IF;

  IF p_provider_response IS NOT NULL
     AND pg_catalog.jsonb_typeof(p_provider_response) <> 'object' THEN
    RAISE EXCEPTION 'Provider response must be a JSON object'
      USING ERRCODE = '22023';
  END IF;

  SELECT so.*
    INTO v_order
    FROM public.service_orders AS so
   WHERE so.id = p_order_id
     AND so.user_id = v_user_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Service order not found or not owned by caller'
      USING ERRCODE = '22023';
  END IF;

  -- Exact equality only: no casts, conversion, or cross-currency settlement.
  SELECT w.currency, s.wallet_currency, s.settlement_currency
    INTO v_wallet_currency, v_service_wallet_currency, v_service_settlement_currency
    FROM public.wallets AS w
    JOIN public.services AS s
      ON s.id = v_order.service_id
   WHERE w.id = v_order.wallet_id
     AND w.user_id = v_user_id;

  IF NOT FOUND
     OR v_order.currency NOT IN ('YER_OLD', 'YER_NEW')
     OR v_wallet_currency NOT IN ('YER_OLD', 'YER_NEW')
     OR v_service_wallet_currency NOT IN ('YER_OLD', 'YER_NEW')
     OR v_service_settlement_currency NOT IN ('YER_OLD', 'YER_NEW')
     OR v_order.currency IS DISTINCT FROM v_wallet_currency
     OR v_order.currency IS DISTINCT FROM v_service_wallet_currency
     OR v_order.currency IS DISTINCT FROM v_service_settlement_currency THEN
    RAISE EXCEPTION 'Service order currency mismatch'
      USING ERRCODE = '22023';
  END IF;

  IF p_target_status IS NULL THEN
    IF v_order.status <> 'executing' OR p_next_retry_at IS NULL THEN
      RAISE EXCEPTION 'Pending verification requires an executing order and next retry time'
        USING ERRCODE = '22023';
    END IF;

    UPDATE public.service_orders
       SET provider_code = p_provider_code,
           provider_reference = p_provider_reference,
           provider_tx_id = p_provider_tx_id,
           provider_status = p_provider_status,
           provider_response = p_provider_response,
           reconciliation_status = 'pending_verification',
           reconciliation_reason = p_reconciliation_reason,
           last_reconciled_at = pg_catalog.now(),
           execution_attempts = execution_attempts + 1,
           next_retry_at = p_next_retry_at,
           updated_at = pg_catalog.now()
     WHERE id = v_order.id
       AND user_id = v_user_id;

    RETURN v_order.wallet_transaction_id;
  END IF;

  v_reconciliation_status :=
    CASE p_target_status
      WHEN 'completed' THEN 'reconciled_completed'
      WHEN 'failed' THEN 'reconciled_failed'
      WHEN 'reversed' THEN 'reconciled_reversed'
    END;

  -- The approved transition RPC performs capture/release and owns the financial
  -- state machine. A 22023 on retry is accepted only when the same final state,
  -- provider metadata and existing finalization transaction are already present.
  BEGIN
    v_result_id := public.service_order_transition(
      v_order.id,
      p_target_status,
      p_idempotency_key
    );
  EXCEPTION
    WHEN SQLSTATE '22023' THEN
      SELECT so.*
        INTO v_order
        FROM public.service_orders AS so
       WHERE so.id = p_order_id
         AND so.user_id = v_user_id
       FOR UPDATE;

      IF FOUND
         AND v_order.status = p_target_status
         AND v_order.provider_code IS NOT DISTINCT FROM p_provider_code
         AND v_order.provider_reference IS NOT DISTINCT FROM p_provider_reference
         AND v_order.provider_tx_id IS NOT DISTINCT FROM p_provider_tx_id
         AND v_order.provider_status IS NOT DISTINCT FROM p_provider_status
         AND v_order.provider_response IS NOT DISTINCT FROM p_provider_response
         AND v_order.reconciliation_reason IS NOT DISTINCT FROM p_reconciliation_reason
         AND v_order.result_payload ? 'finalization_transaction_id'
         AND (v_order.result_payload ->> 'finalization_transaction_id') IS NOT NULL THEN
        RETURN (v_order.result_payload ->> 'finalization_transaction_id')::uuid;
      END IF;

      RAISE;
  END;

  UPDATE public.service_orders
     SET provider_code = p_provider_code,
         provider_reference = p_provider_reference,
         provider_tx_id = p_provider_tx_id,
         provider_status = p_provider_status,
         provider_response = p_provider_response,
         reconciliation_status = v_reconciliation_status,
         reconciliation_reason = p_reconciliation_reason,
         last_reconciled_at = pg_catalog.now(),
         execution_attempts = execution_attempts + 1,
         next_retry_at = NULL,
         updated_at = pg_catalog.now()
   WHERE id = v_order.id
     AND user_id = v_user_id;

  RETURN v_result_id;
END;
$function$;

REVOKE ALL ON FUNCTION private.service_order_record_reconciliation_impl(
  uuid, text, text, text, text, text, text, jsonb, text, timestamptz
) FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO authenticated;
GRANT EXECUTE ON FUNCTION private.service_order_record_reconciliation_impl(
  uuid, text, text, text, text, text, text, jsonb, text, timestamptz
) TO authenticated;

CREATE OR REPLACE FUNCTION public.service_order_record_reconciliation(
  p_order_id uuid,
  p_target_status text,
  p_idempotency_key text,
  p_provider_code text DEFAULT NULL,
  p_provider_reference text DEFAULT NULL,
  p_provider_tx_id text DEFAULT NULL,
  p_provider_status text DEFAULT NULL,
  p_provider_response jsonb DEFAULT NULL,
  p_reconciliation_reason text DEFAULT NULL,
  p_next_retry_at timestamptz DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT private.service_order_record_reconciliation_impl(
    p_order_id,
    p_target_status,
    p_idempotency_key,
    p_provider_code,
    p_provider_reference,
    p_provider_tx_id,
    p_provider_status,
    p_provider_response,
    p_reconciliation_reason,
    p_next_retry_at
  );
$function$;

REVOKE ALL ON FUNCTION public.service_order_record_reconciliation(
  uuid, text, text, text, text, text, text, jsonb, text, timestamptz
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.service_order_record_reconciliation(
  uuid, text, text, text, text, text, text, jsonb, text, timestamptz
) TO authenticated;

-- Keep all direct table writes unavailable to application roles, including
-- any column-level grants that may have existed before this migration.
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
  ON TABLE public.service_orders FROM PUBLIC, anon, authenticated;

REVOKE INSERT (
  id, user_id, wallet_id, service_id, wallet_transaction_id, currency, amount,
  status, idempotency_key, request_payload, result_payload, failure_code,
  failure_message, created_at, updated_at, provider_code, provider_reference,
  provider_tx_id, provider_status, provider_response, reconciliation_status,
  reconciliation_reason, last_reconciled_at, execution_attempts, next_retry_at
), UPDATE (
  id, user_id, wallet_id, service_id, wallet_transaction_id, currency, amount,
  status, idempotency_key, request_payload, result_payload, failure_code,
  failure_message, created_at, updated_at, provider_code, provider_reference,
  provider_tx_id, provider_status, provider_response, reconciliation_status,
  reconciliation_reason, last_reconciled_at, execution_attempts, next_retry_at
) ON TABLE public.service_orders FROM PUBLIC, anon, authenticated;
