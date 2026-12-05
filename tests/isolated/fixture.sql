insert into auth.users values ('00000000-0000-4000-8000-000000000001'),('00000000-0000-4000-8000-000000000002');
insert into public.wallets(id,user_id,currency,available_balance) values ('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-000000000001','YER_OLD',500),('00000000-0000-4000-8000-000000000012','00000000-0000-4000-8000-000000000002','YER_OLD',500);
insert into supplier_core.suppliers(id,owner_id,name,status) values ('00000000-0000-4000-8000-000000000021','00000000-0000-4000-8000-000000000001','Synthetic','approved');
insert into supplier_core.networks(id,supplier_id,name,currency) values ('00000000-0000-4000-8000-000000000022','00000000-0000-4000-8000-000000000021','Synthetic','YER_OLD');
insert into supplier_core.packages(id,network_id,currency,name,price,supplier_amount,published) values ('00000000-0000-4000-8000-000000000031','00000000-0000-4000-8000-000000000022','YER_OLD','Test',500,450,true);
insert into supplier_core.vouchers(network_id,package_id,code_fingerprint,encrypted_code) values ('00000000-0000-4000-8000-000000000022','00000000-0000-4000-8000-000000000031',decode(repeat('ab',32),'hex'),decode('abcd','hex'));
