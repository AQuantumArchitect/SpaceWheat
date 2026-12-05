extends SceneTree

## freed_farm_probe.gd — get_active_farm() on a freed farm must read as null (#222).
##   godot --headless --audio-driver Dummy --script tests/freed_farm_probe.gd
## tests/test_freed_farm.py runs it.


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var gsm = get_root().get_node_or_null("GameStateManager")
	if gsm == null:
		print("FREED " + JSON.stringify({"check": "gsm_missing"}))
		quit(1)
		return
	var farm := Node.new()
	gsm.active_farm = farm
	var live_ok: bool = gsm.get_active_farm() == farm
	farm.free()
	var got = gsm.get_active_farm()
	print("FREED " + JSON.stringify({"check": "freed", "live_ok": live_ok,
		"is_null": got == null, "cleared": gsm.active_farm == null}))
	quit(0)
