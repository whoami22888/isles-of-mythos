class_name IslesNotifications
extends RefCounted
## Push / local reminder hooks (stub). Nothing is shown or sent yet: Firebase
## Cloud Messaging needs Shane's Firebase project and an Android notification
## plugin (see docs/design/retention.md). The hooks record what would be
## scheduled so the game logic, tests and the server token route are ready.

static var scheduled: Array = []
static var push_token := ""

## Called by the game when something worth a reminder happens.
static func schedule(id: String, seconds: float, title: String, body: String) -> void:
	cancel(id)
	scheduled.append({"id": id, "at": Time.get_unix_time_from_system() + seconds, "title": title, "body": body})

static func cancel(id: String) -> void:
	scheduled = scheduled.filter(func(r: Dictionary) -> bool: return r["id"] != id)

## Plan the standard reminders after a session (mirrors server plannedReminders).
static func plan_session_end(retention: IslesRetention, store: IslesStore) -> void:
	if retention and retention.claimed_today:
		schedule("login", 20.0 * 3600.0, "Your daily chest is ready", "Tide-Puck found something on the beach.")
	if store:
		for b in store.boosts:
			var left := float(store.boosts[b]) - Time.get_unix_time_from_system()
			if left > 600.0:
				schedule("boost." + str(b), left - 600.0, "Boost ending soon", "Your boost runs out in 10 minutes.")

## When a push plugin supplies an FCM token, hand it to the server.
static func register_with_server(retention: IslesRetention) -> void:
	if push_token.is_empty() or retention == null or not retention.live:
		return
	retention.send_json(HTTPClient.METHOD_POST, "/push/register", {"platform": "android", "token": push_token})
