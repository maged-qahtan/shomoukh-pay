#!/usr/bin/env bash
set -euo pipefail
export PGHOST=127.0.0.1 PGPORT=5432 PGUSER=postgres PGDATABASE=shomoukh_ci PGPASSWORD=synthetic_ci_only
p(){ psql -X -v ON_ERROR_STOP=1 "$@"; }
[[ "$(p -Atc 'select current_database()')" == shomoukh_ci ]]
p -f tests/isolated/bootstrap.sql
for f in supplier_core_schema_draft.sql supplier_order_engine.draft.sql supplier_delivery.draft.sql supplier_management.draft.sql supplier_onboarding_withdrawals.draft.sql; do
 sed -E 's/^rollback;.*$/commit;/' "supabase/review/$f" | p
done
p -f tests/isolated/fixture.sql
a=00000000-0000-4000-8000-000000000001
b=00000000-0000-4000-8000-000000000002
wa=00000000-0000-4000-8000-000000000011
wb=00000000-0000-4000-8000-000000000012
pkg=00000000-0000-4000-8000-000000000031
buy(){ p -Atc "select set_config('test.uid','$1',false); select supplier_core.purchase('$pkg','$2','$3');"; }
buy "$a" "$wa" first-key > /tmp/buy-a.log 2>&1 & x=$!
buy "$b" "$wb" second-key > /tmp/buy-b.log 2>&1 & y=$!
set +e
wait "$x"; rx=$?; wait "$y"; ry=$?
set -e
if [[ $rx == 0 && $ry != 0 ]]; then winner=$a; wallet=$wa; key=first-key; loser=$b; grep -q 'out of stock' /tmp/buy-b.log
elif [[ $ry == 0 && $rx != 0 ]]; then winner=$b; wallet=$wb; key=second-key; loser=$a; grep -q 'out of stock' /tmp/buy-a.log
else cat /tmp/buy-{a,b}.log; exit 1; fi
p -f supabase/review/supplier_order_assertions.draft.sql
id=$(p -Atc 'select id from supplier_core.orders')
[[ "$(buy "$winner" "$wallet" "$key" | tail -1)" == "$id" ]]
[[ "$(p -Atc "select set_config('test.uid','$loser',false); select count(*) from supplier_core.delivery('$id')" | tail -1)" == 0 ]]
[[ "$(p -Atc "select set_config('test.uid','$winner',false); select count(*) from supplier_core.delivery('$id')" | tail -1)" == 1 ]]
p -f supabase/review/supplier_order_assertions.draft.sql
[[ "$(p -Atc "select has_function_privilege('authenticated','supplier_core.purchase(uuid,uuid,text)','EXECUTE')")" == f ]]
echo 'isolated last-voucher, retry, ownership and ACL assertions passed'

# Supplier isolation and duplicate fingerprint checks using synthetic owner.
p -Atc "select set_config('test.uid','$a',false); select count(*) from supplier_core.supplier_summary()" | tail -1 | grep -qx 1
p -Atc "select set_config('test.uid','$b',false); select count(*) from supplier_core.supplier_summary()" | tail -1 | grep -qx 0
if p -c "select set_config('test.uid','$b',false); select supplier_core.manage_network('00000000-0000-4000-8000-000000000021','Forbidden','YER_OLD')"; then exit 1; fi
p -Atc "select set_config('test.uid','$a',false); select supplier_core.import_voucher('$pkg',gen_random_uuid(),decode(repeat('ab',32),'hex'),decode('abcd','hex'))" | tail -1 | grep -qx f
echo 'supplier isolation and duplicate import assertions passed'

sid=00000000-0000-4000-8000-000000000021
wid=$(p -Atc "select set_config('test.uid','$a',false); select supplier_core.request_withdrawal('$sid','YER_OLD',450,'withdraw-001')" | tail -1)
[[ "$(p -Atc "select set_config('test.uid','$a',false); select supplier_core.request_withdrawal('$sid','YER_OLD',450,'withdraw-001')" | tail -1)" == "$wid" ]]
if p -c "select set_config('test.uid','$a',false); select supplier_core.request_withdrawal('$sid','YER_OLD',1,'withdraw-002')"; then exit 1; fi
p -c "select supplier_core.review_withdrawal('$wid',false)"
p -c "select set_config('test.uid','$a',false); select supplier_core.request_withdrawal('$sid','YER_OLD',450,'withdraw-003')"
echo 'withdrawal limit, retry and rejection assertions passed'

p -f tests/isolated/gateway.sql
p -Atc "set role supplier_gateway; select set_config('test.uid','$a',false); select count(*) from supplier_core.supplier_summary()" | tail -1 | grep -qx 1
p -Atc "set role supplier_gateway; select set_config('test.uid','$b',false); select count(*) from supplier_core.supplier_summary()" | tail -1 | grep -qx 0
if p -c "set role supplier_gateway; select * from supplier_core.vouchers"; then exit 1; fi
if p -c "set role supplier_gateway; select supplier_core.review_supplier('$sid',true)"; then exit 1; fi
# Concurrent replay of the already committed winning purchase.
buy "$winner" "$wallet" "$key" >/tmp/replay1 & x=$!
buy "$winner" "$wallet" "$key" >/tmp/replay2 & y=$!
wait "$x"; wait "$y"
[[ "$(tail -1 /tmp/replay1)" == "$id" && "$(tail -1 /tmp/replay2)" == "$id" ]]
[[ "$(p -Atc 'select count(*) from supplier_core.orders')" == 1 ]]
echo 'restricted gateway and concurrent replay assertions passed'
p -f tests/isolated/rollback.sql
