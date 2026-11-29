# shomoukh-pay — Step 1 backend foundation

Supabase project: `shomoukh-pay`  
Project ref: `abxehyrbqtcbpysthcek`  
Region: `ap-south-1`

## Layout

- `supabase/migrations/20261129001259_initial_wallet_core.sql`: initial wallet schema and reserve/finalize RPCs.
- `supabase/migrations/20261129090000_service_currency_reserve.sql`: binds reserve requests to a service and checks wallet, service wallet currency, and settlement currency equality.
- `supabase/tests/wallets_full_cycle_test.sql`: rollback-only full-cycle test for both currencies.

## Currency rules

`YER_OLD` and `YER_NEW` are independent currencies. There is no automatic conversion. Deposit channels and wallet transactions are currency-bound. A service can only be charged when wallet currency, service wallet currency, and settlement currency match.

## Apply migrations

Apply the initial migration first, then the service-currency reservation migration. The initial migration was already applied to the Supabase project; the second migration is a follow-up hardening migration and must be applied before running the full-cycle test.

## Run the test

1. Create a dedicated Supabase Auth test user.
2. In `wallets_full_cycle_test.sql`, replace `test-user@example.com` with that user's email.
3. Run the whole file in Supabase SQL Editor as the database owner (`postgres`).
4. Expect PASS notices and the final PASS row.
5. The script wraps all changes in a transaction and rolls them back. It does not leave test credits or test rows behind.

The test simulates deposit approval using SQL Editor privileges and records matching deposit requests and credit ledger entries. It tests channel-currency mismatch rejection, service mismatch rejection, reservation, capture, release, idempotency retries, and balance invariants. It does not constitute a production deposit approval workflow.

## Security notes

- Never commit `.env`, service-role keys, JWT secrets, private keys, or database passwords.
- Never expose the Supabase `service_role` key in browser/mobile code.
- Do not grant clients direct INSERT/UPDATE/DELETE access to wallet balances or ledger tables.
- The wallet RPC functions use `SECURITY DEFINER`, a fixed empty search path, and explicit user ownership checks.
- This step contains no UI, payment provider, hotspot, or parcel integrations.


## Migration reconciliation and security review

A review-only branch restores migration files to the versions recorded in the database registry and documents the historical drift and security recommendations. See [supabase/docs/migration-history-and-security-review.md](supabase/docs/migration-history-and-security-review.md). The browser wallet RPC SQL is kept under `supabase/review/` because its timestamp is not present in the migration registry; live wrapper functions do exist, so registry absence alone does not prove it was never applied. The security-hardening SQL is a draft only and must not be applied without review and approval.
