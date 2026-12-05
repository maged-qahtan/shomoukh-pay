# Supplier integration readiness
Review only; no deployment or Supabase connection.
Decision: ready for isolated adapter development, not production.
Verified prior CI 47457854346: financial SQL, browser journey and zero npm audit findings.
Blocking gates:
- Commit generated package-lock.json and enforce npm ci unconditionally; audit before browser downloads.
- Implement restricted transactional DB adapter, verified identity binding, no privileged browser credentials, rate limits and request deadlines.
- Add atomic import batch or explicit partial-success recovery; preserve code normalization contract and key rotation.
- Implement separate administrative authorization, audit trail, payout reconciliation and immutable settlement references.
- Test simultaneous same-key purchases, injected rollback, wrong wallet/currency, concurrent withdrawals and role-denied calls.
- XLSX parser is synthetic only; review ZIP/XML parser differential, CRC, decompression resource limits and real workbook compatibility before accepting secrets.
- Replace local UI simulation with authenticated API, remove self-approval controls, test cross-tenant access.
- Validate full schema in disposable PostgreSQL, not a live Supabase project.
