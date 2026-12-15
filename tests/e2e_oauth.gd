extends Node
## Checks the half of Google sign-in that does not need Google.
##
## The flow is: bind a loopback port, send the player to a provider, catch the
## redirect, exchange the code. Only the middle step needs real Google
## credentials. Everything else -- the listener, the request parsing, the PKCE
## pair, the token exchange's contract -- is testable here, and that is where the
## fiddly parts live.
##
## Run with:
##   godot --headless res://tests/e2e_oauth.tscn

## RFC 7636's unreserved set -- the only characters a verifier may contain.
const URL_SAFE := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"

var _passed := 0
var _failed := 0


func _ready() -> void:
	await _run()
	print("")
	print("%d passed, %d failed" % [_passed, _failed])
	print("RESULT %s" % ("PASS" if _failed == 0 else "FAIL"))
	get_tree().quit(0 if _failed == 0 else 1)


func _check(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		_passed += 1
		print("pass  %s%s" % [label, "" if detail.is_empty() else "  -- " + detail])
	else:
		_failed += 1
		print("FAIL  %s%s" % [label, "" if detail.is_empty() else "  -- " + detail])


func _run() -> void:
	_test_pkce()
	await _test_listener_catches_code()
	await _test_listener_reports_provider_error()
	await _test_listener_ignores_other_paths()
	await _test_listener_times_out()
	_test_ports_are_released()
	await _test_exchange_contract()


# ------------------------------------------------------------------ PKCE

func _test_pkce() -> void:
	# RFC 7636 Appendix B's worked example. This is the whole point of having a
	# vector: it checks the SHA-256 and the base64url together, against the spec
	# rather than against my own arithmetic.
	var rfc_verifier := "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
	var rfc_challenge := "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
	_check("PKCE challenge matches the RFC 7636 vector",
			Supabase._pkce_challenge(rfc_verifier) == rfc_challenge,
			Supabase._pkce_challenge(rfc_verifier))

	var verifier: String = Supabase._pkce_verifier()
	_check("verifier is within the length RFC 7636 allows",
			verifier.length() >= 43 and verifier.length() <= 128,
			"%d characters" % verifier.length())

	# `+`, `/` and `=` would all have to be escaped in a query string, and `=` is
	# not allowed in a verifier at all.
	var url_safe := true
	for character: String in verifier:
		if not URL_SAFE.contains(character):
			url_safe = false
	_check("verifier is URL-safe", url_safe, verifier)

	_check("two verifiers differ", Supabase._pkce_verifier() != verifier)


# -------------------------------------------------------------- listener

## Start a request the way a browser would, without waiting for the answer.
##
## Split from `_finish` on purpose: the request has to already be in flight when
## `wait_for_code()` starts polling, since that is the only window in which the
## listener accepts connections. GDScript will not let a coroutine be started
## without `await`, so "issue it now, read it later" has to be two functions.
func _begin(url: String) -> HTTPRequest:
	var http := HTTPRequest.new()
	http.timeout = 10.0
	add_child(http)
	if http.request(url) != OK:
		http.set_meta("failed_to_start", true)
	return http


## Read back what the listener served. Returns {status, body, error}.
func _finish(http: HTTPRequest) -> Dictionary:
	if http.has_meta("failed_to_start"):
		http.queue_free()
		return {"status": 0, "body": "", "error": "request never started"}
	var outcome: Array = await http.request_completed
	http.queue_free()
	if int(outcome[0]) != HTTPRequest.RESULT_SUCCESS:
		return {"status": 0, "body": "", "error": "transport %d" % int(outcome[0])}
	return {
		"status": int(outcome[1]),
		"body": (outcome[3] as PackedByteArray).get_string_from_utf8(),
		"error": "",
	}


func _test_listener_catches_code() -> void:
	var listener := OAuthLoopback.new()
	add_child(listener)
	_check("listener binds a port", listener.start().is_empty())

	var url := listener.redirect_url()
	_check("redirect URL is loopback", url.begins_with("http://127.0.0.1:"), url)
	_check("redirect URL carries an unguessable path",
			url.get_file().length() >= 12, url.get_file())

	var served := _begin(url + "?code=test-code-123")
	var caught: Dictionary = await listener.wait_for_code(10.0)

	_check("code is caught", bool(caught["ok"]), str(caught["error"]))
	_check("code is the one the provider sent",
			str(caught["code"]) == "test-code-123", str(caught["code"]))

	var response: Dictionary = await _finish(served)
	_check("browser gets a 200", int(response["status"]) == 200,
			str(response["status"]))
	_check("browser is told to go back to the game",
			str(response["body"]).contains("Frame Purrfect"))

	listener.stop()
	listener.queue_free()


func _test_listener_reports_provider_error() -> void:
	var listener := OAuthLoopback.new()
	add_child(listener)
	listener.start()

	# A refusal arrives as a redirect, not as a failed request, so this is the
	# only place the game can learn about it.
	var served := _begin(listener.redirect_url()
			+ "?error=access_denied&error_description=The%20user%20said%20no")
	var caught: Dictionary = await listener.wait_for_code(10.0)
	var response: Dictionary = await _finish(served)

	_check("a refusal is reported as a failure", not bool(caught["ok"]))
	_check("the provider's own wording is kept",
			str(caught["error"]).to_lower().contains("said no"),
			str(caught["error"]))
	_check("the browser is told too, not left blank",
			int(response["status"]) == 200
					and str(response["body"]).contains("said no"))

	listener.stop()
	listener.queue_free()


func _test_listener_ignores_other_paths() -> void:
	var listener := OAuthLoopback.new()
	add_child(listener)
	listener.start()

	# Browsers ask for /favicon.ico unprompted, and any page in the browser can
	# fire a request at a loopback port. Neither may end the flow.
	var base := listener.redirect_url().trim_suffix(
			listener.redirect_url().get_file())
	var stray := _begin(base + "favicon.ico?code=planted")
	var served := _begin(listener.redirect_url() + "?code=real-code")
	var caught: Dictionary = await listener.wait_for_code(10.0)

	_check("a stray path does not end the flow", bool(caught["ok"]),
			str(caught["error"]))
	_check("the code is the one from the right path",
			str(caught["code"]) == "real-code", str(caught["code"]))

	var stray_response: Dictionary = await _finish(stray)
	_check("a stray path gets a 404", int(stray_response["status"]) == 404,
			str(stray_response["status"]))
	await _finish(served)

	listener.stop()
	listener.queue_free()


func _test_listener_times_out() -> void:
	var listener := OAuthLoopback.new()
	add_child(listener)
	listener.start()

	# A player who closes the browser tab must not leave the game waiting for
	# three minutes with its buttons disabled.
	var started := Time.get_ticks_msec()
	var caught: Dictionary = await listener.wait_for_code(1.0)
	var elapsed := Time.get_ticks_msec() - started

	_check("giving up is reported as a failure", not bool(caught["ok"]))
	_check("the timeout is honoured", elapsed >= 900 and elapsed < 5000,
			"%d ms" % elapsed)

	listener.stop()
	listener.queue_free()


func _test_ports_are_released() -> void:
	# Every failure path has to give the port back, or the second sign-in attempt
	# of a session walks down the candidate list and eventually runs out.
	var ports_held := 0
	for _attempt in 8:
		var listener := OAuthLoopback.new()
		add_child(listener)
		var problem := listener.start()
		if not problem.is_empty():
			ports_held += 1
		listener.stop()
		listener.queue_free()
	_check("a port can be bound over and over", ports_held == 0,
			"%d of 8 attempts found no port" % ports_held)


# -------------------------------------------------------------- exchange

func _test_exchange_contract() -> void:
	# The game cannot test a real Google round trip, but it can check that the
	# server still wants the request shaped the way the game sends it. If
	# `auth_code` or `code_verifier` were ever renamed, this is what would notice:
	# a rejected *flow state* means the field names got through, whereas a
	# validation error would mean they did not.
	var result: Dictionary = await Supabase._request(
			HTTPClient.METHOD_POST,
			"/auth/v1/token?grant_type=pkce",
			{
				"auth_code": "0000000-0000-0000-0000-000000000000",
				"code_verifier": Supabase._pkce_verifier(),
			},
			false)

	_check("the server rejects a made-up code", not bool(result["ok"]))
	_check("it rejects it for the flow state, not the field names",
			int(result["status"]) == 404
					or str(result["error"]).to_lower().contains("flow state"),
			"HTTP %d: %s" % [int(result["status"]), str(result["error"])])

	# And the opposite: an empty body must be refused on validation, which is
	# what proves the test above is actually getting past validation.
	var empty: Dictionary = await Supabase._request(
			HTTPClient.METHOD_POST, "/auth/v1/token?grant_type=pkce", {}, false)
	_check("an empty exchange fails validation instead",
			int(empty["status"]) == 400,
			"HTTP %d: %s" % [int(empty["status"]), str(empty["error"])])
