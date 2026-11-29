# Wallet test page

This is a minimal authenticated browser test page for the two wallet currencies. It is not a production UI.

## Run locally

From the repository root, serve the folder with any static HTTP server, for example:

```bash
python3 -m http.server 8000
```

Open `http://localhost:8000/tools/wallet-test/` in a browser.

## Connect

1. Enter the project's Supabase URL (pre-filled).
2. Paste the project's public anon/publishable key into the password-style field. It is not stored in this repository.
3. Sign in with the dedicated Auth test user's email and password.
4. The page reads only the signed-in user's wallets and active services. RLS filters wallet rows by `auth.uid()`.

## Test flow

- Confirm both `YER_OLD` and `YER_NEW` balances.
- Select the currency wallet and its matching `TEST ONLY` service.
- The test account needs an available balance before reserve can succeed. Fund it only through an approved test deposit process; this page cannot credit wallets.
- Click **reserve**. The page creates one idempotency key and calls `public.wallet_reserve`.
- Click **retry same request** to resend the exact same RPC arguments and key. The returned transaction ID should be identical.
- Select the open reservation and choose **Capture** or **Release**. Retry the same request to verify its idempotency key returns the same transaction ID.

## Security

- No `service_role`, database password, or secret key is included.
- The page uses the Supabase JS client from a pinned CDN version.
- Wallet and ledger tables are client-readable only; direct client INSERT/UPDATE/DELETE/TRUNCATE privileges are revoked. Balance mutations are only through authenticated RPC wrappers.
- The wrappers are `SECURITY INVOKER`, grant execution only to `authenticated`, and delegate to the existing ownership-checked, currency-bound private atomic routines.
- The `TEST ONLY` service rows are not provider integrations and do not represent production services.
- Do not use this page with a production account or production funds.
