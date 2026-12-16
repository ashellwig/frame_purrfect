# Production auth settings

**Why this file exists:** `supabase/config.jsonc` configures the **local** stack
only. Supabase's branching docs are explicit that on a production deploy "all
other configurations, including API, Auth, and seed files, are ignored by
default" — only migrations, Edge Functions and storage buckets are applied. So
every setting below has to be entered by hand in the dashboard, and this file is
the only record of what it should say. If you change one in the dashboard,
change it here in the same commit.

Project: `frame_purrfect` (`lssqjsrxvmqdbdhqgqfg`), branch `main` / production.

## Mail (Authentication → Emails → SMTP)

The built-in Supabase sender is rate-limited hard enough to be unusable for real
players — check Authentication → Rate Limits for the current figure. Configuring
custom SMTP is what lifts it, which is the main reason this matters.

| Field | Value |
| --- | --- |
| Sender email address | `no-reply@ashhellwig.com` |
| Sender name | `Ash Hellwig` |
| Host | `smtp-relay.brevo.com` |
| Port | `587` |
| Username | the SMTP **login** from Brevo (SMTP & API → SMTP), shaped like `xxxx@smtp-brevo.com` — not the account email |
| Password | a Brevo **SMTP key** generated on that same page — not the account password, and not an `xkeysib-` API key |

### Why Brevo and not IONOS

`no-reply@ashhellwig.com` on IONOS is a **forward** (to the maintainer's Gmail),
not a mailbox. A forward has no password, so `smtp.ionos.com` cannot
authenticate it. Brevo sends on the domain's behalf instead; the IONOS forward
stays, so replies and Brevo's sender-confirmation mail still reach a real inbox.

Symptom if the credentials are wrong: sign-up appears to succeed (the account is
created) but no code ever arrives, because the send fails after the API has
already responded. Authentication → Audit Logs is where that shows up, and
Brevo's transactional logs show whether it got that far.

### Deliverability

A brand-new domain sending transactional mail lands in spam by default. The DNS
records at IONOS (Domains & SSL → `ashhellwig.com` → DNS) that make Brevo's mail
authenticate:

- **Brevo verification** — a `brevo-code:` TXT record at `@`.
- **DKIM** — CNAMEs `brevo1._domainkey` and `brevo2._domainkey`, pointing at
  `b1.` / `b2.ashhellwig-com.dkim.brevo.com`.
- **DMARC** — a TXT record at `_dmarc`, currently `p=none` (report only, never
  rejects) with Brevo's reporting address. Tighten only after reading some
  reports.
- **SPF** — the existing root record only authorises IONOS
  (`include:_spf-us.ionos.com`). Brevo did not ask for an include, and DKIM
  alignment is what makes DMARC pass. There can only ever be one SPF record per
  domain, so if Brevo ever asks for one, merge it into that record.

Brevo's Senders page should show the `no-reply@ashhellwig.com` sender as
Verified with DKIM and DMARC ticked. The other sender (a Gmail address) is
flagged as a freemail domain and should not be used for sending.

Send a test to a Gmail address and read the raw headers: `spf=pass`,
`dkim=pass`, `dmarc=pass` is the thing to confirm. A verification code that
silently goes to spam is indistinguishable, from the player's side, from a
broken game.

The free plan has a daily send cap (about 300 a day when this was written —
check Brevo's pricing page), which is the real ceiling on daily sign-ups.

### Resend throttling

Local sets `auth.email.max_frequency` to `1s` so tests can sign up repeatedly.
Production keeps the real default (a minute), which means the in-game **Resend
Code** button will refuse for about that long after each send, surfacing the
server's own "you can only request this after N seconds". That is correct
behaviour, not a bug — just know that is what players will see if they press it
twice.

## Email template (Authentication → Emails → Templates → Confirm signup)

Paste the contents of `supabase/templates/confirmation.html`.

This is load-bearing, not cosmetic. The template uses `{{ .Token }}` rather than
`{{ .ConfirmationURL }}`, and that substitution is the *only* reason GoTrue
sends a six-digit code instead of a clickable link. The game has no web page to
land on, so a link would dead-end in a browser and the player could never
finish signing up. **If you leave the default template in place, production will
email links and the in-game code screen will have nothing to accept.**

**Never put `{{ .ConfirmationURL }}` anywhere in a template — not even in an
HTML comment or an explanatory note.** GoTrue substitutes every `{{ … }}` it
finds, comments included, and mail clients show the comment as plain text. A
comment explaining why the link was left out therefore ships a live,
clickable confirmation link in the email (this happened on the first
production test). Keep the explanation here, not in the template.

`supabase/templates/email_change.html` goes in the **Change email address**
template the same way: GoTrue uses a separate template for an address change
and its default still sends a link. With secure email change on, both the old
and new address receive a code and both must be entered.

## Sign-in settings (Authentication → Sign In / Providers → Email)

| Setting | Value | Matches `config.jsonc` |
| --- | --- | --- |
| Confirm email | **on** | `auth.email.enable_confirmations` |
| Minimum password length | `8` | `auth.minimum_password_length` |
| Password requirements | lower + upper + digits + symbols | `auth.password_requirements` |
| Email OTP length | `6` | `auth.email.otp_length` |
| Email OTP expiry | `3600` | `auth.email.otp_expiry` |

## URL configuration (Authentication → URL Configuration)

| Setting | Value |
| --- | --- |
| Site URL | `https://ashhellwig.com` |
| Redirect URLs | `https://ashhellwig.com`, `http://127.0.0.1:*`, `http://127.0.0.1:*/**`, `http://localhost:*`, `http://localhost:*/**` |

The loopback entries are for Google sign-in: a desktop game has no URL of its
own, so it binds a local port and has the provider redirect back to it
(RFC 8252). The port is chosen at runtime and the path is a random token per
attempt, so both need a glob.

**Both loopback forms are needed, and this is easy to get wrong.** Supabase
compiles each entry with `glob.MustCompile(uri, '.', '/')` — `/` is a separator,
so `*` stops at one. `http://127.0.0.1:*` therefore matches
`http://127.0.0.1:8123` but **not** `http://127.0.0.1:8123/aB3kQ...`, which is
what the game actually sends. Getting this wrong fails silently: GoTrue falls
back to the Site URL instead of refusing, so the browser lands on
ashhellwig.com, the game never sees a code, and the only symptom is the sign-in
timing out after three minutes.

## Google sign-in

Two halves that have to agree: a Google OAuth client, and Supabase holding its
credentials. Google never talks to the game — it redirects to **Supabase**,
which then redirects to the game's loopback port. That indirection is why the
URLs below look surprising.

### 1. Google Cloud console

1. <https://console.cloud.google.com/> → create a project (e.g. `frame-purrfect`).
2. **APIs & Services → OAuth consent screen**. External. App name
   `Frame Purrfect`, support email, and `ashhellwig.com` under *Authorised
   domains*. Scopes: only `email`, `profile`, `openid` — the defaults. Anything
   more and Google will want a verification review the game does not need.
3. While the app is in **Testing**, only addresses listed under *Test users* can
   sign in, and refresh tokens expire after 7 days. For anything public, press
   **Publish app**. With just those three scopes that does not trigger a review.
4. **APIs & Services → Credentials → Create credentials → OAuth client ID**,
   type **Web application**. Not "Desktop app" — despite this being a desktop
   game. Google would then expect the game itself to hold the client secret, and
   here Supabase holds it and does the token exchange.
5. Under **Authorised redirect URIs** add exactly:

   ```
   https://lssqjsrxvmqdbdhqgqfg.supabase.co/auth/v1/callback
   http://127.0.0.1:54321/auth/v1/callback
   ```

   The first is production, the second is the local stack (the CLI prints it as
   `GOTRUE_EXTERNAL_GOOGLE_REDIRECT_URI`). Both are *Supabase* callbacks. The
   game's own `http://127.0.0.1:<port>/<token>` must **not** be listed here —
   Google never sees it, and adding it would be rejected anyway, since Google
   does not accept a changing port.
6. Copy the **Client ID** and **Client secret**.

### 2. Supabase dashboard (Authentication → Sign In / Providers → Google)

| Setting | Value |
| --- | --- |
| Google enabled | **on** |
| Client IDs | the client ID from step 6 |
| Client Secret | the client secret from step 6 |
| Skip nonce check | **off** |

Also turn on **Allow manual linking** (Authentication → Sign In / Providers →
bottom of the page), or the Profile screen's *Link a Google account* will come
back with a 422. It matches `auth.enable_manual_linking` locally.

### 3. Testing it locally (optional)

```bash
export SUPABASE_AUTH_EXTERNAL_GOOGLE_CLIENT_ID='...apps.googleusercontent.com'
export SUPABASE_AUTH_EXTERNAL_GOOGLE_SECRET='GOCSPX-...'
```

Then set `"enabled": true` in the `auth.external.google` block of
`config.jsonc` and run `supabase stop && supabase start`. **`supabase db reset`
does not reload config** — only a full stop/start does, which has cost an
afternoon before.

### What the game does

`backend/supabase.gd` → `sign_in_with_google()`:

1. Binds `127.0.0.1` on the first free port of 8123–8127 and picks a random
   path (`backend/oauth_loopback.gd`).
2. Generates a PKCE verifier and opens
   `/auth/v1/authorize?provider=google&redirect_to=<loopback>&code_challenge=…`
   in the player's browser.
3. Google → Supabase callback → loopback, carrying `?code=…`.
4. Exchanges it at `/auth/v1/token?grant_type=pkce` with the verifier.

PKCE is not optional here. The authorisation code arrives over **plain HTTP on a
port any other process on the machine could have bound first**, so on its own it
would be enough for someone else to mint a session. The verifier never leaves
the game's memory, which is what makes a stolen code useless. `tests/e2e_oauth.tscn`
checks the challenge against RFC 7636's own worked example.

Linking differs in one way: it needs the player's access token to prove who is
asking, and a browser navigation cannot carry one. So the game asks
`/auth/v1/user/identities/authorize?…&skip_http_redirect=true` over an
authenticated request, gets the consent URL back as JSON, and opens that.

## Verifying it end to end

Local is tested automatically — `tests/e2e_verify.tscn` reads the real code out
of Mailpit. Production has no equivalent, so it needs one manual pass:

1. Set `TARGET` in `backend/supabase_config.gd` to `Target.CLOUD`.
2. Run the game, create an account with a real address you can read.
3. Confirm the code arrives, lands in the inbox rather than spam, and that
   typing it flips the menu badge to `[verified]`.
4. If Google is configured, press **Sign in with Google** and check the browser
   comes back to a "You are signed in" page and the menu agrees.
5. Set `TARGET` back to `Target.AUTO`.

Switching `TARGET` does not strand you on a bad session: each saved session
records the backend that minted it, and one from the other backend is discarded
on load rather than presented as signed in. Without that, a local token — signed
with a key the hosted project has never seen — would show as `[verified]` while
every request came back 401. `user://` is one directory for the editor and for
exported builds alike, so this is not hypothetical.

Until that has been done once, the signed-in path against the hosted project is
unverified; everything proven so far was proven against the local stack.

## Migrations

`supabase db push --remote` applies them. `0001_leaderboard.sql` is already on
production, and so is `0002_profiles.sql` (`supabase migration list --remote`
shows both on each side). Run that command again after adding a migration to
confirm it landed.
