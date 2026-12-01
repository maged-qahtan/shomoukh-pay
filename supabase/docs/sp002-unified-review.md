# SP-002 unified GitHub review — security findings

**Scope:** GitHub repository files on `remediation/sp002-orders-reconciliation-schema-20261130` only. No Supabase connection, SQL execution, database migration, Cloudflare change, PR, merge, deployment, or checklist modification was performed.

## Confirmed source-level finding

Before this remediation, the historical wallet migration granted `authenticated` EXECUTE on `private.finalize_reservation(uuid,text,text)`, and the review-only browser RPC SQL granted `authenticated` EXECUTE on `public.wallet_finalize_reservation(uuid,text,text)`. That wrapper forwarded the caller-supplied action to the private finalizer, which accepts both `capture` and `release`. The branch now revokes those direct paths in the ordered wallet-wrapper migration and updates both review SQL artifacts so they no longer restore client finalizer access.

## Branch remediation

- Added `20261130000050_wallet_rpc_wrappers_and_capture_lockdown.sql` before the voucher migration: it defines the wallet RPC wrappers, keeps reserve callable by authenticated users, and revokes finalizer EXECUTE from PUBLIC, anon, authenticated, and service_role.
- The migration conditionally revokes the same privileges from the public wrapper if that function exists in the target schema.
- The service-order implementation is SECURITY DEFINER; its owner can perform its intended internal call while direct application-role execution is revoked. This claim is based on the SQL security model and source definitions, not on a live database execution.
- Removed the unreachable `so-capture-` branch from the client transition implementation entirely; `completed` remains rejected until trusted provider verification exists.
- Added `service_orders_capture_acl_test.sql` to assert the finalizer ACLs and deny column-level UPDATE grants on sensitive service-order fields.

## Other confirmed constraints and unresolved gates

- The service-order transition source rejects client-asserted `completed`, rejects post-execution `failed`/`reversed`, and disables reversal pending trusted provider verification.
- The reconciliation RPC is a fail-closed stub with application-role EXECUTE revoked.
- The voucher hardening migration depends on voucher-core objects, but no matching `voucher_core_contract` migration file is present in the branch. The exact historical statement and fresh-install provenance remain unverified; no replacement migration has been fabricated.
- The existing catalog test and the new ACL test have not been executed. No runtime financial, concurrency, RPC, or live ACL test has been run.
- No live database privileges, column ACLs, ownership, role memberships, FORCE RLS, triggers, or deployed function definitions are certified by this GitHub-only review.

## Required independent gates

1. Verify the exact voucher-core migration statement and schema baseline in the separately authorized isolated project.
2. Apply and test migrations only after a separate explicit isolated-environment authorization.
3. Run catalog and runtime tests in a disposable isolated database, including both currencies, reserve/release invariants, duplicate requests, voucher inventory, and all direct/indirect capture paths.
4. Obtain an independent review of the complete final branch diff. Gemini review has not been submitted from this session.

**Status:** source-level direct capture path identified and remediated in branch files; overall project remains **BLOCKED** pending migration provenance, test execution, and live ACL verification.
