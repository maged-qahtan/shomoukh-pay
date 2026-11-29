# Migration history and security review (review branch)

**Scope:** documentation and SQL artifacts for review only. Nothing in this directory has been applied to either Supabase project. This branch is based on `main` at `4b4dcc557967a1035408681cb38d4386b05a8516`.

## Canonical migration history snapshot

The main Supabase project's migration registry reports exactly these three versions:

| Version | Name | Restored file |
|---|---|---|
| `20261129001259` | `initial_wallet_core` | `supabase/migrations/20261129001259_initial_wallet_core.sql` |
| `20261129001815` | `service_currency_reserve` | `supabase/migrations/20261129001815_service_currency_reserve.sql` |
| `20261129010013` | `step2_test_funding_and_reversal` | `supabase/migrations/20261129010013_step2_test_funding_and_reversal.sql` |

The first file was restored verbatim from `supabase_migrations.schema_migrations.statements`. The previous README pointed to `20261128193631_initial_wallet_core.sql`, which did not match the registered version and was absent from the repository.

## Reconciliation notes

### initial_wallet_core

The restored historical SQL creates `wallets`, `deposit_channels`, `deposit_requests`, `services`, and `wallet_transactions`; adds currency-bound keys/constraints and indexes; enables RLS with owner/active-row SELECT policies; and defines the original three-argument reserve function plus finalization function. It is a historical baseline, not a script to replay against the existing project.

### service_currency_reserve

### Decision: retain the legacy reserve-function signature for now

**Decision: keep the legacy three-argument overload in place; do not drop it from this restored historical migration.** The legacy signature is `private.reserve_funds(uuid, numeric, text)`, created by the initial wallet-core migration. The service-currency migration introduces the four-argument overload `private.reserve_funds(uuid, uuid, numeric, text)` (including the service identifier).

The restored `20261129001815_service_currency_reserve.sql` explicitly revokes execution from `PUBLIC`, `anon`, and `authenticated` on the legacy three-argument signature, and grants `authenticated` execution on the four-argument signature. The repeated revoke of the legacy signature is redundant, but it is part of the restored registry statement and is intentionally left unchanged. A revoke is not a function drop: the legacy definition remains in the historical schema while ordinary client execution is withdrawn by the recorded ACL statements. This documentation does not claim that every effective privilege path, owner privilege, role membership, or dependency has been verified in the live database.

This is the safer review decision because repository SQL alone cannot establish whether other database objects, scheduled jobs, external callers, or operational tooling still depend on the old overload, nor can it establish the complete live dependency and privilege state. **If removal is later approved, perform it only in a separate, explicitly approved migration** after inspecting PostgreSQL dependency metadata and all relevant function/table/schema privileges and role memberships in the exact target environment; identify and migrate any callers; test the replacement path in isolation; and prepare a verified rollback plan. Until those checks and a separate approval are complete, retain the legacy definition with its existing revoke statements.

The canonical restored migration file is intentionally not edited, rewritten, or replayed as part of this documentation change. No database inspection or mutation is performed by this commit.


The database registry version is `20261129001815`; the old repository filename was `20261129090000_service_currency_reserve.sql`. The canonical file now mirrors the registered statement text. The old repository file additionally drops the superseded three-argument function; the registered SQL snapshot does not contain that DROP. This is a material drift and is intentionally not silently merged into the historical migration. The live database also has ACL state that does not simply follow from this recorded SQL snapshot; see live-state notes below.

### step2_test_funding_and_reversal

The database registry version is `20261129010013`; the old repository filename was `20261129120000_step2_test_funding_and_reversal.sql`. The canonical file mirrors the database's recorded SQL. This is operator-only test code, but it hardcodes a fixed account identifier documented in the historical migration and a fixed 100.00 credit. Do not invoke it or use it as a funding workflow. Its presence here is historical reconciliation only.

### browser_wallet_test_rpc

The SQL formerly stored under `supabase/migrations/20261129100000_browser_wallet_test_rpc.sql` is retained under `supabase/review/` so migration tooling will not treat it as a pending migration by filename. The registry returned only the three versions listed above and did not include `20261129100000`. However, the live database contains both public wrapper functions, so the absence of a registry row does **not** prove that the SQL was never applied; it may have been applied outside migration tracking. The file is documented, not classified as safely unapplied.

## Live-state snapshot observed read-only on 2026-11-29

- All five wallet/deposit/service tables have RLS enabled.
- `wallets`, `wallet_transactions`, and `services`: authenticated has SELECT; anon has no table ACL; service_role retains its existing database-managed grants.
- `deposit_channels` and `deposit_requests`: ACL snapshot showed broad table privileges for anon and authenticated even though RLS is enabled. RLS is not a substitute for revoking unnecessary table privileges.
- `private.reserve_funds(uuid,uuid,numeric,text)` is SECURITY DEFINER with empty search_path; its live ACL included PUBLIC and authenticated EXECUTE.
- `private.finalize_reservation(uuid,text,text)` is SECURITY DEFINER with empty search_path; its live ACL included authenticated EXECUTE.
- The two `public.wallet_*` wrappers are SECURITY INVOKER with empty search_path; their live ACL included authenticated and service_role EXECUTE.
- These are observations, not a claim that every route is externally reachable. The private schema's PostgREST exposure setting was not established in this review.

## Security hardening draft

See `supabase/review/20261129150000_wallet_security_hardening.draft.sql`. It proposes:
- Case-insensitive `vch:` rejection in both private wallet routines with SQLSTATE `22023`.
- No table-level CHECK constraint on `wallet_transactions.idempotency_key`.
- Revoke PUBLIC/anon EXECUTE on internal routines and retain authenticated EXECUTE required by the SECURITY INVOKER wrappers.
- Explicit SECURITY INVOKER on the public wrappers, with authenticated-only client EXECUTE.
- Revoke anon and broad authenticated table ACLs, then restore authenticated SELECT only while preserving existing RLS policies.

This is a proposal, not an approved migration. It deliberately does not change default privileges, rewrite RLS policies, or alter service_role grants. Verify dependencies and run security advisors/tests in an isolated environment before any deployment approval.

## Review-only boundaries

- No SQL was applied to `abxehyrbqtcbpysthcek` or `zadypjemjmpmzxvwhwag`.
- No balances or ledger rows were changed.
- No service-role credential or role was used.
- No production screens, provider integrations, hotspot, or parcel features are included.
- No merge or pull request was created.
