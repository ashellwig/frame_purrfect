-- Let a player delete their own account from inside the game.
--
-- Run this in the Supabase SQL editor against production, the same way 0001 to
-- 0003 were run.
--
-- Required, not a nicety: App Store Review guideline 5.1.1(v) says an app that
-- lets you create an account must let you start deleting it from inside the
-- app. An email address in the privacy policy does not satisfy it. Without this
-- the game is rejected at review, so it blocks external TestFlight and any
-- paid release.
--
-- It is also the honest counterpart to PRIVACY.md: the policy says the account
-- is kept until you ask for it to go, and this is what makes asking work.

-- Delete the calling player's account and everything hanging off it.
--
-- `auth.users` is the root: `runs.user_id` and `profiles.user_id` both reference
-- it `on delete cascade`, so removing the row takes the leaderboard entry and
-- the profile with it. Nothing else in this schema references a user.
--
-- Three things make this safe to expose:
--
--   * It takes no arguments. The row deleted is `auth.uid()` and nothing else,
--     so a caller cannot name someone else's account -- which is why this is a
--     function and not a DELETE policy on auth.users.
--   * `security definer` is unavoidable: `auth.users` belongs to the auth
--     schema and `authenticated` has no rights there, by design.
--   * `search_path = ''` for the same reason every other function here sets it:
--     a definer function that resolves unqualified names through the caller's
--     search_path can be tricked into running someone else's `users` table.
--
-- Returns nothing. A caller that is not signed in is an error rather than a
-- silent no-op, so the game can say why instead of claiming success.
create or replace function public.delete_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;

  -- The cascades do the rest. Deleting from the child tables first would be
  -- redundant, and doing it in the wrong order would leave orphans if this
  -- statement failed halfway -- it is one statement precisely so it cannot.
  delete from auth.users where id = v_user;
end;
$$;

-- `security definer` means the grant is the whole access check. anon must not
-- reach it: an unauthenticated caller has no account to delete, and letting one
-- in would spend database time proving it.
revoke all on function public.delete_account() from public, anon;
grant execute on function public.delete_account() to authenticated;
