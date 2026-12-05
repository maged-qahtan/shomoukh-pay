-- REVIEW ONLY; requires order and voucher drafts. No grants to client roles.
begin;
create function supplier_core.delivery(p_order uuid)
returns table(voucher_id uuid, encrypted_code bytea)
language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 return query select v.id,v.encrypted_code from supplier_core.orders o
 join supplier_core.vouchers v on v.id=o.voucher_id
 where o.id=p_order and o.buyer_id=auth.uid() and v.status='delivered';
end; $$;
revoke all on function supplier_core.delivery(uuid) from public,anon,authenticated;
rollback;
