-- REVIEW ONLY. Requires supplier core and order drafts.
begin;
create function supplier_core.manage_network(p_supplier uuid,p_name text,p_currency text)
returns uuid language plpgsql security definer set search_path='' as $$
declare result_id uuid;
begin
 if auth.uid() is null then raise exception 'auth required'; end if;
 perform 1 from supplier_core.suppliers where id=p_supplier and owner_id=auth.uid() and status='approved' for share;
 if not found then raise exception 'forbidden'; end if;
 insert into supplier_core.networks(supplier_id,name,currency) values(p_supplier,trim(p_name),p_currency) returning id into result_id;
 return result_id;
end; $$;
create function supplier_core.manage_package(p_network uuid,p_package uuid,p_name text,p_price numeric,p_amount numeric,p_publish boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare result_id uuid; cur text;
begin
 if auth.uid() is null or p_price is null or p_amount is null or p_price<>round(p_price,2) or p_amount<>round(p_amount,2) then raise exception 'invalid'; end if;
 select n.currency into cur from supplier_core.networks n join supplier_core.suppliers s on s.id=n.supplier_id where n.id=p_network and s.owner_id=auth.uid() and s.status='approved';
 if not found then raise exception 'forbidden'; end if;
 if p_package is null then
 insert into supplier_core.packages(network_id,currency,name,price,supplier_amount,published) values(p_network,cur,trim(p_name),p_price,p_amount,false) returning id into result_id;
 else
 update supplier_core.packages set name=trim(p_name),price=p_price,supplier_amount=p_amount,published=coalesce(p_publish,false) where id=p_package and network_id=p_network returning id into result_id;
 if not found then raise exception 'forbidden'; end if;
 end if;
 return result_id;
end; $$;
create function supplier_core.import_voucher(p_package uuid,p_id uuid,p_fingerprint bytea,p_ciphertext bytea)
returns boolean language plpgsql security definer set search_path='' as $$
declare net uuid; inserted uuid;
begin
 if auth.uid() is null then raise exception 'auth required'; end if;
 select p.network_id into net from supplier_core.packages p join supplier_core.networks n on n.id=p.network_id join supplier_core.suppliers s on s.id=n.supplier_id where p.id=p_package and s.owner_id=auth.uid() and s.status='approved';
 if not found then raise exception 'forbidden'; end if;
 insert into supplier_core.vouchers(id,network_id,package_id,code_fingerprint,encrypted_code) values(p_id,net,p_package,p_fingerprint,p_ciphertext) on conflict(network_id,code_fingerprint) do nothing returning id into inserted;
 return inserted is not null;
end; $$;
create function supplier_core.supplier_summary()
returns table(package_id uuid,currency text,available bigint,sold bigint,gross numeric,payable numeric)
language sql security definer set search_path='' as $$
select p.id,p.currency,
 (select count(*) from supplier_core.vouchers v where v.package_id=p.id and v.status='available'),
 (select count(*) from supplier_core.orders o where o.package_id=p.id),
 (select coalesce(sum(o.price),0) from supplier_core.orders o where o.package_id=p.id),
 (select coalesce(sum(a.amount),0) from supplier_core.payables a join supplier_core.orders o on o.id=a.order_id where o.package_id=p.id and a.supplier_id=s.id)
from supplier_core.packages p join supplier_core.networks n on n.id=p.network_id join supplier_core.suppliers s on s.id=n.supplier_id where s.owner_id=auth.uid();
$$;
revoke all on function supplier_core.manage_network(uuid,text,text),supplier_core.manage_package(uuid,uuid,text,numeric,numeric,boolean),supplier_core.import_voucher(uuid,uuid,bytea,bytea),supplier_core.supplier_summary() from public,anon,authenticated;
rollback;
