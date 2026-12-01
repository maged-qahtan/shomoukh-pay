-- SP-002 direct-capture ACL contract.
-- Catalog-only assertions; do not execute financial RPCs or modify wallet rows.
-- Run only against a reviewed disposable schema after migrations are applied.

DO $test$
DECLARE
  v_private regprocedure := pg_catalog.to_regprocedure('private.finalize_reservation(uuid,text,text)');
  v_public regprocedure := pg_catalog.to_regprocedure('public.wallet_finalize_reservation(uuid,text,text)');
  v_role text;
BEGIN
  IF v_private IS NULL THEN
    RAISE EXCEPTION 'FAIL: private.finalize_reservation is missing; review migration baseline';
  END IF;

  FOREACH v_role IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
    IF pg_catalog.has_function_privilege(v_role, v_private, 'EXECUTE') THEN
      RAISE EXCEPTION 'FAIL: % can directly execute private.finalize_reservation', v_role;
    END IF;
    IF v_public IS NOT NULL
       AND pg_catalog.has_function_privilege(v_role, v_public, 'EXECUTE') THEN
      RAISE EXCEPTION 'FAIL: % can directly execute public.wallet_finalize_reservation', v_role;
    END IF;
  END LOOP;

  IF v_public IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1
      FROM pg_catalog.pg_proc p
      WHERE p.oid = v_public
        AND NOT p.prosecdef
    ) THEN
      RAISE EXCEPTION 'FAIL: public.wallet_finalize_reservation is not SECURITY INVOKER';
    END IF;
  END IF;

  IF pg_catalog.has_column_privilege('authenticated', 'public.service_orders', 'status', 'UPDATE')
     OR pg_catalog.has_column_privilege('authenticated', 'public.service_orders', 'wallet_transaction_id', 'UPDATE')
     OR pg_catalog.has_column_privilege('authenticated', 'public.service_orders', 'provider_response', 'UPDATE') THEN
    RAISE EXCEPTION 'FAIL: authenticated has column-level service_orders update privilege';
  END IF;

  IF pg_catalog.has_column_privilege('anon', 'public.service_orders', 'status', 'UPDATE')
     OR pg_catalog.has_column_privilege('anon', 'public.service_orders', 'wallet_transaction_id', 'UPDATE')
     OR pg_catalog.has_column_privilege('anon', 'public.service_orders', 'provider_response', 'UPDATE') THEN
    RAISE EXCEPTION 'FAIL: anon has column-level service_orders update privilege';
  END IF;

  RAISE NOTICE 'PASS: direct finalizer execution and sensitive service-order column writes are denied to application roles';
END;
$test$;
