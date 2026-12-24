extends Node
## REST client for the Supabase backend: email/password auth, plus the two
## calls the leaderboard needs.
##
## Autoloaded as `Supabase`. Everything here is plain HTTPRequest against the
## documented REST endpoints -- there is no official Godot SDK for Supabase and
## a third-party addon would be one more thing to keep alive across engine
## versions.
##
## Every network method is a coroutine: call them with `await`. They return a
## result dictionary (see `_request`) or, for the auth calls, an empty string on
## success and a human-readable message on failure.

## Emitted whenever the player signs in or out, so menus can redraw.
signal auth_changed(signed_in: bool)

## Where the session is cached between launches.
##
## This is plaintext. Godot cannot reach the system keychain without a
## GDExtension, so a refresh token sitting here is readable by anything running
## as the player. That is an accepted risk for a leaderboard account and would
## not be for anything that mattered more.
const SESSION_PATH := "user://session.json"

## Shown when a sign-up names an address that already has an account.
const ALREADY_REGISTERED := "That email already has an account. Sign in instead."

## GoTrue's public settings, once read. See `provider_enabled()`.
var _auth_settings: Dictionary = {}

## Renew this long before expiry, so a token cannot die mid-request.
const REFRESH_MARGIN_SECONDS := 60

## Give up on a hung request rather than leaving the UI waiting forever.
const TIMEOUT_SECONDS := 15.0

var _access_token: String = ""
var _refresh_token: String = ""
var _expires_at: int = 0
var _user_id: String = ""
var _email: String = ""
var _email_verified: bool = false

## Address awaiting a verification code.
##
## Signing up with confirmations enabled returns a user but no session, so there
## is nothing in the session to remember the address by. Kept here, and
## persisted, so closing the game mid-signup does not strand the account with no
## way back to the code entry.
var pending_email: String = ""


func _ready() -> void:
	_load_session()


## True when there is a session, even if its access token needs renewing.
func is_signed_in() -> bool:
	return not _refresh_token.is_empty()


func user_id() -> String:
	return _user_id


func email() -> String:
	return _email


## Whether this account's address has been confirmed with a code.
func email_verified() -> bool:
	return _email_verified


## Register a new account. Returns "" on success, else a message to show.
##
## With email confirmation on (both backends) this succeeds without a session:
## the server emails a code, and `verify_email_code()` finishes the sign-up.
func sign_up(account_email: String, password: String) -> String:
	var result := await _request(
			HTTPClient.METHOD_POST,
			"/auth/v1/signup",
			{"email": account_email, "password": password},
			false)
	if not result["ok"]:
		var message := str(result["error"])
		if message.to_lower().contains("already registered"):
			return ALREADY_REGISTERED
		return message
	if is_existing_account_reply(result["data"]):
		return ALREADY_REGISTERED
	_adopt_session(result["data"])
	# With confirmations on the server returns a user but no session, so the
	# address has to be remembered for the code screen to act on.
	if not is_signed_in():
		pending_email = account_email
		_save_session()
	return ""


## The two backends answer a sign-up for an address that already has a
## confirmed account differently. The local stack refuses with "User already
## registered". The hosted project, with email confirmation on, deliberately
## does not -- it would let anyone test which addresses have accounts -- so it
## replies as if the sign-up worked, sends no email, and returns a user with an
## empty `identities` list. Taken at face value that strands the player on the
## code screen waiting for an email that will never come.
static func is_existing_account_reply(data: Variant) -> bool:
	if not data is Dictionary:
		return false
	var user: Variant = (data as Dictionary).get("user", data)
	if not user is Dictionary:
		return false
	var listed: Variant = (user as Dictionary).get("identities", null)
	return listed is Array and (listed as Array).is_empty()


## Whether an OAuth provider ("google") is switched on for this backend.
##
## Read from GoTrue's public `/auth/v1/settings`, so it needs no session. Without
## this, pressing Google sign-in on a backend where it is off opens a browser on
## a raw JSON error and leaves the game waiting three minutes for a redirect that
## never comes. Cached once read. A failed read answers yes and is not cached: a
## flaky network should not hide a button that would have worked.
func provider_enabled(provider: String) -> bool:
	if _auth_settings.is_empty():
		var result := await _request(HTTPClient.METHOD_GET, "/auth/v1/settings", null, false)
		if not result["ok"] or not result["data"] is Dictionary:
			return true
		_auth_settings = result["data"]
	var external: Variant = _auth_settings.get("external", {})
	return external is Dictionary and bool((external as Dictionary).get(provider, false))


## Confirm an address with the code from the email.
##
## On success the server returns a real session, so this doubles as the sign-in
## that completes a fresh sign-up. Returns "" on success, else a message.
## `kind` is "email" to confirm a new account, or "email_change" to confirm a
## change of address -- the same endpoint, a different token type.
func verify_email_code(account_email: String, code: String,
		kind: String = "email") -> String:
	var result := await _request(
			HTTPClient.METHOD_POST,
			"/auth/v1/verify",
			{"type": kind, "email": account_email, "token": code.strip_edges()},
			false)
	if not result["ok"]:
		return str(result["error"])
	_adopt_session(result["data"])
	pending_email = ""
	_save_session()
	return ""


## Send another verification code. Returns "" on success, else a message.
func resend_verification(account_email: String) -> String:
	var result := await _request(
			HTTPClient.METHOD_POST,
			"/auth/v1/resend",
			{"type": "signup", "email": account_email},
			false)
	return "" if result["ok"] else str(result["error"])


## Sign in to an existing account. Returns "" on success, else a message.
func sign_in(account_email: String, password: String) -> String:
	var result := await _request(
			HTTPClient.METHOD_POST,
			"/auth/v1/token?grant_type=password",
			{"email": account_email, "password": password},
			false)
	if not result["ok"]:
		var message := str(result["error"])
		# GoTrue refuses an unconfirmed account. That is not a dead end: remember
		# the address so the screen can offer code entry instead of just "no".
		if message.to_lower().contains("not confirmed"):
			pending_email = account_email
			_save_session()
		return message
	_adopt_session(result["data"])
	return ""


## Forget the session. Best-effort server-side revoke, then always clear locally.
func sign_out() -> void:
	if not _access_token.is_empty():
		await _request(HTTPClient.METHOD_POST, "/auth/v1/logout", null, true)
	_clear_session()


## Call a Postgres function. `args` keys must match the function's parameters.
##
## Named `call_function` rather than the obvious `rpc`, because Node already has
## an `rpc()` for multiplayer: a method of that name here is shadowed by the
## native one at the call site, which fails as a confusing type error.
##
## A function returning a single value arrives as a bare JSON number, which
## JSON.parse_string gives back as a float -- submit_run's integer rank comes
## through as 1.0, not 1. Wrap it in int() at the call site.
func call_function(function_name: String, args: Dictionary) -> Dictionary:
	return await _request(
			HTTPClient.METHOD_POST, "/rest/v1/rpc/" + function_name, args, true)


## Read rows. `query` is a PostgREST query string, e.g.
## "runs?select=display_name,total_time&order=total_time.asc&limit=20".
func select_rows(query: String) -> Dictionary:
	return await _request(HTTPClient.METHOD_GET, "/rest/v1/" + query, null, true)


## Swap the refresh token for a fresh access token. Returns "" on success.
func refresh_session() -> String:
	if _refresh_token.is_empty():
		return "not signed in"
	var result := await _request(
			HTTPClient.METHOD_POST,
			"/auth/v1/token?grant_type=refresh_token",
			{"refresh_token": _refresh_token},
			false)
	if not result["ok"]:
		# A refresh token that the server no longer accepts is unrecoverable:
		# drop it rather than retrying it on every subsequent call.
		_clear_session()
		return str(result["error"])
	_adopt_session(result["data"])
	return ""


## Read this player's profile. Returns {ok, bio, coat, error}.
func get_profile() -> Dictionary:
	if _user_id.is_empty():
		return {"ok": false, "bio": "", "coat": "", "error": "not signed in"}
	var result := await select_rows(
			"profiles?select=bio,coat&user_id=eq.%s&limit=1" % _user_id)
	if not result["ok"]:
		return {"ok": false, "bio": "", "coat": "", "error": str(result["error"])}
	var rows: Variant = result["data"]
	# A row is created by trigger on signup, but an account made before that
	# trigger existed will not have one.
	if not rows is Array or (rows as Array).is_empty():
		return {"ok": true, "bio": "", "coat": "", "error": ""}
	var row: Dictionary = (rows as Array)[0]
	return {
		"ok": true,
		"bio": str(row.get("bio", "")),
		"coat": str(row.get("coat", "")),
		"error": "",
	}


## Write bio and coat. Returns "" on success, else a message.
func save_profile(bio: String, coat: String) -> String:
	if _user_id.is_empty():
		return "not signed in"
	var result := await _request(
			HTTPClient.METHOD_PATCH,
			"/rest/v1/profiles?user_id=eq.%s" % _user_id,
			{"bio": bio, "coat": coat},
			true,
			["Prefer: return=minimal"])
	if result["ok"]:
		return ""
	# No row to patch: insert one. Only happens for accounts older than the
	# signup trigger.
	if int(result["status"]) == 404 or str(result["error"]).contains("0 rows"):
		var created := await _request(
				HTTPClient.METHOD_POST, "/rest/v1/profiles",
				{"user_id": _user_id, "bio": bio, "coat": coat}, true,
				["Prefer: return=minimal"])
		return "" if created["ok"] else str(created["error"])
	return str(result["error"])


## Ask for a change of address. Returns "" on success.
##
## With double confirmation on, the server emails BOTH the old and the new
## address, and the change only lands once the code is entered. Nothing changes
## locally until then, which is why `email()` still reports the old one.
func change_email(new_email: String) -> String:
	var result := await _request(
			HTTPClient.METHOD_PUT, "/auth/v1/user", {"email": new_email}, true)
	return "" if result["ok"] else str(result["error"])


## Delete this account for good. Returns "" on success, else a message.
##
## The session is dropped locally whatever the server said. On success the token
## belongs to a user that no longer exists, so holding it would leave the game
## believing it is signed in and failing every request afterwards. On failure
## the safer reading is still that the account may be gone -- the request could
## have succeeded and the reply been lost -- and signing back in is a cheap way
## to find out, while a stale token is not.
##
## Deliberately takes no arguments: `delete_account()` on the server deletes
## `auth.uid()` and nothing else, so there is no account id to get wrong. See
## supabase/migrations/0004_delete_account.sql.
func delete_account() -> String:
	if not is_signed_in():
		return "not signed in"
	var result: Dictionary = await call_function("delete_account", {})
	_clear_session()
	return "" if result["ok"] else str(result["error"])


## Providers linked to this account, e.g. ["email", "google"].
func identities() -> Array[String]:
	var out: Array[String] = []
	var result := await _request(HTTPClient.METHOD_GET, "/auth/v1/user", null, true)
	if not result["ok"] or not result["data"] is Dictionary:
		return out
	var listed: Variant = (result["data"] as Dictionary).get("identities", [])
	if not listed is Array:
		return out
	for item: Variant in listed as Array:
		if item is Dictionary:
			out.append(str((item as Dictionary).get("provider", "")))
	return out


## Sign in with Google. Returns "" on success, else a message.
##
## Opens the player's browser and waits for them to come back. Blocks for as long
## as that takes, so the caller must keep its UI disabled meanwhile.
func sign_in_with_google() -> String:
	return await _provider_flow("google", false)


## Add a provider to the account that is already signed in. Returns "" on success.
##
## The account keeps its password: linking adds a way in, it does not replace
## one. Requires `enable_manual_linking` on the project.
func link_provider(provider: String) -> String:
	if not is_signed_in():
		return "sign in first"
	return await _provider_flow(provider, true)


# ---------------------------------------------------------------- internals

## Run an OAuth flow end to end: listener, browser, code, session.
##
## `linking` picks between signing in as the provider's user and attaching the
## provider to the current one. Both finish identically -- the provider redirects
## back with an authorisation code, which is exchanged for a session.
func _provider_flow(provider: String, linking: bool) -> String:
	var listener := OAuthLoopback.new()
	add_child(listener)

	# One teardown point. The flow below has half a dozen ways to fail and every
	# one of them has to give the port back.
	var error := listener.start()
	if error.is_empty():
		error = await _run_provider_flow(provider, linking, listener)

	listener.stop()
	listener.queue_free()
	return error


func _run_provider_flow(provider: String, linking: bool,
		listener: OAuthLoopback) -> String:
	# PKCE. Without it the authorisation code alone would be enough to mint a
	# session, and that code arrives over plain HTTP on a loopback port that any
	# other process on this machine could have raced us for. The verifier is only
	# ever held in memory here, so a stolen code is worthless on its own.
	var verifier := _pkce_verifier()
	var query := ("provider=%s&redirect_to=%s"
			+ "&code_challenge=%s&code_challenge_method=s256") % [
		provider.uri_encode(),
		listener.redirect_url().uri_encode(),
		_pkce_challenge(verifier).uri_encode(),
	]

	var consent_url := ""
	if linking:
		# Linking has to prove who is asking, and a browser navigation cannot
		# carry the player's access token. So ask the server for the consent URL
		# over an authenticated request -- `skip_http_redirect` turns the usual
		# 302 into JSON -- and open that.
		var authorize := await _request(
				HTTPClient.METHOD_GET,
				"/auth/v1/user/identities/authorize?%s&skip_http_redirect=true" % query,
				null, true)
		if not authorize["ok"]:
			return str(authorize["error"])
		if authorize["data"] is Dictionary:
			consent_url = str((authorize["data"] as Dictionary).get("url", ""))
		if consent_url.is_empty():
			return "the server did not send a consent page to open"
	else:
		# Signing in needs no token, so the browser can follow the server's own
		# redirect to the provider. One round trip fewer and nothing to parse.
		consent_url = SupabaseConfig.url() + "/auth/v1/authorize?" + query

	if OS.shell_open(consent_url) != OK:
		return "could not open your browser"

	var caught: Dictionary = await listener.wait_for_code()
	if not bool(caught["ok"]):
		return str(caught["error"])

	var exchanged := await _request(
			HTTPClient.METHOD_POST,
			"/auth/v1/token?grant_type=pkce",
			{"auth_code": str(caught["code"]), "code_verifier": verifier},
			false)
	if not exchanged["ok"]:
		return str(exchanged["error"])

	_adopt_session(exchanged["data"])
	# A provider that vouches for the address leaves nothing to confirm, so a
	# half-finished email sign-up for the same person is no longer pending.
	pending_email = ""
	_save_session()
	return ""


## A fresh PKCE verifier: 32 random bytes as base64url, which comes to 43
## characters -- the shortest RFC 7636 allows.
static func _pkce_verifier() -> String:
	return _base64url(Crypto.new().generate_random_bytes(32))


static func _pkce_challenge(verifier: String) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(verifier.to_utf8_buffer())
	return _base64url(hashing.finish())


## base64url without padding, which is what RFC 7636 requires and what plain
## base64 is not: `+` and `/` are not URL-safe and `=` is not allowed here.
static func _base64url(bytes: PackedByteArray) -> String:
	return Marshalls.raw_to_base64(bytes) \
			.replace("+", "-").replace("/", "_").rstrip("=")

## Perform one request.
##
## Returns {ok: bool, status: int, data: Variant, error: String}. When
## `authenticated` is true the player's access token is sent and renewed first
## if it is close to expiring; otherwise the request goes out as the anon role.
func _request(method: int, path: String, body: Variant,
		authenticated: bool, extra_headers: PackedStringArray = []) -> Dictionary:
	if not SupabaseConfig.is_configured():
		return _failure(0, "backend is not configured")

	if authenticated and not await _ensure_fresh_token():
		return _failure(401, "session expired, sign in again")

	var http := HTTPRequest.new()
	http.timeout = TIMEOUT_SECONDS
	add_child(http)

	var token := _access_token if authenticated and not _access_token.is_empty() \
			else SupabaseConfig.anon_key()
	var headers: PackedStringArray = [
		"apikey: " + SupabaseConfig.anon_key(),
		"Authorization: Bearer " + token,
		"Content-Type: application/json",
		"Accept: application/json",
	]
	headers.append_array(extra_headers)

	var payload := "" if body == null else JSON.stringify(body)
	var started := http.request(SupabaseConfig.url() + path, headers, method, payload)
	if started != OK:
		http.queue_free()
		return _failure(0, "could not reach the server (%s)" % error_string(started))

	var outcome: Array = await http.request_completed
	http.queue_free()

	var transport_result: int = outcome[0]
	var status: int = outcome[1]
	var raw: PackedByteArray = outcome[3]

	if transport_result != HTTPRequest.RESULT_SUCCESS:
		return _failure(status, _transport_message(transport_result))

	var text := raw.get_string_from_utf8()
	# A 204 and some RPC replies have no body at all, which is not an error.
	var data: Variant = null if text.strip_edges().is_empty() \
			else JSON.parse_string(text)

	if status < 200 or status >= 300:
		return _failure(status, _server_message(data, status))

	return {"ok": true, "status": status, "data": data, "error": ""}


func _failure(status: int, message: String) -> Dictionary:
	return {"ok": false, "status": status, "data": null, "error": message}


## Pull the useful sentence out of whichever error shape came back. GoTrue and
## PostgREST disagree about which key holds it, and a proxy may send neither.
func _server_message(data: Variant, status: int) -> String:
	if data is Dictionary:
		var body: Dictionary = data
		for key: String in ["error_description", "msg", "message", "error"]:
			var value: Variant = body.get(key)
			if value is String and not (value as String).is_empty():
				return value
	if status == 401 or status == 403:
		return "not allowed (HTTP %d)" % status
	return "server returned HTTP %d" % status


func _transport_message(transport_result: int) -> String:
	match transport_result:
		HTTPRequest.RESULT_TIMEOUT:
			return "the server took too long to answer"
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE:
			return "could not reach the server -- are you online?"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "secure connection failed"
		_:
			return "network error (%d)" % transport_result


## Renew the access token if it is missing or nearly expired.
func _ensure_fresh_token() -> bool:
	if _refresh_token.is_empty():
		return false
	var deadline := Time.get_unix_time_from_system() + REFRESH_MARGIN_SECONDS
	if not _access_token.is_empty() and float(_expires_at) > deadline:
		return true
	return (await refresh_session()).is_empty()


func _adopt_session(data: Variant) -> void:
	if not data is Dictionary:
		return
	var body: Dictionary = data

	# Sign-up with confirmations on returns the user but no tokens. Keep the
	# identity, stay signed out, and let the caller explain why.
	var access: Variant = body.get("access_token")
	if access is String and not (access as String).is_empty():
		_access_token = access
	var refresh: Variant = body.get("refresh_token")
	if refresh is String and not (refresh as String).is_empty():
		_refresh_token = refresh

	# `expires_at` is absolute and preferred; `expires_in` is relative and is
	# what the refresh endpoint tends to send.
	if body.has("expires_at"):
		_expires_at = int(body["expires_at"])
	elif body.has("expires_in"):
		_expires_at = int(Time.get_unix_time_from_system()) + int(body["expires_in"])

	# Two response shapes. A session reply nests the account under "user"; a
	# sign-up that produced no session returns the user object at the top level.
	var user: Dictionary = {}
	var nested: Variant = body.get("user")
	if nested is Dictionary:
		user = nested
	elif body.has("id") and body.has("email"):
		user = body

	if not user.is_empty():
		_user_id = str(user.get("id", _user_id))
		_email = str(user.get("email", _email))
		# Present and non-null only once the address has been confirmed.
		var confirmed: Variant = user.get("email_confirmed_at")
		if confirmed == null:
			confirmed = user.get("confirmed_at")
		_email_verified = confirmed != null and not str(confirmed).is_empty()

	_save_session()
	auth_changed.emit(is_signed_in())


func _clear_session() -> void:
	_access_token = ""
	_refresh_token = ""
	_expires_at = 0
	_user_id = ""
	_email = ""
	_email_verified = false
	pending_email = ""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SESSION_PATH))
	auth_changed.emit(false)


func _save_session() -> void:
	var file := FileAccess.open(SESSION_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("Supabase: could not write %s" % SESSION_PATH)
		return
	file.store_string(JSON.stringify({
		# Which backend minted this. See _load_session.
		"backend": SupabaseConfig.url(),
		"access_token": _access_token,
		"refresh_token": _refresh_token,
		"expires_at": _expires_at,
		"user_id": _user_id,
		"email": _email,
		"email_verified": _email_verified,
		"pending_email": pending_email,
	}, "\t"))


func _load_session() -> void:
	if not FileAccess.file_exists(SESSION_PATH):
		return
	var file := FileAccess.open(SESSION_PATH, FileAccess.READ)
	if file == null:
		return
	# A truncated or hand-edited session should sign the player out, not crash.
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary:
		push_warning("Supabase: %s is not valid JSON, ignoring" % SESSION_PATH)
		return
	var body: Dictionary = parsed

	# The editor talks to the local stack and an exported build talks to the
	# hosted one, but `user://` is the same directory for both -- same project
	# name, same folder. Without this check, testing in the editor and then
	# running the exported game shows a signed-in account whose token the hosted
	# project cannot verify (different signing key), so the menu says "verified"
	# while every request comes back 401. Worse than being signed out, because it
	# looks like it worked.
	var minted_by := str(body.get("backend", ""))
	if minted_by != SupabaseConfig.url():
		print("Supabase: ignoring a session from %s, this build talks to %s"
				% [minted_by if not minted_by.is_empty() else "an older build",
				SupabaseConfig.url()])
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SESSION_PATH))
		return

	_access_token = str(body.get("access_token", ""))
	_refresh_token = str(body.get("refresh_token", ""))
	_expires_at = int(body.get("expires_at", 0))
	_user_id = str(body.get("user_id", ""))
	_email = str(body.get("email", ""))
	_email_verified = bool(body.get("email_verified", false))
	pending_email = str(body.get("pending_email", ""))
