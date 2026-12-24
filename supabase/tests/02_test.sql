\set ON_ERROR_STOP off
\pset pager off

-- Two players to rank against each other.
insert into auth.users (id) values
  ('11111111-1111-1111-1111-111111111111'),
  ('22222222-2222-2222-2222-222222222222'),
  -- Used only by the floor and total/splits checks, so the runs they store
  -- cannot change anyone else's personal best or rank.
  ('33333333-3333-3333-3333-333333333333');

create function assert_raises(p_sql text, p_label text) returns void
language plpgsql as $$
begin
  execute p_sql;
  raise notice 'FAIL  % -- expected a rejection, got none', p_label;
exception when others then
  raise notice 'pass  % -- rejected: %', p_label, sqlerrm;
end $$;

create function assert_eq(p_got anyelement, p_want anyelement, p_label text)
returns void language plpgsql as $$
begin
  if p_got is not distinct from p_want then
    raise notice 'pass  % -- %', p_label, p_got;
  else
    raise notice 'FAIL  % -- got %, wanted %', p_label, p_got, p_want;
  end if;
end $$;

-- ---------------------------------------------------------------- not signed in
select set_config('test.uid', '', false);
select assert_raises(
  $$select public.submit_run('Nobody', 131.75, array[30.5,33.25,33.0,20.0,15.0]::real[], public.run_collectible_total())$$,
  'submit with no session');

-- ---------------------------------------------------------------- happy path
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);
select assert_eq(
  public.submit_run('Mittens', 131.75, array[30.5,33.25,33.0,20.0,15.0]::real[], public.run_collectible_total()),
  1, 'first valid run ranks 1');

-- ---------------------------------------------------------------- validation
select set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);

select assert_raises(
  $$select public.submit_run('Cheat', 10.0, array[30.5,33.25,33.0,20.0,15.0]::real[], public.run_collectible_total())$$,
  'total below the sum of the splits');

select assert_raises(
  $$select public.submit_run('Cheat', 131.75, array[30.5,33.25,33.0,20.0,15.0]::real[], 3)$$,
  'incomplete pickup count');

-- The count a full playthrough reports. Keep in step with
-- RunState.RUN_COLLECTIBLES, which tests/collectible_count.gd checks against
-- the pickups actually placed in the levels. A mismatch here is what rejected
-- every real run until 0003.
select assert_eq(public.run_collectible_total(), 18, 'pickups in a complete run');

-- 1.0s on level one, whose floor is 3.0 and whose physical minimum is 4.00s.
select assert_raises(
  $$select public.submit_run('Cheat', 50.0, array[1.0,1.0,1.0,1.0,46.0]::real[], public.run_collectible_total())$$,
  'split below the plausibility floor');

-- The floors derived in 0005 from the levels' own geometry. tests/time_floors.gd
-- recomputes the bounds and fails if any of these creeps too close to one.
select assert_eq(public.level_time_floors(),
  array[3.0, 2.5, 4.0, 1.5, 5.0]::real[], 'derived per-level floors');

-- The floors and the one-sided total check are exercised on their own player,
-- so storing these runs cannot disturb the ranking narrative below.
select set_config('test.uid', '33333333-3333-3333-3333-333333333333', false);

-- The run that was actually rejected in production: level three in 6.101s
-- against the old floor of 8. It has to pass now, and the total is well above
-- the splits because the clock counts the deaths.
select assert_eq(
  public.submit_run('Real', 40.0, array[5.0,4.0,6.101,3.0,6.0]::real[],
                    public.run_collectible_total()) > 0,
  true, 'the real 6.101s level three is accepted');

select assert_eq(
  (select total_time from public.runs
   where user_id = '33333333-3333-3333-3333-333333333333'),
  40.0::real, 'and the whole-run total is what got stored, not the split sum');

delete from public.runs where user_id = '33333333-3333-3333-3333-333333333333';
select assert_eq((select count(*)::int from public.runs
  where user_id = '33333333-3333-3333-3333-333333333333'), 0,
  'the floor-check run is cleared so it cannot shift anyone else''s rank');

-- Back to player 2 for the ranking checks.
select set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);

select assert_raises(
  $$select public.submit_run('Cheat', 60.0, array[30.0,30.0]::real[], public.run_collectible_total())$$,
  'wrong number of levels');

-- ---------------------------------------------------------------- ranking
select assert_eq(
  public.submit_run('Whiskers', 211.0, array[70.0,71.0,30.0,20.0,20.0]::real[], public.run_collectible_total()),
  2, 'slower run ranks 2');

select assert_eq(public.my_rank(), 2, 'my_rank agrees');

-- ---------------------------------------------------------------- name hygiene
select assert_eq(
  (select display_name from public.runs
   where user_id = '22222222-2222-2222-2222-222222222222'),
  'Whiskers', 'name stored verbatim');

-- ---------------------------------------------------------------- rate limit
select assert_raises(
  $$select public.submit_run('Whiskers', 120.0, array[30.0,30.0,20.0,20.0,20.0]::real[], public.run_collectible_total())$$,
  'second submit inside the 10s window');

-- Pretend the window has passed, then improve the time.
update public.runs set last_submit_at = now() - interval '1 hour'
  where user_id = '22222222-2222-2222-2222-222222222222';
select assert_eq(
  public.submit_run('Whiskers', 120.0, array[30.0,30.0,20.0,20.0,20.0]::real[], public.run_collectible_total()),
  1, 'improved run takes rank 1');

-- A slower run must not overwrite the stored best.
update public.runs set last_submit_at = now() - interval '1 hour'
  where user_id = '22222222-2222-2222-2222-222222222222';
select public.submit_run('Whiskers', 300.0, array[60.0,60.0,60.0,60.0,60.0]::real[], public.run_collectible_total());
select assert_eq(
  (select total_time from public.runs
   where user_id = '22222222-2222-2222-2222-222222222222'),
  120.0::real, 'personal best survives a slower submit');

-- ---------------------------------------------------------------- client cannot write
set role authenticated;
select set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);

select assert_raises(
  $$insert into public.runs (user_id, display_name, total_time, splits, collectibles)
    values ('22222222-2222-2222-2222-222222222222','Hax',0.1,array[0.1,0.1,0.1,0.1,0.1]::real[],11)$$,
  'direct INSERT as a signed-in client');

select assert_raises(
  $$update public.runs set total_time = 0.1$$,
  'direct UPDATE as a signed-in client');

select assert_raises($$delete from public.runs$$, 'direct DELETE as a signed-in client');

select assert_eq((select count(*)::int from public.runs), 2, 'client can still read the board');

reset role;

-- The too-slow submit above stored nothing, but must still have moved the
-- clock -- otherwise the rate limit is dodgeable by submitting junk forever.
select set_config('test.uid', '22222222-2222-2222-2222-222222222222', false);
select assert_raises(
  $$select public.submit_run('Whiskers', 110.0, array[30.0,30.0,20.0,15.0,15.0]::real[], public.run_collectible_total())$$,
  'clock advances even after a too-slow submit');

-- ================================================================= profiles
reset role;

-- The trigger should have created a row for each user made earlier.
select assert_eq((select count(*)::int from public.profiles), 3,
  'every account got a profile row');

select assert_eq(
  (select coat from public.profiles
   where user_id = '11111111-1111-1111-1111-111111111111'),
  'orange_tabby', 'default coat');

-- Shape is enforced by the database, not just the client.
select assert_raises(
  $$update public.profiles set bio = repeat('x', 281)
    where user_id = '11111111-1111-1111-1111-111111111111'$$,
  'bio longer than 280 characters');

select assert_raises(
  $$update public.profiles set coat = 'sphynx'
    where user_id = '11111111-1111-1111-1111-111111111111'$$,
  'unknown coat');

-- A signed-in player edits their own row and sees only their own.
set role authenticated;
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);

update public.profiles set bio = 'Falls off things professionally.', coat = 'tortoiseshell'
  where user_id = '11111111-1111-1111-1111-111111111111';
select assert_eq(
  (select bio from public.profiles),
  'Falls off things professionally.', 'own bio saved');
select assert_eq((select count(*)::int from public.profiles), 1,
  'only own profile is visible');

-- The RLS anchor must not be movable.
update public.profiles set user_id = '22222222-2222-2222-2222-222222222222'
  where user_id = '11111111-1111-1111-1111-111111111111';
reset role;
select assert_eq(
  (select count(*)::int from public.profiles
   where user_id = '11111111-1111-1111-1111-111111111111'),
  1, 'profile could not be moved to another account');

-- ============================================================ account deletion
reset role;

-- Nobody signed in has nothing to delete, and must be told rather than ignored.
select set_config('test.uid', '', false);
select assert_raises($$select public.delete_account()$$,
  'delete_account with no session');

-- Player 1 goes. Player 2, and player 2's run, must survive it: the function
-- takes no arguments precisely so one player cannot reach another's account.
select set_config('test.uid', '11111111-1111-1111-1111-111111111111', false);
select public.delete_account();

select assert_eq((select count(*)::int from auth.users
  where id = '11111111-1111-1111-1111-111111111111'), 0, 'the account is gone');
select assert_eq((select count(*)::int from public.profiles
  where user_id = '11111111-1111-1111-1111-111111111111'), 0,
  'the profile cascaded away');
select assert_eq((select count(*)::int from public.runs
  where user_id = '11111111-1111-1111-1111-111111111111'), 0,
  'the leaderboard entry cascaded away');

select assert_eq((select count(*)::int from auth.users
  where id = '22222222-2222-2222-2222-222222222222'), 1,
  'the other player is untouched');
select assert_eq((select count(*)::int from public.runs
  where user_id = '22222222-2222-2222-2222-222222222222'), 1,
  'and still holds their run');

-- Deleting again is harmless. DELETE of nothing is not an error, and the client
-- has a real case for calling twice: if the reply to the first call is lost, it
-- cannot tell a success from a failure, and a retry must not fail loudly over
-- an account that is already gone.
select public.delete_account();
select assert_eq((select count(*)::int from auth.users
  where id = '11111111-1111-1111-1111-111111111111'), 0,
  'deleting an account that is already gone is a no-op');
