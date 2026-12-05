-- REVIEW ONLY: assertions for fresh disposable last-voucher fixture described in protocol.
begin;
do $$
begin
 if (select count(*) from supplier_core.orders)<>1 then raise exception 'order count'; end if;
 if (select count(*) from supplier_core.payables)<>1 then raise exception 'payable count'; end if;
 if (select count(*) from supplier_core.vouchers where status='delivered')<>1 then raise exception 'voucher count'; end if;
 if (select count(*) from public.wallet_transactions where operation='debit' and idempotency_key like 'vch:%')<>1 then raise exception 'debit count'; end if;
 if (select sum(available_balance) from public.wallets) is distinct from 500::numeric then raise exception 'balance mismatch'; end if;
 if exists(select 1 from supplier_core.orders o join public.wallet_transactions t on t.id=o.debit_id join supplier_core.payables p on p.order_id=o.id where t.amount<>o.price or t.user_id<>o.buyer_id or t.wallet_id<>o.wallet_id or t.currency<>o.currency or p.amount<>o.supplier_amount or p.currency<>o.currency) then raise exception 'ledger mismatch'; end if;
end; $$;
rollback;
