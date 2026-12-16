class_name OAuthLoopback
extends Node
## A one-shot loopback web server that catches an OAuth redirect.
##
## A desktop game has no URL of its own, so a provider cannot redirect back to
## it. The standard answer -- RFC 8252, "OAuth 2.0 for Native Apps" -- is to bind
## a port on the loopback interface and hand the provider a
## `http://127.0.0.1:PORT/...` redirect, so the browser lands on a page served by
## the game itself and the game reads the authorisation code out of the query.
##
## Bound to 127.0.0.1 specifically rather than 0.0.0.0: nothing off this machine
## has any business reaching it.
##
## Usage: `start()`, hand `redirect_url()` to the provider, open the browser,
## `await wait_for_code()`, then `stop()`.

## Ports to try, in order.
##
## Any port would do -- the game tells the server which one it picked -- but a
## short fixed list keeps macOS's "accept incoming connections" prompt
## predictable, instead of a new prompt for a new random port every sign-in.
const CANDIDATE_PORTS: Array[int] = [8123, 8124, 8125, 8126, 8127]

## How long to wait for the player to finish in the browser.
##
## Generous, because this covers typing a Google password and possibly a 2FA
## code on a phone. The player can cancel from the game instead of waiting.
const DEFAULT_TIMEOUT_SECONDS := 180.0

## Drop a connection that opens and then says nothing for this long. Browsers
## routinely open speculative connections they never write to, and those would
## otherwise pile up for the whole timeout.
const CONNECTION_IDLE_SECONDS := 10.0

var _server: TCPServer = null
var _port := 0
var _path := ""


## Bind a port. Returns "" on success, else a message to show the player.
func start() -> String:
	_server = TCPServer.new()
	for port: int in CANDIDATE_PORTS:
		if _server.listen(port, "127.0.0.1") == OK:
			_port = port
			_path = "/" + _random_token()
			return ""
	_server = null
	return "no free port for the sign-in callback (tried %s)" % [CANDIDATE_PORTS]


## Where the provider should send the browser back to.
##
## The path is random per attempt. PKCE already makes a planted authorisation
## code useless, but any page in the player's browser can fire a request at
## 127.0.0.1 -- an unguessable path means such a request cannot even be mistaken
## for the real redirect.
func redirect_url() -> String:
	return "http://127.0.0.1:%d%s" % [_port, _path]


## Wait for the redirect to arrive. Returns {ok: bool, code: String, error: String}.
func wait_for_code(timeout_seconds: float = DEFAULT_TIMEOUT_SECONDS) -> Dictionary:
	if _server == null:
		return _failed("the sign-in callback was never started")

	var deadline := Time.get_ticks_msec() + int(timeout_seconds * 1000.0)
	# Several connections can be open at once -- the redirect itself, a favicon
	# request, a speculative preconnect -- so each is tracked and read
	# independently rather than assuming the first one is the interesting one.
	var open_connections: Array[Dictionary] = []

	while Time.get_ticks_msec() < deadline:
		if _server.is_connection_available():
			open_connections.append({
				"peer": _server.take_connection(),
				"buffer": "",
				"opened": Time.get_ticks_msec(),
			})

		var still_open: Array[Dictionary] = []
		for connection: Dictionary in open_connections:
			var result := _advance(connection)
			if not result.is_empty():
				return result
			if not bool(connection.get("drop", false)):
				still_open.append(connection)
		open_connections = still_open

		await get_tree().process_frame

	return _failed("timed out waiting for the browser")


func stop() -> void:
	if _server != null:
		_server.stop()
		_server = null


# ---------------------------------------------------------------- internals

## Read whatever one connection has sent and act once its request line is whole.
##
## Returns the flow's result once the real redirect lands, else {}. Sets
## `connection["drop"]` when this connection is finished with.
func _advance(connection: Dictionary) -> Dictionary:
	var peer: StreamPeerTCP = connection["peer"]
	peer.poll()

	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		connection["drop"] = true
		return {}

	var available := peer.get_available_bytes()
	if available > 0:
		var chunk: Array = peer.get_partial_data(available)
		if int(chunk[0]) == OK:
			connection["buffer"] = str(connection["buffer"]) \
					+ (chunk[1] as PackedByteArray).get_string_from_utf8()

	# Only the request line is needed, and it is the first thing sent, so there
	# is no reason to wait for the rest of the headers.
	var buffer := str(connection["buffer"])
	var line_end := buffer.find("\r\n")
	if line_end < 0:
		if Time.get_ticks_msec() - int(connection["opened"]) \
				> int(CONNECTION_IDLE_SECONDS * 1000.0):
			connection["drop"] = true
		return {}

	connection["drop"] = true
	return _handle(peer, _request_target(buffer.substr(0, line_end)))


## Answer one request. Returns the flow's result, or {} if it was not our
## redirect and we should keep waiting for one that is.
func _handle(peer: StreamPeerTCP, target: String) -> Dictionary:
	var path := target
	var query := ""
	var split := target.find("?")
	if split >= 0:
		path = target.substr(0, split)
		query = target.substr(split + 1)

	if path != _path:
		# A favicon request, a browser probe, or someone guessing. Not a failure
		# of the sign-in -- answer it and go on waiting for the real thing.
		_respond(peer, 404, _page("Not found", "This is not the page you want."))
		return {}

	var params := _query_params(query)

	# The provider reports a refusal by redirecting here with an error rather
	# than by failing the request, so this is the only place it can be seen.
	if params.has("error") or params.has("error_description"):
		var reason := str(params.get(
				"error_description", params.get("error", "sign-in was refused")))
		_respond(peer, 200, _page("Sign-in failed", reason))
		return _failed(reason)

	var code := str(params.get("code", ""))
	if code.is_empty():
		_respond(peer, 400, _page(
				"Sign-in failed", "The provider sent no authorisation code."))
		return _failed("the provider sent no authorisation code")

	_respond(peer, 200, _page("You are signed in",
			"You can close this tab and go back to Frame Purrfect."))
	return {"ok": true, "code": code, "error": ""}


## Pull the target out of a request line such as `GET /abc?code=1 HTTP/1.1`.
static func _request_target(request_line: String) -> String:
	var parts := request_line.split(" ", false)
	return "" if parts.size() < 2 else parts[1]


static func _query_params(query: String) -> Dictionary:
	var out := {}
	for pair: String in query.split("&", false):
		var split := pair.find("=")
		if split < 0:
			out[pair.uri_decode()] = ""
		else:
			out[pair.substr(0, split).uri_decode()] = \
					pair.substr(split + 1).uri_decode()
	return out


func _respond(peer: StreamPeerTCP, status: int, body: String) -> void:
	var reason := "OK"
	match status:
		400:
			reason = "Bad Request"
		404:
			reason = "Not Found"
	var payload := body.to_utf8_buffer()
	# Content-Length rather than a chunked body, and an explicit close, so the
	# browser renders the page immediately instead of waiting on the socket.
	var head := ("HTTP/1.1 %d %s\r\n"
			+ "Content-Type: text/html; charset=utf-8\r\n"
			+ "Content-Length: %d\r\n"
			+ "Cache-Control: no-store\r\n"
			+ "Connection: close\r\n\r\n") % [status, reason, payload.size()]
	peer.put_data(head.to_utf8_buffer() + payload)
	peer.disconnect_from_host()


## The page the player is left looking at in their browser.
##
## `detail` can carry a message from the provider, so it is escaped -- this is
## the one place where text the game did not write ends up inside markup.
static func _page(heading: String, detail: String) -> String:
	return ("<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\">"
			+ "<title>Frame Purrfect</title></head>"
			+ "<body style=\"background:#15151c;color:#e8e8ef;"
			+ "font:16px/1.6 system-ui,sans-serif;text-align:center;padding:4rem 1rem\">"
			+ "<h1 style=\"color:#ffd166;font-size:1.6rem\">%s</h1><p>%s</p>"
			+ "</body></html>") % [heading.xml_escape(), detail.xml_escape()]


## A short URL-safe random string.
static func _random_token() -> String:
	return Marshalls.raw_to_base64(Crypto.new().generate_random_bytes(9)) \
			.replace("+", "-").replace("/", "_")


static func _failed(message: String) -> Dictionary:
	return {"ok": false, "code": "", "error": message}
