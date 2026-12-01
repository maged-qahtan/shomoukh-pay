-- SP-002: prevent client-initiated capture through the legacy wallet finalizer.
-- The service-order SECURITY DEFINER implementation may still invoke this
-- routine internally as its owner for the explicitly permitted pre-execution
-- release path. Application roles must not call either finalizer directly.

BEGIN;

REVOKE ALL ON FUNCTION private.finalize_reservation(uuid, text, text)
  FROM PUBLIC, anon, authenticated, service_role;

DO $lockdown$
BEGIN
  IF pg_catalog.to_regprocedure('public.wallet_finalize_reservation(uuid,text,text)') IS NOT NULL THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public.wallet_finalize_reservation(uuid, text, text) FROM PUBLIC, anon, authenticated, service_role';
  END IF;
END;
$lockdown$;

COMMENT ON FUNCTION private.finalize_reservation(uuid, text, text) IS
  'Internal finalizer. Direct execution is revoked from PUBLIC and application roles; call only through a separately authorized SECURITY DEFINER workflow.';

COMMIT;
