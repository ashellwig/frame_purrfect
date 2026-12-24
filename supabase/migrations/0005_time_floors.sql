-- Stop the leaderboard rejecting real runs.
--
-- Run this in the Supabase SQL editor against production, the same way 0001 to
-- 0004 were run.
--
-- Two separate reasons a genuine playthrough was refused.
--
-- 1. THE FLOORS WERE GUESSES. 0001 set `level_time_floors()` to
--    [4, 5, 8, 9, 9] and its own comment admitted they were placeholders, said
--    to derive the real numbers from the movement envelope, and warned to set
--    them LOW because "one that is too tight rejects legitimate world records
--    and you will not hear about it". That is exactly what happened: a real run
--    finished level three in 6.101 s against a floor of 8, and the server threw
--    the whole thing away with "level 3 time 6.101 is below the floor of 8".
--
--    The floors below are derived instead of guessed. A level cannot be
--    finished without touching every pickup, so the cat must reach both the
--    leftmost and the rightmost thing it has to visit, and its horizontal
--    travel is at least the span between them. `_handle_acceleration()` moves
--    velocity.x toward `speed` with `move_toward`, which cannot overshoot, so
--    200 px/s is a hard cap. span / 200 is therefore a true lower bound:
--
--      level one    800 px -> 4.00 s      floor 3.0
--      level two    710 px -> 3.55 s      floor 2.5
--      level three 1120 px -> 5.60 s      floor 4.0
--      level four   512 px -> 2.56 s      floor 1.5
--      level five  1280 px -> 6.40 s      floor 5.0
--
--    Each floor sits at or below 80% of its bound, which leaves room for the
--    bound modelling horizontal travel only. `tests/time_floors.gd` recomputes
--    all of this from the level scenes and fails if a floor creeps above that
--    share -- it caught two of these numbers while they were being chosen.
--
--    A floor that is too low only misses a cheater. One that is too high
--    deletes real runs and says nothing, which is the failure that already
--    happened once.
--
-- 2. THE TOTAL IS NO LONGER THE SUM OF THE SPLITS. The game's clock now counts
--    the whole run including deaths and retries, because a clock that fell
--    backwards when a checkpoint bounce discarded three splits was telling the
--    player something untrue. The splits are still the attempts that worked, so
--    they sum to *less* than the total by whatever the deaths cost.
--
--    `abs(v_sum - p_total) > 0.05` rejected every such run. The check becomes
--    one-sided: the splits may not exceed the total, because the total contains
--    them, but the total may exceed the splits freely. That still catches the
--    cheat the original was written for -- understating the total to rank
--    higher -- since a smaller total than the splits is what that produces.
--    Overstating the total is not worth catching: it only ranks you worse.

-- Fastest time physically possible per level, in play order. See the
-- derivation above; keep in step with FLOORS in tests/time_floors.gd.
create or replace function public.level_time_floors()
returns real[] language sql immutable set search_path = '' as $$
  select array[3.0, 2.5, 4.0, 1.5, 5.0]::real[];
$$;


-- Unchanged from 0004 apart from the total/splits check. Repeated in full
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

  -- The splits are the levels you finished; the total is the whole run,
  -- deaths included. So the total is at least the sum, and a total BELOW the
  -- sum is the forgery -- that is the lazy cheat this is here to catch.
  select coalesce(sum(s), 0) into v_sum from unnest(p_splits) as s;
  if v_sum > p_total + 0.05 then
    raise exception 'splits sum to % but the run claims only %', v_sum, p_total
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
  -- count for a complete run is a constant.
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
