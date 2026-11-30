# SP-002 remediation notes — review branch only

Status: draft remediation. Nothing in this document authorizes applying migrations, running SQL, or deploying.

## Scope and safety boundary

Work is limited to branch `remediation/sp002-orders-reconciliation-schema-20261130`. The branch was compared with the required starting commit `92c87af17a18a98182b77b6458e384c2828bc46e` before edits and was identical at that point.

No database SQL, migration, test, RPC, or Supabase schema operation has been executed as part of this remediation. No production project, wallet balance, Cloudflare resource, or checklist has been touched. No PR has been opened.

## Fail-closed service-order behavior

- Authenticated users may create orders and move them through the reservation/executing stages, but cannot assert `completed`.
- `public.service_orders` has RLS enabled and an authenticated read-only policy. `FORCE ROW LEVEL SECURITY` is deliberately deferred until the `SECURITY DEFINER` owner’s `BYPASSRLS` status is verified; enabling FORCE without that check could break legitimate definer-owned writes.
- A reservation may be marked failed and released only while it is still `reserved`, before execution.
- `completed` and post-execution `failed`/`reversed` outcomes are blocked until a trusted provider verification path is designed and approved.
- The public reconciliation RPC is a fail-closed stub and its execution is revoked from application roles. It cannot accept client-supplied provider outcomes.
- No webhook header, signature algorithm, HMAC key format, timestamp tolerance, replay window, or payload schema has been invented. These require the selected provider's official documentation and a separately reviewed server-side verifier.

This intentionally favors holding an executing reservation for manual review over an unauthenticated or client-asserted capture/release. It is not a completed provider integration.

## Provider metadata validation

The service-order metadata migration adds database checks for secret-like material and reserved `vch:` content across request/result/provider JSON payloads and provider/reconciliation text fields. These are defense-in-depth checks, not a substitute for minimizing stored payloads or reviewing provider-specific schemas. Because the constraints validate existing rows when added, a read-only preflight scan of existing service-order rows is required before any application; rows that violate the new checks must be handled under a separately approved data-remediation plan.

## Voucher core migration provenance

The isolated Supabase migration registry was previously read and showed version `20261129025249`, name `voucher_core_contract`. The statement was obtained from the database migration-history record, not from a matching repository migration file. There is no matching `20261129025249_voucher_core_contract.sql` file in this branch's migration directory.

The exact full statement has not yet been captured in this branch and byte-for-byte compared with the live isolated schema. Therefore this branch deliberately does **not** reconstruct or fabricate a migration file from excerpts or summaries. Before any database test, the complete registry statement must be exported, secrets/PII screened, and compared against the actual isolated tables, constraints, functions, policies, and grants. Until then, migration provenance and schema equivalence remain **NOT VERIFIED**.

The existing `20261130000200_voucher_security_hardening.sql` depends on the voucher core objects; its presence does not prove that those objects are safely reproducible in a fresh environment.

## Test status

`supabase/tests/service_orders_security_contract_test.sql` is a read-only catalog contract test draft. It is not executed here and does not prove runtime behavior of reserve/capture/release. Full behavior tests require a dedicated disposable isolated database, a verified baseline, reviewed dependencies, and a separately approved isolation/recovery plan.

## Runtime test matrix still required

The catalog test is only a static contract check. Before the remediation can be considered validated, a separate runtime suite must cover at least:

- Independent `YER_OLD` and `YER_NEW` wallets, services, reservations, and ledger entries; reject every wallet/service/settlement currency mismatch without implicit conversion.
- Reservation idempotency: same key and same request returns the original transaction; same key with changed request data is rejected.
- Reserve balance invariants, no negative available/held balances, and exact ledger-to-wallet currency equality.
- Capture is rejected for authenticated clients in every order state; only a future trusted provider-verification path may authorize capture.
- Release is allowed for a reserved order before execution; post-execution failure/reversal is rejected until trusted verification exists.
- Case-insensitive rejection of `vch:`/`VCH:` reserved prefixes and secret-like values across all provider/request/result metadata fields.
- Voucher idempotency and inventory invariants: one purchase per request, no duplicate debit, and no reissue of sold inventory.

These runtime tests are not yet implemented or executed because the dedicated test fixture and the exact voucher-core baseline are not verified. Do not infer a passing result from the catalog test.

## Required gates before any Supabase test

1. Capture the complete `voucher_core_contract` migration statement from the isolated migration registry and compare it to the live isolated schema.
2. Review the complete branch diff, including migration ordering, ownership, function security modes, search paths, schema/table/function ACLs, RLS/FORCE RLS, and a read-only scan for existing rows that would violate the new constraints.
3. Confirm a dedicated disposable test target and backup/recovery strategy; do not assume a transaction rollback reverses every effect.
4. Obtain a separate explicit approval for the exact isolated project, SQL, and test plan.

Production Supabase, real balances, Cloudflare, and the checklist remain out of scope.
