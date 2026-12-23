-- Global leaderboard for Frame Purrfect.
--
-- Run this in the Supabase SQL editor, or with `supabase db push` if you wire
-- up the CLI later.
--
-- NOTE: `submit_run()` here is superseded by 0003_collectible_total.sql, which
-- replaces it to fix the hard-coded pickup count below. Run 0003 after this
-- one; this file is kept as written so the history reads straight.
--
-- The design rule: the client NEVER writes to `runs`. A Godot .pck unpacks
-- trivially and the anon key ships inside the binary, so anything the client is
-- allowed to do, a cheater is allowed to do. RLS grants SELECT only, and the
-- single INSERT path is `submit_run()`, which runs as the definer and validates
-- the run before it will touch the table.

-- One row per player: their personal best. A speedrun board wants a ranking of
-- people, not twenty entries from whoever played the most.
create table if not exists public.runs (
  user_id      uuid primary key references auth.users on delete cascade,
  display_name text        not null,
  total_time   real        not null,
  splits       real[]      not null,
  collectibles integer     not null,
  created_at   timestamptz not null default now(),
  -- When the stored best was set, versus when this player last submitted
  -- anything at all. They differ, and the rate limit needs the second one --
  -- see the note on last_submit_at in submit_run().
  best_set_at    timestamptz not null default now(),
  last_submit_at timestamptz not null default now()
);

create index if not exists runs_total_time_idx on public.runs (total_time);

alter table public.runs enable row level security;

-- Signed-in players may read the whole board. Nobody may write it directly:
-- with RLS on and no INSERT/UPDATE/DELETE policy, those are denied by default.
drop policy if exists "board is readable by signed-in players" on public.runs;
create policy "board is readable by signed-in players"
  on public.runs for select to authenticated using (true);

-- RLS is only half of it: PostgREST also needs a table-level grant, and this
-- project was created with "Grant API access to new tables automatically"
-- switched off, so nothing is handed out implicitly. SELECT only, and only to
-- signed-in players -- the write path stays submit_run() alone.
revoke all on table public.runs from public, anon, authenticated;
grant select on table public.runs to authenticated;


-- Fastest time that is physically possible per level, in play order.
--
-- These are placeholders. Derive the real numbers from the movement envelope
-- measured in tools/build_levels.py -- a level's floor is roughly the straight
-- line through it at run speed, so anything under that is a tampered client,
-- not a good player. Set them LOW to start: a floor that is too generous only
-- misses cheaters, while one that is too tight rejects legitimate world
-- records and you will not hear about it.
create or replace function public.level_time_floors()
returns real[] language sql immutable set search_path = '' as $$
  select array[4.0, 5.0, 8.0, 9.0, 9.0]::real[];
$$;


-- Record a finished run, keeping it only if it beats the player's own best.
-- Returns the 1-based rank of the run that is now stored for this player.
create or replace function public.submit_run(
  p_name         text,
  p_total        real,
  p_splits       real[],
  p_collectibles integer
) returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user   uuid := auth.uid();
  v_sum    real;
  v_floors real[] := public.level_time_floors();
  v_name   text;
  v_best   real;
  v_last   timestamptz;
begin
  if v_user is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;

  -- Rate limit before doing any work: one submission per ten seconds is far
  -- more than finishing a five-level run could ever need.
  select last_submit_at into v_last from public.runs where user_id = v_user;
  if v_last is not null and v_last > now() - interval '10 seconds' then
    raise exception 'submitting too fast' using errcode = '53400';
  end if;

  if p_splits is null or array_length(p_splits, 1) is distinct from array_length(v_floors, 1) then
    raise exception 'expected % splits, got %',
      array_length(v_floors, 1), coalesce(array_length(p_splits, 1), 0)
      using errcode = '22023';
  end if;

  -- The client sends both the total and the splits, so they must agree. A
  -- tampered total is the laziest possible cheat and this is what catches it.
  select coalesce(sum(s), 0) into v_sum from unnest(p_splits) as s;
  if abs(v_sum - p_total) > 0.05 then
    raise exception 'splits sum to % but total claims %', v_sum, p_total
      using errcode = '22023';
  end if;

  -- Per-level plausibility.
  for i in 1 .. array_length(p_splits, 1) loop
    if p_splits[i] < v_floors[i] then
      raise exception 'level % time % is below the floor of %',
        i, p_splits[i], v_floors[i] using errcode = '22023';
    end if;
  end loop;

  -- A level cannot be finished without every fish in it, so the collectible
  -- count for a complete run is a constant. Anything else is a forged payload.
  if p_collectibles <> 11 then
    raise exception 'a complete run collects 11 fish, got %', p_collectibles
      using errcode = '22023';
  end if;

  v_name := nullif(btrim(coalesce(p_name, '')), '');
  if v_name is null then
    v_name := 'Anonymous';
  end if;
  -- Mirrors Leaderboard.sanitize_name() in the game: strip control characters
  -- so a crafted name cannot break the board layout, then clamp the length.
  v_name := left(regexp_replace(v_name, '[[:cntrl:]]', '', 'g'), 12);

  insert into public.runs as r
    (user_id, display_name, total_time, splits, collectibles)
  values
    (v_user, v_name, p_total, p_splits, p_collectibles)
  on conflict (user_id) do update
    set display_name = case when excluded.total_time < r.total_time
                            then excluded.display_name else r.display_name end,
        total_time   = least(r.total_time, excluded.total_time),
        splits       = case when excluded.total_time < r.total_time
                            then excluded.splits else r.splits end,
        collectibles = case when excluded.total_time < r.total_time
                            then excluded.collectibles else r.collectibles end,
        best_set_at  = case when excluded.total_time < r.total_time
                            then now() else r.best_set_at end,
        -- Deliberately NOT conditional. A `where excluded.total_time <
        -- r.total_time` on the whole UPDATE reads more neatly, but then a
        -- submission too slow to store touches no row, the clock never moves,
        -- and the rate limit above can be dodged forever by submitting runs
        -- that are bad on purpose. This advances on every accepted call.
        last_submit_at = now();

  -- The row may be the one just inserted, the one just updated, or an older
  -- and faster run that the WHERE above refused to overwrite. Rank whichever
  -- it is, so the screen never claims a rank the board does not actually show.
  select total_time into v_best from public.runs where user_id = v_user;

  return (select count(*) + 1 from public.runs where total_time < v_best);
end;
$$;

-- `security definer` means the grant is the whole access check: anon must not
-- reach it, or unauthenticated clients could spend database time on validation.
revoke all on function public.submit_run(text, real, real[], integer) from public, anon;
grant execute on function public.submit_run(text, real, real[], integer) to authenticated;


-- Where a player sits on the board right now, without downloading all of it.
create or replace function public.my_rank()
returns integer language sql stable security definer set search_path = '' as $$
  select case
    when not exists (select 1 from public.runs where user_id = auth.uid()) then null
    else (
      select count(*)::integer + 1 from public.runs
      where total_time < (select total_time from public.runs where user_id = auth.uid())
    )
  end;
$$;

revoke all on function public.my_rank() from public, anon;
grant execute on function public.my_rank() to authenticated;
