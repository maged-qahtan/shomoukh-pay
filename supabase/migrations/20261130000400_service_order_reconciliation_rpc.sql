-- Service-order reconciliation is intentionally disabled until the project has:
-- 1) a named provider and its official webhook/signature specification;
-- 2) a trusted server-side verifier with replay protection;
-- 3) an explicitly reviewed authorization path for capture/release.
--
-- Do not invent HMAC headers, algorithms, timestamp windows, or payload formats.
-- Authenticated clients must never submit provider outcomes or finalize orders.
-- This migration keeps the API signature as a fail-closed compatibility stub.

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
BEGIN
  RAISE EXCEPTION
    'Service-order reconciliation is disabled until trusted provider verification is configured'
    USING ERRCODE = '55000';
END;
$function$;

ALTER FUNCTION private.service_order_record_reconciliation_impl(
  uuid, text, text, text, text, text, text, jsonb, text, timestamptz
) OWNER TO postgres;

REVOKE ALL ON FUNCTION private.service_order_record_reconciliation_impl(
  uuid, text, text, text, text, text, text, jsonb, text, timestamptz
) FROM PUBLIC, anon, authenticated, service_role;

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
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RAISE EXCEPTION
    'Service-order reconciliation is disabled until trusted provider verification is configured'
    USING ERRCODE = '55000';
END;
$function$;

ALTER FUNCTION public.service_order_record_reconciliation(
  uuid, text, text, text, text, text, text, jsonb, text, timestamptz
) OWNER TO postgres;

REVOKE ALL ON FUNCTION public.service_order_record_reconciliation(
  uuid, text, text, text, text, text, text, jsonb, text, timestamptz
) FROM PUBLIC, anon, authenticated, service_role;

-- Application roles cannot write service-order state or provider metadata directly.
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
  ON TABLE public.service_orders FROM PUBLIC, anon, authenticated, service_role;
