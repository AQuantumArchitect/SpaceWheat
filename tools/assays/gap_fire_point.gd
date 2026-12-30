extends SceneTree
## Where the gap bar of island_free actually fires: bisect the real
## QuestMath.soft_gate_inv score against FLAG_FIRE_THRESHOLD (0.85), alone and
## inside smooth_and with the other two bars at 1.0.
##   godot --headless --script tools/assays/gap_fire_point.gd
func _init() -> void:
	var QM = load("res://Core/Quests/QuestMath.gd")
	for mode in ["alone", "with_two_other_bars_at_1"]:
		var lo := 0.3
		var hi := 0.7
		for i in range(60):
			var mid := 0.5 * (lo + hi)
			var s: float = QM.soft_gate_inv(mid, 0.55, 0.03)
			var score: float = s if mode == "alone" else QM.smooth_and([s, 1.0, 1.0])
			if score >= 0.85:
				lo = mid
			else:
				hi = mid
		print("FIRE " + mode + " gap<=" + str(lo))
	quit(0)
