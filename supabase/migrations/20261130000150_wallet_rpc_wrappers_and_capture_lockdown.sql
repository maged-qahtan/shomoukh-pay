-- Wallet RPC compatibility wrappers required by the service-order workflow.
-- The reserve wrapper is client-callable; the finalizer wrapper is internal-only.
-- This migration is intentionally before voucher migrations and has no voucher dependency.

BEGIN;

CREATE OR REPLACE FUNCTION public.wallet_reserve(
  p_wallet_id uuid,
  p_service_id uuid,
  p_amount numeric,
  p_idempotency_key text
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT private.reserve_funds(p_wallet_id, p_service_id, p_amount, p_idempotency_key);
$function$;

ALTER FUNCTION public.wallet_reserve(uuid, uuid, numeric, text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.wallet_reserve(uuid, uuid, numeric, text)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.wallet_reserve(uuid, uuid, numeric, text)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.wallet_finalize_reservation(
  p_reservation_id uuid,
  p_action text,
  p_idempotency_key text
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT private.finalize_reservation(p_reservation_id, p_action, p_idempotency_key);
$function$;

ALTER FUNCTION public.wallet_finalize_reservation(uuid, text, text) OWNER TO postgres;

-- The service-order SECURITY DEFINER implementation may invoke this wrapper
-- as its owner. No application role may invoke capture or release directly.
REVOKE ALL ON FUNCTION private.finalize_reservation(uuid, text, text)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.wallet_finalize_reservation(uuid, text, text)
  FROM PUBLIC, anon, authenticated, service_role;

COMMENT ON FUNCTION private.finalize_reservation(uuid, text, text) IS
  'Internal finalizer. Direct execution is revoked from PUBLIC and application roles; invoke only from an authorized SECURITY DEFINER workflow.';

COMMIT;
