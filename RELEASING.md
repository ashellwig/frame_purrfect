# Releasing

A release is a git tag. Pushing `v0.1.0` runs
[`.github/workflows/release.yml`](.github/workflows/release.yml), which gates on
the same checks as every pull request, exports Linux / Windows / macOS, creates
the GitHub release with the zips attached, and — once configured — pushes the
same builds to itch.io.

## 1. Point the game at production

There is nothing to flip in code. `backend/supabase_config.gd` has `TARGET := Target.AUTO`,
which means the editor talks to the local stack and **any exported build talks to
the hosted project**. The release workflow fails if `TARGET` is anything else.

What production actually needs is settings that live in the Supabase dashboard,
not the repo. `supabase/PRODUCTION.md` is the checklist; in order of how likely
each is to bite:

1. **Migrations** — done. `supabase migration list --remote` shows `0001` and
   `0002` on both sides. After any future migration: `supabase db push --remote`.
2. **Confirm-signup email template** — done. `supabase/templates/confirmation.html`
   is what makes production send a six-digit code instead of a link.
3. **SMTP** — done, through Brevo (`smtp-relay.brevo.com:587`). IONOS cannot do
   it: `no-reply@ashhellwig.com` there is a forward, with no password to log in
   with. Details in `supabase/PRODUCTION.md`.
4. **SPF / DKIM / DMARC** — done at IONOS for Brevo. Still worth one test sign-up
   to a Gmail address, checking *Show original* says `spf=pass dkim=pass
   dmarc=pass`.
5. **Sign-in settings** — confirm email on, OTP length 6, min password 8 (table
   in PRODUCTION.md).
6. **URL configuration** — Site URL `https://ashhellwig.com`; Redirect URLs must
   include **both** `http://127.0.0.1:*` and `http://127.0.0.1:*/**`. Missing
   the second makes Google sign-in time out silently after three minutes.
7. **Google** — OAuth client of type *Web application*, redirect URI
   `https://lssqjsrxvmqdbdhqgqfg.supabase.co/auth/v1/callback`, paste ID and
   secret into Supabase, enable *Allow manual linking*, and **Publish app** on
   the consent screen (in Testing, only listed test users can sign in).

Then one manual pass against production, because CI cannot do it:

1. Temporarily set `const TARGET := Target.CLOUD` in `backend/supabase_config.gd`.
2. Run the game, sign up with an address you can read, type the code, confirm
   the menu shows `[verified]`.
3. Submit a run and check it on the global board; try Google sign-in.
4. **Set it back to `Target.AUTO` before tagging.**

## 2. One-time GitHub / itch setup

On itch.io:

1. Create the project: Dashboard → Create new project. Kind: *Downloadable*.
   Genre: Platformer. Pick the URL slug now — it goes in the variable below.
2. Paste `itch/description.md` into the description. Upload
   `itch/screenshots/*.png` in the numbered order (they are the same 1920×1080
   shots the website uses). **itch has no API for either**, so butler cannot do
   this part; it only uploads builds.
3. You also need a cover image (itch recommends 630×500). There is none in the
   repo yet.
4. Account → Settings → API keys → *Generate new API key*.

On GitHub (Settings → Secrets and variables → Actions):

| Kind | Name | Value |
| --- | --- | --- |
| Secret | `BUTLER_API_KEY` | the itch key from step 4 |
| Variable | `ITCH_TARGET` | `your-itch-username/your-game-slug` |

Until `ITCH_TARGET` exists the itch job is skipped, so the GitHub release works
on its own first.

Optional: Settings → Environments → create `itch`, require yourself as a
reviewer, and add `environment: itch` to the job, so a stray tag cannot publish
without a click.

## 3. Cut a release

```bash
git switch main && git pull
# TARGET must be Target.AUTO here
git tag -a v0.1.0 -m "First playable build"
git push origin v0.1.0
```

Watch it with `gh run watch`. A tag with a hyphen (`v0.2.0-rc1`) is published as
a pre-release. The itch builds land on channels `linux`, `windows` and `osx`;
itch picks the platform from those names.

If the run fails, fix forward and tag the next patch version. Deleting and
re-pushing a tag after a release exists leaves the release pointing at stale
assets.

## Known rough edges

- **Unsigned.** Windows SmartScreen will warn; the macOS build is not
  notarised, so Gatekeeper wants right-click → Open (or
  `xattr -dr com.apple.quarantine Frame\ Purrfect.app`). The description
  already tells players. Signing needs an Apple Developer account and a
  Windows certificate; neither is wired up.
- **Not run end-to-end.** The workflow was written but not executed. The first
  tag is the test; use `v0.0.1-rc1` for it so it is a pre-release.
- `itch/` carries a `.gdignore` so Godot does not import the screenshots or
  pack them into the game.
