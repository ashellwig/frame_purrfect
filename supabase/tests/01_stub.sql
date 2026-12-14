-- Minimal stand-ins for what Supabase provides, so the migration can be
-- exercised on a stock Postgres.
create role anon;
create role authenticated;
create schema auth;
create table auth.users (id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('test.uid', true), '')::uuid;
$$;
grant usage on schema public to anon, authenticated;
