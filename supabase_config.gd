class_name SupabaseConfig
extends RefCounted
## Which backend the game talks to, and the key it identifies itself with.
##
## Running from the editor uses the local stack (`supabase start`), so day-to-day
## development never spends the hosted project's free-tier allowance. Exported
## builds use the hosted project. Flip `TARGET` to override that.
##
## Both keys below are committed on purpose. They are *publishable*: they name
## the project, they are meant to ship inside clients, and anyone who unpacks
## the game's .pck would read them out in seconds. Neither grants anything by
## itself -- `runs` is readable only by signed-in players and writable only
## through submit_run(), which validates server-side. The keys that must never
## enter this repo are `service_role` / `SECRET_KEY`, which bypass RLS.

enum Target {
	## Local when run from the editor, hosted when exported.
	AUTO,
	LOCAL,
	CLOUD,
}

const TARGET := Target.AUTO

## `supabase start` prints these, and they are identical on every machine --
## the local stack ships a fixed demo keypair rather than generating one.
const LOCAL_URL := "http://127.0.0.1:54321"
const LOCAL_ANON_KEY := "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0"

const CLOUD_URL := "https://lssqjsrxvmqdbdhqgqfg.supabase.co"
const CLOUD_ANON_KEY := "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imxzc3Fqc3J4dm1xZGJkaHFncWZnIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTcyNzUzMjcsImV4cCI6MjExMjg1MTMyN30.S7PB9bOUGll4mDSUSPUL4esUNVJ8SH03KKFjiD0n0os"


static func use_local() -> bool:
	match TARGET:
		Target.LOCAL:
			return true
		Target.CLOUD:
			return false
		_:
			# True when playing from the editor, false in any exported build.
			return OS.has_feature("editor")


static func url() -> String:
	return LOCAL_URL if use_local() else CLOUD_URL


static func anon_key() -> String:
	return LOCAL_ANON_KEY if use_local() else CLOUD_ANON_KEY


## Name of the current target, for logs and the sign-in screen's footer.
static func target_name() -> String:
	return "local" if use_local() else "cloud"


static func is_configured() -> bool:
	return not url().is_empty() and not anon_key().is_empty()
