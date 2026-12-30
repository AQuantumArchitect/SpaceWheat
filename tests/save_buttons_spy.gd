extends "res://Core/GameState/SessionLifecycle.gd"

## Stand-in lifecycle for save_buttons_probe.gd: counts the quit and the restart the save
## buttons ask for, and does neither. Loaded after boot, since its base names autoloads.

var quits := 0
var restarts := 0


func request_application_quit(_reset_singletons: bool = true) -> void:
	quits += 1


func request_restart() -> void:
	restarts += 1
