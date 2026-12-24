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

1. **Migrations** — `supabase migration list --remote` must show every file in
   `supabase/migrations/` on both sides. After any new migration:
   `supabase db push --remote`, or paste the file into the dashboard's SQL
   editor. **`0005_time_floors.sql` is required for any build from v1.1.1 on** —
   it lowers the per-level floors, which were guesses tight enough to reject a
   real run (level three in 6.101 s against a floor of 8), and makes the
   total-versus-splits check one-sided now that the run clock counts deaths.
   Without it, a finished run is refused.
   **`0004_delete_account.sql` is required before submitting any build
   with the Delete Account button**, or the button calls a function that is not
   there. **`0003_collectible_total.sql` was required for v1.1.0** — without it
   the server still expects 11 pickups, rejects every finished run with *"a
   complete run collects 11 fish, got 18"*, and the global board silently
   receives nothing. Nothing in CI can catch this: the game and the database are
   deployed separately, and only the database knows which version of
   `submit_run()` is live.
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

## 4. iOS, separately

The tag does **not** build iOS — `release.yml` runs on Linux runners and an iOS
archive needs a Mac with Xcode and the signing identity. Do it by hand after the
tag, in this order:

1. Bump `application/short_version` and `application/version` on the **iOS**
   preset in `export_presets.cfg`. `short_version` is what the App Store shows
   (`1.1.0`); `version` is the build number and must be **higher than every
   build already uploaded for that version** — App Store Connect refuses a
   repeat. 1.0.0 was uploaded as build `1.0.0`, so v1.1.0 starts at `2`.
2. Export. Either Godot → Export → iOS → *Export Project Only*, or from a
   terminal, which is the same thing without the dialog:

   ```bash
   /Applications/Godot.app/Contents/MacOS/Godot --headless --path . \
     --export-release "iOS" "build/ios/Frame Purrfect.xcodeproj"
   ```

3. **Run the post-export fixes.** Godot regenerates all of `build/ios/` on every
   export, so these cannot be committed — the files they edit are generated and
   gitignored.

   ```bash
   python3 -I tools/fix_ios_export.py
   ```

   It removes the two `CODE_SIGN_IDENTITY = "Apple Distribution"` lines Godot
   writes back into the Release configuration (they contradict the automatic
   signing the target is set to, and Xcode refuses to archive with a signing
   conflict), drops the three empty `NS*UsageDescription` keys (the game uses no
   camera, microphone or photo library, so there is no honest purpose string to
   put in them, and an empty one is an App Review rejection), then checks every
   icon size, the launch screen and the version the build will carry. It is
   idempotent and exits non-zero if anything is missing, so it can gate the
   archive.

4. Archive and upload. Xcode → *Any iOS Device (arm64)* → Product → Archive →
   Distribute App → App Store Connect, or from a terminal:

   ```bash
   xcodebuild archive -project "build/ios/Frame Purrfect.xcodeproj" -scheme "Frame Purrfect" -configuration Release -destination "generic/platform=iOS" -archivePath "$HOME/Library/Developer/Xcode/Archives/$(date +%F)/Frame Purrfect.xcarchive" -allowProvisioningUpdates
   ```

   then `xcodebuild -exportArchive` with an options plist of `method:
   app-store-connect` and `destination: upload`. The archive signs with a
   development identity and is re-signed for distribution on the way out; that
   is normal for automatic signing, and App Store Connect accepting the upload
   is the proof it worked.
5. Processing takes anywhere from fifteen minutes to a couple of hours, then the
   build appears under TestFlight and asks the export-compliance question. The
   game talks to Supabase over HTTPS and nothing else, so the standard "uses
   only exempt encryption" answer applies.

## 5. App Store Connect: privacy

Two separate things, and they have to agree with each other and with
[`PRIVACY.md`](PRIVACY.md).

**The privacy manifest** ships inside the build and is set in the iOS export
preset. It is already correct: four data types, each `Linked` to the user, each
`App Functionality` only, tracking off. `collection_purposes` is a bitmask and
`App Functionality` is **2** — established by exporting once with every bit set
and reading the order back out of `build/ios/PrivacyInfo.xcprivacy`, not by
guessing. If a data type is ever added, verify the same way.

**The App Privacy questionnaire** lives in App Store Connect under your app →
*App Privacy* and is what shows on the product page. It is not generated from
the manifest; you answer it by hand. The answers that match what the game
actually does:

| Apple's data type | Collected | Linked to identity | Used for tracking | Purpose |
| --- | --- | --- | --- | --- |
| Contact Info → **Email Address** | Yes | Yes | No | App Functionality |
| Identifiers → **User ID** | Yes | Yes | No | App Functionality |
| User Content → **Gameplay Content** | Yes | Yes | No | App Functionality |
| User Content → **Other User Content** | Yes | Yes | No | App Functionality |

Everything else is **not collected**: no name, phone number, address, payment or
financial info, location, contacts, search or browsing history, usage data,
diagnostics, crash data, performance data, sensitive info, health or fitness.
The game has no analytics, no advertising and no third-party SDK beyond the
engine itself; the only host it ever talks to is the Supabase project.

Two notes on the answers above:

- **Display name is declared under User ID, not Name.** Apple's *Name* means a
  real first or last name. The leaderboard name is a 12-character handle the
  player invents, which is an account identifier. Declaring *Name* as well would
  be over-declaring, which misleads in the other direction.
- **Password is not a data type.** Apple's questionnaire has no entry for it;
  authentication credentials are covered by the account itself.

### In-app account deletion

App Review guideline 5.1.1(v) requires that an app which lets you create an
account also lets you start deleting it from inside the app; an email address in
the policy is not sufficient on its own. Profile → **Delete Account** does it,
confirming once before it acts, and
[`0004_delete_account.sql`](supabase/migrations/0004_delete_account.sql) is the
server side.

**That migration has to be on production before a build carrying the button is
submitted.** Without it the button calls a function that does not exist and
fails, which is worse at review than not having the button — the reviewer will
try it.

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
