-- SP-002 catalog contract test (draft; not executed).
-- Read-only catalog assertions only. Run only on an explicitly approved isolated
-- target after the proposed migrations have been reviewed and applied there.
-- This test does not call application RPCs or modify application rows.

BEGIN;

DO $test$
DECLARE
  v_transition text;
  v_reconciliation text;
  v_missing text;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname = 'service_orders'
      AND c.relrowsecurity
  ) THEN
    RAISE EXCEPTION 'FAIL: service_orders must have RLS enabled';
  END IF;

  IF NOT pg_catalog.has_function_privilege(
    'authenticated',
    'public.service_order_transition(uuid,text,text)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'FAIL: authenticated cannot execute the guarded transition RPC';
  END IF;

  IF pg_catalog.has_function_privilege(
    'service_role',
    'public.service_order_transition(uuid,text,text)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'FAIL: service_role unexpectedly has transition RPC access';
  END IF;

  IF NOT pg_catalog.has_table_privilege('authenticated', 'public.service_orders', 'SELECT') THEN
    RAISE EXCEPTION 'FAIL: authenticated cannot read own service orders through RLS';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint
    WHERE conrelid = 'public.service_orders'::pg_catalog.regclass
      AND conname = 'service_orders_currency_check'
      AND convalidated
  ) THEN
    RAISE EXCEPTION 'FAIL: YER_OLD/YER_NEW currency constraint is missing';
  END IF;

  v_transition := pg_catalog.pg_get_functiondef(
    'private.service_order_transition_impl(uuid,text,text)'::pg_catalog.regprocedure
  );

  IF position('Service-order completion is disabled' IN v_transition) = 0 THEN
    RAISE EXCEPTION 'FAIL: transition function lacks the fail-closed completion guard';
  END IF;

  IF position('Post-execution failure/reversal requires trusted provider verification' IN v_transition) = 0 THEN
    RAISE EXCEPTION 'FAIL: transition function lacks the post-execution release guard';
  END IF;

  IF position('Reversal is disabled' IN v_transition) = 0 THEN
    RAISE EXCEPTION 'FAIL: reversal is not fail-closed';
  END IF;

  IF position('so-capture-' IN v_transition) > 0
     OR position('''capture''' IN v_transition) > 0 THEN
    RAISE EXCEPTION 'FAIL: client transition implementation still contains a capture branch';
  END IF;

  v_reconciliation := pg_catalog.pg_get_functiondef(
    'public.service_order_record_reconciliation(uuid,text,text,text,text,text,text,jsonb,text,timestamptz)'::pg_catalog.regprocedure
  );

  IF position('Service-order reconciliation is disabled' IN v_reconciliation) = 0 THEN
    RAISE EXCEPTION 'FAIL: public reconciliation RPC is not fail-closed';
  END IF;

  IF pg_catalog.has_function_privilege(
    'authenticated',
    'public.service_order_record_reconciliation(uuid,text,text,text,text,text,text,jsonb,text,timestamptz)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'FAIL: authenticated can execute the reconciliation RPC';
  END IF;

  IF pg_catalog.has_function_privilege(
    'service_role',
    'public.service_order_record_reconciliation(uuid,text,text,text,text,text,text,jsonb,text,timestamptz)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'FAIL: service_role unexpectedly has reconciliation RPC access';
  END IF;

  IF pg_catalog.has_table_privilege('authenticated', 'public.service_orders', 'UPDATE')
     OR pg_catalog.has_table_privilege('authenticated', 'public.service_orders', 'INSERT')
     OR pg_catalog.has_table_privilege('authenticated', 'public.service_orders', 'DELETE') THEN
    RAISE EXCEPTION 'FAIL: authenticated has direct service_orders write privileges';
  END IF;

  SELECT string_agg(required.name, ', ')
    INTO v_missing
    FROM (VALUES
      ('service_orders_provider_response_no_secrets_check'),
      ('service_orders_request_payload_safe_check'),
      ('service_orders_result_payload_safe_check'),
      ('service_orders_text_metadata_safe_check')
    ) AS required(name)
   WHERE NOT EXISTS (
     SELECT 1
       FROM pg_catalog.pg_constraint c
      WHERE c.conrelid = 'public.service_orders'::pg_catalog.regclass
        AND c.conname = required.name
        AND c.convalidated
   );

  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'FAIL: missing or unvalidated metadata constraints: %', v_missing;
  END IF;

  RAISE NOTICE 'PASS: service-order fail-closed catalog contract is present';
END;
$test$;

ROLLBACK;
