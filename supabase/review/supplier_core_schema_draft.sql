-- REVIEW ONLY. Do not apply. Live metadata reviewed 2026-12-05; integration gates remain.
begin;
create schema supplier_core;
revoke all on schema supplier_core from public, anon, authenticated;
create table supplier_core.suppliers (
 id uuid primary key default gen_random_uuid(),
 owner_id uuid not null references auth.users(id),
 name text not null check(length(trim(name)) between 1 and 120),
 status text not null default 'pending' check(status in ('pending','approved','suspended')),
 created_at timestamptz not null default now()
);
create table supplier_core.networks (
 id uuid primary key default gen_random_uuid(),
 supplier_id uuid not null references supplier_core.suppliers(id),
 name text not null check(length(trim(name)) between 1 and 120),
 currency text not null check(currency in ('YER_OLD','YER_NEW')),
 unique(supplier_id,name,currency), unique(id,currency)
);
create table supplier_core.packages (
 id uuid primary key default gen_random_uuid(),
 network_id uuid not null,
 currency text not null,
 name text not null check(length(trim(name)) between 1 and 120),
 price numeric(18,2) not null check(price>0),
 supplier_amount numeric(18,2) not null check(supplier_amount>0 and supplier_amount<=price),
 published boolean not null default false,
 foreign key(network_id,currency) references supplier_core.networks(id,currency),
 unique(network_id,name), unique(id,network_id)
);
create table supplier_core.vouchers (
 id uuid primary key default gen_random_uuid(),
 network_id uuid not null,
 package_id uuid not null,
 code_fingerprint bytea not null check(octet_length(code_fingerprint)=32),
 encrypted_code bytea not null check(octet_length(encrypted_code)>0),
 status text not null default 'available' check(status in ('available','reserved','delivered','disabled')),
 foreign key(package_id,network_id) references supplier_core.packages(id,network_id),
 unique(network_id,code_fingerprint)
);
create index vouchers_available on supplier_core.vouchers(package_id,id) where status='available';
alter table supplier_core.suppliers enable row level security;
alter table supplier_core.networks enable row level security;
alter table supplier_core.packages enable row level security;
alter table supplier_core.vouchers enable row level security;
revoke all on all tables in schema supplier_core from public, anon, authenticated;
-- Deny all client access until reviewed server API and tenant checks exist.
-- No grants, no financial RPC changes, no payment or order integration.
rollback; -- deliberate safety guard; not an executable production migration.
