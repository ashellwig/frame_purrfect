-- Fix the collectible count a complete run is allowed to report.
--
-- Run this in the Supabase SQL editor against production, the same way 0001 and
-- 0002 were run.
--
-- 0001 hard-coded `p_collectibles <> 11` and called it "11 fish". That was true
-- of the levels as they were drawn then. The levels were later widened to fill
-- the 960x540 viewport and gained pickups on the way, so a real playthrough now
-- reports 18 -- three levels of fish (3 + 4 + 4) and two of hearts (3 + 4).
-- Every finished run was therefore rejected by the one validation that was
-- meant to catch forged payloads, with "a complete run collects 11 fish, got
-- 18" shown to the player as the reason their run only saved locally.
--
-- Two changes guard against a repeat:
--
--   * The number lives in `run_collectible_total()` rather than inline in
--     `submit_run()`, so it is one edit and greppable.
--   * `tests/collectible_count.gd` in the game counts the pickups actually
--     placed in the five levels and fails if the total drifts from
--     `RunState.RUN_COLLECTIBLES`. Keep that constant and this function equal:
--     they are the same fact stated on both sides of the network, and nothing
--     but a test can tie them together.

-- How many pickups a complete playthrough collects. A level cannot be finished
-- without every pickup in it, so for a full run this is a constant and any
-- other value is a forged payload.
create or replace function public.run_collectible_total()
returns integer language sql immutable set search_path = '' as $$
  select 18;
$$;

-- Readable by the same roles that may call submit_run(), so a client can tell
-- the difference between "you are out of date" and "your run was rejected".
revoke all on function public.run_collectible_total() from public, anon;
grant execute on function public.run_collectible_total() to authenticated;


-- Unchanged from 0001 apart from the collectible check below. Repeated in full
-- because `create or replace function` has no way to patch one statement.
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
  v_want   integer := public.run_collectible_total();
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

  -- A level cannot be finished without every pickup in it, so the collectible
  -- count for a complete run is a constant. "Pickup", not "fish": two of the
  -- five levels collect hearts, and the old wording sent players looking for a
  -- bug in the levels rather than in this number.
  if p_collectibles <> v_want then
    raise exception 'a complete run collects % pickups, got %', v_want, p_collectibles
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

revoke all on function public.submit_run(text, real, real[], integer) from public, anon;
grant execute on function public.submit_run(text, real, real[], integer) to authenticated;
