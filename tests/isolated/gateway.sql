-- Synthetic database only; never use test.uid for production identity.
create role supplier_gateway nologin;
grant usage on schema supplier_core to supplier_gateway;
create function supplier_core.owned_package_network(p_package uuid) returns uuid language sql security definer set search_path='' as $$
select n.id from supplier_core.packages p join supplier_core.networks n on n.id=p.network_id join supplier_core.suppliers s on s.id=n.supplier_id where p.id=p_package and s.owner_id=auth.uid() and s.status='approved';
$$;
revoke all on function supplier_core.owned_package_network(uuid) from public,anon,authenticated;
grant execute on function supplier_core.owned_package_network(uuid),supplier_core.purchase(uuid,uuid,text),supplier_core.delivery(uuid),supplier_core.manage_network(uuid,text,text),supplier_core.manage_package(uuid,uuid,text,numeric,numeric,boolean),supplier_core.import_voucher(uuid,uuid,bytea,bytea),supplier_core.supplier_summary(),supplier_core.register_supplier(text),supplier_core.request_withdrawal(uuid,text,numeric,text) to supplier_gateway;
CREATE ROLE supplier_gateway_ci
LOGIN PASSWORD 'synthetic_gateway_ci';

GRANT supplier_gateway TO supplier_gateway_ci;
