# Frame Purrfect — Privacy Policy

**Last updated: 23 December 2026**

Frame Purrfect is made by Ash Hellwig. This policy explains what the game does
with your information. It covers the game on iOS, Windows, macOS and Linux.

The short version: **you can play the whole game without giving us anything.**
Signing in is optional, and the only reason to do it is to put your times on the
global leaderboard.

## If you do not sign in

Nothing leaves your device. The game sends no information anywhere — no
analytics, no crash reports, no advertising, no identifiers of any kind.

Two files are written on your own device and are never uploaded:

| File | What is in it |
| --- | --- |
| `leaderboard.json` | your own completed runs — the name you typed, total time, per-level splits, pickups collected, and the date |
| `settings.json` | which cat coat you picked, and how many times you have pressed Start Game |

Deleting the game deletes both.

## If you choose to sign in

Signing in creates an account so your best run can be ranked against other
players. From that point the following is stored on our backend:

| Information | Why | Where it comes from |
| --- | --- | --- |
| Email address | To create the account, confirm it is yours, and let you sign back in | You type it |
| Password | To sign you in. Stored only as a secure hash, never as the password itself | You type it |
| Account identifier | To tie your run to your account | Generated for you |
| Display name | Shown beside your time on the leaderboard. Up to 12 characters. It does not have to be your real name, and we recommend it is not | You type it after finishing a run |
| Total time, per-level times, pickup count | This *is* the leaderboard entry | Recorded as you play |
| Bio and cat coat | Optional profile details you can set and change | You type or choose them |
| Google account identity | Only if you choose "Sign in with Google" instead of an email and password | Google, with your permission |

We keep one row per player: your personal best. Submitting a slower run does not
add a second entry.

### What we do not do

- We do **not** track you across other apps or websites. Nothing in the game
  asks for permission to do so, and there is no advertising identifier in it.
- We do **not** run analytics, telemetry or crash reporting.
- We do **not** show adverts.
- We do **not** sell, rent or share your information with anyone for their own
  purposes.
- We do **not** collect your location, contacts, photos, camera, microphone,
  health data, or any payment details. The game asks for none of these
  permissions.

### Who else handles it

These are service providers acting on our instructions, not independent
recipients:

- **Supabase** hosts the database and the sign-in system. Like any hosted
  service, their servers see the IP address and timestamp of each request.
- **Brevo** delivers the confirmation and sign-in emails, so it handles your
  email address to send them.
- **Google** is involved only if you use Google sign-in, and only to confirm who
  you are.
- **Apple** distributes the iOS version and **itch.io** the desktop versions.
  They handle downloads and purchases under their own privacy policies; neither
  receives anything from inside the game.

### Legal basis, if you are in the UK or EEA

We handle this information to provide a service you asked for — the leaderboard
— which is performance of a contract. Where the game is free and you simply
chose to sign in, our basis is your consent, which you can withdraw at any time
by deleting your account.

## How long it is kept

Your account and your best run are kept until you ask us to delete them. There
is no automatic expiry: a leaderboard that forgot its records would not be much
of a leaderboard.

## Deleting your account

**In the game:** Profile → **Delete Account**, then confirm. This removes the
account, its leaderboard entry and its profile immediately. It cannot be undone
and your time disappears from the board.

If you would rather ask us, email **privacy@ashhellwig.com** from the address on
the account and we will do it within 30 days.

Deleting the game from your device does not delete the account, because the
account lives on the server. It does delete the local files listed above.

## Your rights

You can ask us to show you what we hold about you, correct it, or delete it.
Depending on where you live you may also have the right to object to how it is
handled, to ask for a copy in a portable form, or to complain to your data
protection regulator — in the UK, the Information Commissioner's Office. Write to
the address above and we will respond within 30 days.

You can change your bio, cat coat and email address yourself from the game's
Profile screen at any time, and your display name by typing a different one the
next time you finish a run.

## Children

Frame Purrfect is not directed at children and we do not knowingly collect
anything from a child under 13. If you believe a child has created an account,
write to the address above and we will delete it.

## Security

Connections to the backend use HTTPS. Passwords are stored as hashes. The
leaderboard table cannot be written to directly by the game at all: submissions
go through a server-side function that validates them, and a player can read
only their own profile. No reasonable measure makes a system perfectly secure,
and we do not claim otherwise.

## Changes

If this policy changes materially we will update the date at the top and, where
the change affects information already collected, say so in the game's release
notes.

## Contact

**privacy@ashhellwig.com**
