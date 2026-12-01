# shomoukh-pay — Step 1 backend foundation

Supabase project: `shomoukh-pay`  
Project ref: `abxehyrbqtcbpysthcek`  
Region: `ap-south-1`

## Layout

- `supabase/migrations/20261129001259_initial_wallet_core.sql`: historical initial wallet schema and reserve/finalize RPC snapshot. This file is retained for reconciliation and reference; do not replay it against an existing database.
- `supabase/migrations/20261129001815_service_currency_reserve.sql`: canonical repository copy of the registered service-currency reservation migration.
- `supabase/migrations/20261129010013_step2_test_funding_and_reversal.sql`: canonical historical test-funding/reversal migration record; operator-only historical material, not a funding workflow.
- `supabase/review/`: review-only SQL artifacts and drafts. Files in this directory are not migrations and are not automatically applied by migration tooling.

## Currency rules

`YER_OLD` and `YER_NEW` are independent currencies. There is no automatic conversion. Deposit channels and wallet transactions are currency-bound. A service can only be charged when wallet currency, service wallet currency, and settlement currency match.

## Migration handling and approval requirements

The migration history and reconciliation details are documented in [supabase/docs/migration-history-and-security-review.md](supabase/docs/migration-history-and-security-review.md).

The first historical migration, `20261129001259_initial_wallet_core.sql`, is a reference snapshot restored from the database migration registry. It describes the historical baseline; **do not rerun or replay it against an existing database**.

Treat the contents of `supabase/review/`—including browser RPC SQL and security-hardening drafts—as review material only. They are not approved migrations and are not part of the automatically applied migration sequence. Their presence does not establish whether similar SQL may already exist in a live database.

No migration, SQL script, or review draft may be applied to any database based only on its presence in this repository or pull request. Before any proposed database change, obtain separate, explicit approval for the specific target environment and change, capture and verify a current database baseline/backup, review dependencies and current live state, and prepare a tested rollback/recovery plan. Record the approval and execution plan before proceeding. A pull request marked Draft is not authorization to deploy or apply SQL.

## Tests

The wallet full-cycle SQL test is rollback-oriented test material, not a production deposit-approval workflow. It simulates deposit approval using SQL Editor privileges and covers channel-currency mismatch rejection, service mismatch rejection, reservation, capture, release, idempotency retries, and balance invariants.

Do not run this test against an existing or shared database without separate, explicit approval for the isolated target, a captured baseline, and a reviewed rollback plan. If approved for a dedicated isolated test environment, use a dedicated test user and verify the final rollback and absence of residual test rows and balances. The script's transaction rollback behavior is not a substitute for a backup or recovery plan.

## Security notes

- Never commit `.env`, service-role keys, JWT secrets, private keys, or database passwords.
- Never expose the Supabase `service_role` key in browser/mobile code or use the service_role credential for these review tasks.
- Do not grant clients direct INSERT/UPDATE/DELETE access to wallet balances or ledger tables.
- The wallet RPC functions use `SECURITY DEFINER`, a fixed empty search path, and explicit user ownership checks.
- This step contains no UI, payment provider, hotspot, or parcel integrations.

## SP-002 service-order remediation (review only)

See [supabase/docs/sp002-remediation-notes.md](supabase/docs/sp002-remediation-notes.md) for the fail-closed remediation scope, voucher migration provenance status, and gates before isolated testing. The catalog-only draft test is [supabase/tests/service_orders_security_contract_test.sql](supabase/tests/service_orders_security_contract_test.sql); it has not been executed.

## Migration reconciliation and security review

This review branch restores migration files to the versions recorded in the database registry and documents historical drift and security recommendations. See [supabase/docs/migration-history-and-security-review.md](supabase/docs/migration-history-and-security-review.md).

The browser wallet RPC SQL is kept under `supabase/review/` because its timestamp is not present in the migration registry; live wrapper functions do exist, so registry absence alone does not prove it was never applied. The security-hardening SQL is a draft only, remains isolated under `supabase/review/`, and must not be applied without separate review and explicit approval.


## Wallet capture ACL hardening

The service-order workflow uses `supabase/migrations/20261130000050_wallet_rpc_wrappers_and_capture_lockdown.sql` to define its wallet RPC wrappers and revoke direct EXECUTE on both private and public finalizer functions from application roles. The public reserve wrapper remains authenticated-only. The corresponding catalog-only contract is `supabase/tests/service_orders_capture_acl_test.sql`; it is not executed by repository file edits.
