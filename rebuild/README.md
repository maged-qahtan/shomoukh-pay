# Shomoukh Pay — Clean Core v1

This directory is a clean-room prototype. It is intentionally separate from the legacy schema and migrations.

## Safety boundary

- Never apply these SQL files to production project `abxehyrbqtcbpysthcek`.
- The existing isolated project `zadypjemjmpmzxvwhwag` already contains earlier migrations and tables; it is **not** a clean target. Do not reset or drop it.
- Apply only to a newly created, empty, isolated Supabase project.
- Do not put a Supabase `service_role` key in the browser, HTML, repository, or user device.
- The browser console accepts only the publishable/anon key and a disposable test account.
- No production deployment or project settings are changed by this directory.

## Contents

- `sql/001_clean_wallet_core.sql` — private wallet schema, ledger, orders, RLS, reserve/release primitives.
- `sql/002_worker_and_rpc_boundary.sql` — worker-only execution/evidence/capture/release-failed paths and public RPC wrappers.
- `sql/003_read_views_and_wallet_provisioning.sql` — safe authenticated read views and worker wallet provisioning.
- `test-console.html` — browser test console for both currencies, idempotency, release, invalid amounts, and client-side privilege denial.

Apply SQL files in numeric order using the SQL editor of the **new isolated project only**.

## Initial setup

1. Create a new Supabase project in the selected organization and region.
2. Create a disposable test user in Supabase Auth (email/password).
3. Apply SQL files 001, 002, and 003 in order.
4. In the SQL editor, provision both zero-balance wallets for the test account:

```sql
insert into wallet_core.wallets(user_id, currency, available_minor, reserved_minor)
select id, c.currency, 10000, 0
from auth.users
cross join (values ('YER_OLD'), ('YER_NEW')) as c(currency)
where email = 'YOUR_DISPOSABLE_TEST_EMAIL'
on conflict (user_id, currency) do update
set available_minor = excluded.available_minor,
    reserved_minor = 0,
    updated_at = now();
```

This is a test-only funding fixture. Do not run it against production or any account containing real funds.

5. Open `test-console.html` from a local static server or browser. Enter the new project's URL, publishable/anon key, and disposable test credentials.
6. Run the two-currency reserve/release tests, then the client-tampering tests.

## Expected test results

- YER_OLD reserve moves the exact amount from available to reserved.
- Repeating the same reserve idempotency key returns the same order ID and does not reserve twice.
- YER_NEW behaves independently and never reads or spends YER_OLD.
- Release restores the exact amount to the same currency.
- Repeating release with the same key has no second financial effect.
- Zero and negative amounts are rejected.
- An authenticated browser cannot invoke worker capture or mutate wallet balances/orders directly.

After a successful reserve/release cycle, both wallets should return to their starting available amounts and reserved amounts should be zero.

## Deliberate limitations

- There is no provider integration, provider credential, or invented provider protocol.
- A trusted backend adapter must independently verify provider evidence before calling the worker proof RPC.
- Customer release is permitted only while an order remains `reserved` (not yet handed to execution). A failed executing order requires verified failure evidence and the worker-only release path.
- Capture is worker-only and requires a recorded success proof.
- Reversal is represented as a distinct ledger kind/event category but its operational contract and authorization policy are intentionally not implemented in v1.
- Funding, refunds, merchant settlement, fees, limits, disputes, and external service adapters are out of scope for this first testable seed.

## Current verification status

**NOT RUN / NOT VERIFIED.** The SQL and test console have been prepared in GitHub. They have not been applied to a fresh database or executed against a live Auth user yet. Do not treat this as production-ready or as proof of financial correctness until the isolated integration tests and security review pass.
