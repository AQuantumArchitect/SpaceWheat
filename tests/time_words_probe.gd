extends SceneTree
## The words about time: the guide page names the transport and the Captain's verbs on the
## keys the hat table gives them, and the banner names the way out of the past first.

class PastFarm extends Node:
	func is_past() -> bool:
		return true

var _failed := 0
var _passed := 0


func _check(ok: bool, what: String, got: String = "") -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		print("FAIL ", what, " — ", got)


func _text_of(node: Node) -> String:
	var out := ""
	if node is Label or node is RichTextLabel:
		out += str(node.text) + "\n"
	for child in node.get_children():
		out += _text_of(child)
	return out


func _page(overlay, section: String) -> String:
	for child in overlay._body_box.get_children():
		overlay._body_box.remove_child(child)
		child.free()
	overlay.call(section)
	return _text_of(overlay._body_box)


func _key(action: String) -> String:
	var tools = load("res://Core/GameState/ToolConfig.gd")
	return str(tools.verb_key(tools.hat_for_action(action), action))


func _initialize() -> void:
	await process_frame
	var overlay = load("res://UI/Overlays/ControlsOverlay.gd").new()
	root.add_child(overlay)
	await process_frame
	var tools := _page(overlay, "_guide_four_tools")
	_check(tools.contains("%s=back through the record" % _key("play_back")), "the Ace row names Back", tools)
	_check(tools.contains("%s=play (with time running, Fast-Fwd)" % _key("play_forward")), "the Ace row names Play", tools)
	for pair in [["ascend", "up a graph"], ["chart", "chart the icon under the cursor"],
			["cull", "cull the icon"], ["inject_icon", "grow an icon"]]:
		_check(_key(pair[0]) != "" and tools.contains("%s=%s" % [_key(pair[0]), pair[1]]),
				"the Captain row names %s on its key" % pair[0], tools)
	var loop := _page(overlay, "_guide_core_loop")
	_check(loop.contains("%s / %s" % [_key("play_back"), _key("play_forward")])
			and loop.contains("Back / Play (Ace)"), "the core loop has the Back / Play row", loop)
	var quick := _page(overlay, "_guide_quick_reference")
	_check(not quick.contains("sim pauses as side-effect"), "E is not said to pause on every hat", quick)

	var gsm = root.get_node("/root/GameStateManager")
	var farm := PastFarm.new()
	root.add_child(farm)
	var prev = gsm.active_farm
	gsm.active_farm = farm
	var guide = load("res://Core/Campaign/Guide.gd")
	var step: Dictionary = guide.next_step()
	gsm.active_farm = prev
	_check(str(step.get("why", "")) == "now", "in the past the first step is the way back", str(step))
	var keys: Array = step.get("keys", [])
	_check(not keys.is_empty() and str(keys.back()) == _key("play_forward"),
			"its last key is Play", str(step))
	_check(str(step.get("text", "")).contains("back to now"), "it says where it leads", str(step))
	print("Time words probe: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
