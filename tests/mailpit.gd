class_name MailpitProbe
extends RefCounted
## Reads verification codes out of Mailpit, the mail catcher that
## `supabase start` runs for the local stack.
##
## Test-only. With email confirmations enabled, signing up no longer returns a
## session, so any test that needs a signed-in account has to go and read the
## code the way a player would.

const BASE_URL := "http://127.0.0.1:54324"

## Node to parent the HTTPRequest to; Mailpit is a different host from Supabase
## so the game's client cannot be reused for this.
var _host: Node


func _init(host: Node) -> void:
	_host = host


func _get_json(url: String) -> Variant:
	var http := HTTPRequest.new()
	# Without this a stalled request never emits request_completed and the whole
	# suite hangs with no output.
	http.timeout = 10.0
	_host.add_child(http)
	if http.request(url) != OK:
		http.queue_free()
		return null
	var outcome: Array = await http.request_completed
	http.queue_free()
	if outcome[0] != HTTPRequest.RESULT_SUCCESS:
		return null
	return JSON.parse_string((outcome[3] as PackedByteArray).get_string_from_utf8())


## How long to wait for a message before giving up.
const TIMEOUT_SECONDS := 20.0

## The six-digit code from the newest message to `address`, or "" if none
## arrives. Polls, because the mail is sent after the signup response returns.
##
## Deadline is wall-clock on purpose. Polling a fixed number of frames looks
## equivalent and is not: thirty frames is half a second, so it raced delivery
## and passed only when the HTTP round-trips happened to be slow enough.
func code_for(address: String, subject_contains: String = "") -> String:
	var deadline := Time.get_ticks_msec() + int(TIMEOUT_SECONDS * 1000.0)
	while Time.get_ticks_msec() < deadline:
		var listing: Variant = await _get_json("%s/api/v1/messages?limit=30" % BASE_URL)
		if listing is Dictionary:
			for message: Variant in (listing as Dictionary).get("messages", []):
				if not message is Dictionary:
					continue
				var matches := false
				for recipient: Variant in (message as Dictionary).get("To", []):
					if recipient is Dictionary \
							and str((recipient as Dictionary).get("Address", "")) == address:
						matches = true
				if not matches:
					continue
				if not subject_contains.is_empty() \
						and not str((message as Dictionary).get("Subject", "")) \
							.contains(subject_contains):
					continue
				var body: Variant = await _get_json(
						"%s/api/v1/message/%s" % [BASE_URL, (message as Dictionary)["ID"]])
				if body is Dictionary:
					var text := "%s %s" % [
						str((body as Dictionary).get("Text", "")),
						str((body as Dictionary).get("HTML", "")),
					]
					var found := RegEx.create_from_string(r"\b(\d{6})\b").search(text)
					if found != null:
						return found.get_string(1)
		await _host.get_tree().create_timer(0.25).timeout
	return ""


## Sign up and complete verification, leaving the account signed in.
## Returns "" on success, else what went wrong.
func register_verified(address: String, password: String) -> String:
	var error: String = await Supabase.sign_up(address, password)
	if not error.is_empty():
		return error
	if Supabase.is_signed_in():
		# Confirmations are off on this project; nothing more to do.
		return ""
	var code := await code_for(address)
	if code.is_empty():
		return "no verification code arrived for %s" % address
	return await Supabase.verify_email_code(address, code)
