ALTER TABLE public.service_orders
  ADD COLUMN IF NOT EXISTS provider_code text NULL,
  ADD COLUMN IF NOT EXISTS provider_reference text NULL,
  ADD COLUMN IF NOT EXISTS provider_tx_id text NULL,
  ADD COLUMN IF NOT EXISTS provider_status text NULL,
  ADD COLUMN IF NOT EXISTS provider_response jsonb NULL,
  ADD COLUMN IF NOT EXISTS reconciliation_status text NOT NULL DEFAULT 'none',
  ADD COLUMN IF NOT EXISTS reconciliation_reason text NULL,
  ADD COLUMN IF NOT EXISTS last_reconciled_at timestamptz NULL,
  ADD COLUMN IF NOT EXISTS execution_attempts integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS next_retry_at timestamptz NULL;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.service_orders'::regclass AND conname = 'service_orders_currency_check') THEN
    ALTER TABLE public.service_orders ADD CONSTRAINT service_orders_currency_check CHECK (currency IN ('YER_OLD', 'YER_NEW'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.service_orders'::regclass AND conname = 'service_orders_idempotency_no_vch_prefix_check') THEN
    ALTER TABLE public.service_orders ADD CONSTRAINT service_orders_idempotency_no_vch_prefix_check CHECK (lower(btrim(idempotency_key)) NOT LIKE 'vch:%');
  END IF;
END
$$;

ALTER TABLE public.service_orders
  DROP CONSTRAINT IF EXISTS service_orders_reconciliation_status_check,
  ADD CONSTRAINT service_orders_reconciliation_status_check CHECK (reconciliation_status IN ('none','pending_verification','reconciled_completed','reconciled_failed','reconciled_reversed','manual_review')),
  DROP CONSTRAINT IF EXISTS service_orders_execution_attempts_check,
  ADD CONSTRAINT service_orders_execution_attempts_check CHECK (execution_attempts >= 0),
  DROP CONSTRAINT IF EXISTS service_orders_next_retry_at_check,
  ADD CONSTRAINT service_orders_next_retry_at_check CHECK (next_retry_at IS NULL OR (status = 'executing' AND next_retry_at >= created_at)),
  DROP CONSTRAINT IF EXISTS service_orders_provider_code_not_blank_check,
  ADD CONSTRAINT service_orders_provider_code_not_blank_check CHECK (provider_code IS NULL OR btrim(provider_code) <> ''),
  DROP CONSTRAINT IF EXISTS service_orders_provider_response_no_secrets_check,
  ADD CONSTRAINT service_orders_provider_response_no_secrets_check
    CHECK (provider_response IS NULL OR (
      jsonb_typeof(provider_response) = 'object'
      AND lower(provider_response::text) !~ '(access_token|refresh_token|id_token|token|secret|client_secret|api[_-]?key|private[_-]?key|signing[_-]?key|service_role|service_role_key|anon_key|authorization|password|passwd|pin|otp|bearer[[:space:]]+|sk-[a-z0-9_-]{8,}|rk_[a-z0-9_-]{8,}|eyj[a-z0-9_-]{10,}[.])'
      AND lower(provider_response::text) !~ 'vch:'
    )),
  DROP CONSTRAINT IF EXISTS service_orders_request_payload_safe_check,
  ADD CONSTRAINT service_orders_request_payload_safe_check
    CHECK (
      jsonb_typeof(request_payload) = 'object'
      AND lower(request_payload::text) !~ '(access_token|refresh_token|id_token|token|secret|client_secret|api[_-]?key|private[_-]?key|signing[_-]?key|service_role|service_role_key|anon_key|authorization|password|passwd|pin|otp|bearer[[:space:]]+|sk-[a-z0-9_-]{8,}|rk_[a-z0-9_-]{8,}|eyj[a-z0-9_-]{10,}[.])'
      AND lower(request_payload::text) !~ 'vch:'
    ),
  DROP CONSTRAINT IF EXISTS service_orders_result_payload_safe_check,
  ADD CONSTRAINT service_orders_result_payload_safe_check
    CHECK (result_payload IS NULL OR (
      jsonb_typeof(result_payload) = 'object'
      AND lower(result_payload::text) !~ '(access_token|refresh_token|id_token|token|secret|client_secret|api[_-]?key|private[_-]?key|signing[_-]?key|service_role|service_role_key|anon_key|authorization|password|passwd|pin|otp|bearer[[:space:]]+|sk-[a-z0-9_-]{8,}|rk_[a-z0-9_-]{8,}|eyj[a-z0-9_-]{10,}[.])'
      AND lower(result_payload::text) !~ 'vch:'
    )),
  DROP CONSTRAINT IF EXISTS service_orders_text_metadata_safe_check,
  ADD CONSTRAINT service_orders_text_metadata_safe_check CHECK (
    (provider_code IS NULL OR (lower(btrim(provider_code)) NOT LIKE 'vch:%' AND lower(provider_code) !~ '(access_token|refresh_token|id_token|token|secret|client_secret|api[_-]?key|private[_-]?key|signing[_-]?key|service_role|service_role_key|anon_key|authorization|password|passwd|pin|otp|bearer[[:space:]]+|sk-[a-z0-9_-]{8,}|rk_[a-z0-9_-]{8,}|eyj[a-z0-9_-]{10,}[.])'))
    AND (provider_reference IS NULL OR (lower(btrim(provider_reference)) NOT LIKE 'vch:%' AND lower(provider_reference) !~ '(access_token|refresh_token|id_token|token|secret|client_secret|api[_-]?key|private[_-]?key|signing[_-]?key|service_role|service_role_key|anon_key|authorization|password|passwd|pin|otp|bearer[[:space:]]+|sk-[a-z0-9_-]{8,}|rk_[a-z0-9_-]{8,}|eyj[a-z0-9_-]{10,}[.])'))
    AND (provider_tx_id IS NULL OR (lower(btrim(provider_tx_id)) NOT LIKE 'vch:%' AND lower(provider_tx_id) !~ '(access_token|refresh_token|id_token|token|secret|client_secret|api[_-]?key|private[_-]?key|signing[_-]?key|service_role|service_role_key|anon_key|authorization|password|passwd|pin|otp|bearer[[:space:]]+|sk-[a-z0-9_-]{8,}|rk_[a-z0-9_-]{8,}|eyj[a-z0-9_-]{10,}[.])'))
    AND (provider_status IS NULL OR (lower(btrim(provider_status)) NOT LIKE 'vch:%' AND lower(provider_status) !~ '(access_token|refresh_token|id_token|token|secret|client_secret|api[_-]?key|private[_-]?key|signing[_-]?key|service_role|service_role_key|anon_key|authorization|password|passwd|pin|otp|bearer[[:space:]]+|sk-[a-z0-9_-]{8,}|rk_[a-z0-9_-]{8,}|eyj[a-z0-9_-]{10,}[.])'))
    AND (reconciliation_reason IS NULL OR (lower(btrim(reconciliation_reason)) NOT LIKE 'vch:%' AND lower(reconciliation_reason) !~ '(access_token|refresh_token|id_token|token|secret|client_secret|api[_-]?key|private[_-]?key|signing[_-]?key|service_role|service_role_key|anon_key|authorization|password|passwd|pin|otp|bearer[[:space:]]+|sk-[a-z0-9_-]{8,}|rk_[a-z0-9_-]{8,}|eyj[a-z0-9_-]{10,}[.])'))
    AND lower(btrim(idempotency_key)) NOT LIKE 'vch:%'
    AND lower(idempotency_key) !~ '(access_token|refresh_token|id_token|token|secret|client_secret|api[_-]?key|private[_-]?key|signing[_-]?key|service_role|service_role_key|anon_key|authorization|password|passwd|pin|otp|bearer[[:space:]]+|sk-[a-z0-9_-]{8,}|rk_[a-z0-9_-]{8,}|eyj[a-z0-9_-]{10,}[.])'
  )
  );

DROP INDEX IF EXISTS public.service_orders_provider_tx_idx;
CREATE UNIQUE INDEX IF NOT EXISTS service_orders_provider_tx_uidx ON public.service_orders (provider_code, provider_tx_id) WHERE provider_code IS NOT NULL AND provider_tx_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS service_orders_provider_reference_uidx ON public.service_orders (provider_code, provider_reference) WHERE provider_code IS NOT NULL AND provider_reference IS NOT NULL;
CREATE INDEX IF NOT EXISTS service_orders_status_currency_idx ON public.service_orders (status, currency);
CREATE INDEX IF NOT EXISTS service_orders_reconciliation_due_idx ON public.service_orders (reconciliation_status, next_retry_at) WHERE status = 'executing';

REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.service_orders FROM anon, authenticated, PUBLIC;
REVOKE INSERT (provider_code,provider_reference,provider_tx_id,provider_status,provider_response,reconciliation_status,reconciliation_reason,last_reconciled_at,execution_attempts,next_retry_at), UPDATE (provider_code,provider_reference,provider_tx_id,provider_status,provider_response,reconciliation_status,reconciliation_reason,last_reconciled_at,execution_attempts,next_retry_at) ON public.service_orders FROM anon, authenticated, PUBLIC;
