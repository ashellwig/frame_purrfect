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
| Host | `smtp.ionos.com` |
| Port | `465` (implicit TLS) |
| Username | the IONOS **mailbox** — see below |
| Password | that mailbox's password, set in IONOS |

### Confirm the username before saving

The dashboard currently shows `ahellwig.dev@gmail.com` as the SMTP username
against `smtp.ionos.com`. That pairing is very unlikely to authenticate: a
hosted mail provider wants one of *its own* mailboxes, so this almost certainly
needs to be `no-reply@ashhellwig.com` with the password set for that mailbox in
the IONOS panel. Check the IONOS email details page to be sure — IONOS's own
help pages for this moved and I could not load them to cite chapter and verse.

Symptom if it is wrong: sign-up appears to succeed (the account is created) but
no code ever arrives, because the send fails after the API has already
responded. Authentication → Audit Logs is where that shows up.

### Deliverability

A brand-new domain sending transactional mail lands in spam by default. Before
relying on this, add DNS records for `ashhellwig.com`:

- **SPF** — authorise IONOS to send for the domain (IONOS publishes the include
  to use; one TXT record, and only ever one SPF record per domain).
- **DKIM** — enable signing in IONOS and publish the key it gives you.
- **DMARC** — start at `p=none` with a reporting address, so you can see what is
  failing before you enforce anything.

Send a test to a Gmail address and read the raw headers: `spf=pass`,
`dkim=pass`, `dmarc=pass` is the thing to confirm. A verification code that
silently goes to spam is indistinguishable, from the player's side, from a
broken game.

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
| Redirect URLs | `https://ashhellwig.com`, `http://127.0.0.1:*`, `http://localhost:*` |

The loopback entries are for the Google sign-in flow still to come: a desktop
game has no URL of its own, so it binds a local port and has the provider
redirect back to it. The port is chosen at runtime, hence the glob.

## Verifying it end to end

Local is tested automatically — `tests/e2e_verify.tscn` reads the real code out
of Mailpit. Production has no equivalent, so it needs one manual pass:

1. Set `TARGET` in `supabase_config.gd` to `Target.CLOUD`.
2. Run the game, create an account with a real address you can read.
3. Confirm the code arrives, lands in the inbox rather than spam, and that
   typing it flips the menu badge to `[verified]`.
4. Set `TARGET` back to `Target.AUTO`.

Until that has been done once, the signed-in path against the hosted project is
unverified; everything proven so far was proven against the local stack.
