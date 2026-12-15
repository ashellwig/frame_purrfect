-- Player profiles: the bits of an account that are about the person rather
-- than a run.
--
-- Note the different trust model from `runs`. A score is competitive, so the
-- client is never allowed to write it and everything goes through submit_run().
-- A bio and a coat choice are self-description with nothing to gain by lying,
-- so direct writes are fine -- scoped by RLS to the player's own row, with the
-- shape enforced by CHECK constraints rather than a function. Wrapping these in
-- a security definer function would be ceremony protecting nothing.

create table if not exists public.profiles (
  user_id    uuid primary key references auth.users on delete cascade,
  bio        text        not null default '',
  coat       text        not null default 'orange_tabby',
  updated_at timestamptz not null default now(),

  -- Long enough to say something, short enough to render. The client clamps
  -- too, but only this is binding.
  constraint profiles_bio_length check (char_length(bio) <= 280),
  -- Keep in step with Settings.COATS in the game and tools/coats.py.
  constraint profiles_coat_known check (coat in ('orange_tabby', 'tortoiseshell'))
);

alter table public.profiles enable row level security;

-- A player sees and edits their own profile and nobody else's. Bios are NOT
-- public: no screen shows another player's bio yet, and opening that up is a
-- policy change to make deliberately rather than by default.
drop policy if exists "own profile is readable" on public.profiles;
create policy "own profile is readable"
  on public.profiles for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "own profile is writable" on public.profiles;
create policy "own profile is writable"
  on public.profiles for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "own profile can be created" on public.profiles;
create policy "own profile can be created"
  on public.profiles for insert to authenticated
  with check (user_id = (select auth.uid()));

-- RLS is only half of it; PostgREST needs the table-level grant as well,
-- because this project has "grant API access to new tables" switched off.
revoke all on table public.profiles from public, anon, authenticated;
grant select, insert, update on table public.profiles to authenticated;


-- Give every new account a profile row, so the game never has to handle "this
-- player has no row yet" on top of everything else. `on conflict do nothing`
-- keeps the trigger harmless if a row somehow already exists.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (user_id) values (new.id) on conflict do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();


-- Accounts that predate this migration still need a row.
insert into public.profiles (user_id)
  select id from auth.users on conflict do nothing;


-- Keep updated_at honest without trusting the client to send it.
create or replace function public.touch_profile()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  -- user_id is the primary key and the RLS anchor; a client must not be able
  -- to move a profile onto someone else's account by sending a different one.
  new.user_id := old.user_id;
  return new;
end;
$$;

drop trigger if exists profiles_touch on public.profiles;
create trigger profiles_touch
  before update on public.profiles
  for each row execute function public.touch_profile();
