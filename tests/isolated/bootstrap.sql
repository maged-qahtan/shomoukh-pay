create role anon; create role authenticated;
create schema auth;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('test.uid',true),'')::uuid$$;
create table public.wallets(id uuid primary key,user_id uuid not null references auth.users, currency text not null,available_balance numeric(18,2) not null check(available_balance>=0),held_balance numeric(18,2) not null default 0,updated_at timestamptz default now(),unique(id,currency));
create table public.wallet_transactions(id uuid primary key default gen_random_uuid(),user_id uuid not null references auth.users,wallet_id uuid not null,currency text not null,operation text not null,status text not null,amount numeric(18,2) not null check(amount>0),idempotency_key text not null,request_hash text not null,unique(user_id,idempotency_key),foreign key(wallet_id,currency) references public.wallets(id,currency));
