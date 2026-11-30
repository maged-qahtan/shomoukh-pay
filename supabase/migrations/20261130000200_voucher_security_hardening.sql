-- ============================================================================
-- Migration : 20261130000200_voucher_security_hardening.sql
-- Project   : Shomoukh Pay (review branch only; do not alter main or prod)
-- Scope     : public.buy_voucher (SECURITY INVOKER),
--             voucher_private.purchase_voucher (SECURITY DEFINER),
--             voucher_private schema/table/function ACL & RLS
-- ============================================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS voucher_private;

-- 1. Private SECURITY DEFINER Implementation: voucher_private.purchase_voucher
CREATE OR REPLACE FUNCTION voucher_private.purchase_voucher(
  p_product_id uuid,
  p_idempotency_key text
)
RETURNS TABLE(
  purchase_id uuid,
  product_id uuid,
  currency text,
  amount numeric,
  voucher_code text,
  purchased_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
 v_user_id uuid;
 v_product public.voucher_products%ROWTYPE;
 v_existing public.voucher_purchases%ROWTYPE;
 v_wallet_id uuid;
 v_available numeric(18,2);
 v_inventory_id uuid;
 v_code text;
 v_purchase_id uuid;
 v_wallet_tx_id uuid;
 v_hash text;
 v_now timestamptz := pg_catalog.now();
BEGIN
 v_user_id:=auth.uid();
 IF v_user_id IS NULL OR COALESCE(auth.jwt()->>'is_anonymous','false')='true' THEN
  RAISE EXCEPTION 'A non-anonymous authenticated user is required' USING ERRCODE='28000';
 END IF;
 IF p_idempotency_key IS NULL OR pg_catalog.length(p_idempotency_key)<8 OR pg_catalog.length(p_idempotency_key)>180 THEN
  RAISE EXCEPTION 'Invalid idempotency key' USING ERRCODE='22023';
 END IF;
 IF pg_catalog.lower(pg_catalog.left(p_idempotency_key,4))='vch:' THEN
  RAISE EXCEPTION 'The vch: idempotency-key prefix is reserved' USING ERRCODE='22023';
 END IF;
 IF p_product_id IS NULL THEN
  RAISE EXCEPTION 'Product is required' USING ERRCODE='22023';
 END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_user_id::text||':'||p_idempotency_key,0));
 v_hash:=pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object('action','voucher_purchase','product_id',p_product_id)::text,'UTF8'),'sha256'),'hex');
 SELECT vp.* INTO v_existing FROM public.voucher_purchases vp
 WHERE vp.user_id=v_user_id AND vp.idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.request_hash<>v_hash THEN
   RAISE EXCEPTION 'Idempotency key was already used for a different request' USING ERRCODE='22023';
  END IF;
  RETURN QUERY SELECT v_existing.id,v_existing.product_id,v_existing.currency,v_existing.amount,vi.code,v_existing.created_at
  FROM voucher_private.voucher_inventory vi WHERE vi.id=v_existing.inventory_id;
  RETURN;
 END IF;
 SELECT vp.* INTO v_product FROM public.voucher_products vp WHERE vp.id=p_product_id AND vp.is_active=true;
 IF NOT FOUND THEN RAISE EXCEPTION 'Product is unavailable' USING ERRCODE='P0002'; END IF;
 IF v_product.currency NOT IN ('YER_OLD', 'YER_NEW') THEN
  RAISE EXCEPTION 'Unsupported voucher currency: %', v_product.currency USING ERRCODE='22023';
 END IF;
 SELECT w.id,w.available_balance INTO v_wallet_id,v_available FROM public.wallets w
 WHERE w.user_id=v_user_id AND w.currency=v_product.currency FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Wallet for product currency does not exist' USING ERRCODE='P0002'; END IF;
 IF v_available<v_product.price THEN
  RAISE EXCEPTION 'Insufficient funds in % wallet',v_product.currency USING ERRCODE='22003';
 END IF;
 SELECT vi.id,vi.code INTO v_inventory_id,v_code FROM voucher_private.voucher_inventory vi
 WHERE vi.product_id=v_product.id AND vi.currency=v_product.currency AND vi.status='available'
 ORDER BY vi.created_at,vi.id LIMIT 1 FOR UPDATE SKIP LOCKED;
 IF NOT FOUND THEN RAISE EXCEPTION 'Voucher inventory is exhausted' USING ERRCODE='P0002'; END IF;
 v_purchase_id:=pg_catalog.gen_random_uuid();
 v_wallet_tx_id:=NULL;
 UPDATE public.wallets w SET available_balance=w.available_balance-v_product.price,updated_at=v_now
 WHERE w.id=v_wallet_id AND w.user_id=v_user_id AND w.currency=v_product.currency
 AND w.available_balance>=v_product.price;
 IF NOT FOUND THEN RAISE EXCEPTION 'Wallet balance changed; retry purchase' USING ERRCODE='40001'; END IF;
 INSERT INTO public.wallet_transactions(user_id,wallet_id,operation,status,amount,currency,idempotency_key,request_hash,parent_transaction_id)
 VALUES(v_user_id,v_wallet_id,'debit','completed',v_product.price,v_product.currency,'vch:'||v_purchase_id::text,v_hash,NULL)
 RETURNING id INTO v_wallet_tx_id;
 UPDATE voucher_private.voucher_inventory vi SET status='sold',sold_to=v_user_id,sold_at=v_now
 WHERE vi.id=v_inventory_id AND vi.status='available';
 IF NOT FOUND THEN RAISE EXCEPTION 'Voucher inventory row was concurrently claimed' USING ERRCODE='40001'; END IF;
 INSERT INTO public.voucher_purchases(id,user_id,product_id,inventory_id,currency,amount,idempotency_key,request_hash,wallet_transaction_id,created_at)
 VALUES(v_purchase_id,v_user_id,v_product.id,v_inventory_id,v_product.currency,v_product.price,p_idempotency_key,v_hash,v_wallet_tx_id,v_now);
 RETURN QUERY SELECT v_purchase_id,v_product.id,v_product.currency,v_product.price,v_code,v_now;
END;
$function$;

ALTER FUNCTION voucher_private.purchase_voucher(uuid, text)
  OWNER TO postgres;

DO $buy_voucher_return_compat$
DECLARE
  v_existing_return text;
  v_expected_return constant text :=
    'TABLE(purchase_id uuid, product_id uuid, currency text, amount numeric, voucher_code text, purchased_at timestamp with time zone)';
BEGIN
  SELECT pg_catalog.pg_get_function_result('public.buy_voucher(uuid,text)'::pg_catalog.regprocedure)
    INTO v_existing_return;
  IF v_existing_return IS DISTINCT FROM v_expected_return THEN
    RAISE EXCEPTION 'public.buy_voucher(uuid,text) return type mismatch: expected %, found %',
      v_expected_return, v_existing_return
      USING ERRCODE = '0A000';
  END IF;
END;
$buy_voucher_return_compat$;

-- 2. Public SECURITY INVOKER Wrapper: public.buy_voucher
CREATE OR REPLACE FUNCTION public.buy_voucher(
  p_product_id uuid,
  p_idempotency_key text
)
RETURNS TABLE(
  purchase_id uuid,
  product_id uuid,
  currency text,
  amount numeric,
  voucher_code text,
  purchased_at timestamptz
)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO ''
AS $function$
BEGIN
 IF auth.uid() IS NULL OR COALESCE(auth.jwt() ->> 'is_anonymous','false')='true' THEN
  RAISE EXCEPTION 'A non-anonymous authenticated user is required' USING ERRCODE='28000';
 END IF;
 IF p_idempotency_key IS NULL OR pg_catalog.length(p_idempotency_key)<8
    OR pg_catalog.length(p_idempotency_key)>180
    OR pg_catalog.lower(pg_catalog.left(p_idempotency_key,4))='vch:' THEN
  RAISE EXCEPTION 'Invalid or reserved idempotency key' USING ERRCODE='22023';
 END IF;
 RETURN QUERY SELECT * FROM voucher_private.purchase_voucher(p_product_id,p_idempotency_key);
END;
$function$;

ALTER FUNCTION public.buy_voucher(uuid, text)
  OWNER TO postgres;

-- 3. RLS & ACL Lockdown on voucher_private & public.buy_voucher
DO $inventory_rls$
BEGIN
  IF to_regclass('voucher_private.voucher_inventory') IS NOT NULL THEN
    ALTER TABLE voucher_private.voucher_inventory ENABLE ROW LEVEL SECURITY;
    REVOKE ALL ON TABLE voucher_private.voucher_inventory
      FROM PUBLIC, anon, authenticated, service_role;
  END IF;
END;
$inventory_rls$;

REVOKE ALL ON SCHEMA voucher_private FROM PUBLIC, anon, service_role;
GRANT USAGE ON SCHEMA voucher_private TO authenticated;

REVOKE ALL ON FUNCTION voucher_private.purchase_voucher(uuid, text) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION voucher_private.purchase_voucher(uuid, text) TO authenticated;

REVOKE ALL ON FUNCTION public.buy_voucher(uuid, text) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.buy_voucher(uuid, text) TO authenticated;

COMMIT;