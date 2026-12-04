extends SceneTree


class ChargeFixture extends ControlsOverlay:
	var quest: Dictionary

	func _charge_rows() -> Array:
		return [quest]

	func _arc_quest_manager():
		return null

	func render_charge() -> VBoxContainer:
		_body_box = VBoxContainer.new()
		_build_charge_body()
		return _body_box


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var flags: Array = JSON.parse_string(FileAccess.get_file_as_string("res://Core/Quests/data/story_flags.json"))
	var timber: Dictionary = {}
	for flag in flags:
		if flag.get("id") == "lumber_flows":
			timber = flag["arc_quest"].duplicate(true)
			break
	var hint := str(timber.get("hint", ""))
	var default_hint := InputBindingRegistry.render(hint)
	var test_bindings := {"board": KEY_F6, "biome_1": KEY_F7, "action_r": KEY_F8, "biome_2": KEY_F9}
	var rebound_hint := InputBindingRegistry.render(hint, test_bindings)
	var active_cue := IntroVoice.quest_detail(timber)
	var reap_event := InputEventKey.new()
	reap_event.keycode = KEY_SPACE
	reap_event.pressed = true
	reap_event.ctrl_pressed = true
	reap_event.shift_pressed = true
	var reap_routed := VerbGrammar.is_reap_chord(reap_event)
	reap_event.keycode = KEY_F

	var overlay := ChargeFixture.new()
	overlay.quest = timber
	timber["status"] = "ready"
	var ready_card := overlay.render_charge()
	var claim := ready_card.get_node_or_null("ChargeFooterClaim") as Label
	var ok := (
		"board [C]" in default_hint and "Market [Y]" in default_hint
		and "Deliver [R] on Commitments [U]" in default_hint
		and "board [F6]" in rebound_hint and "Market [F7]" in rebound_hint
		and "Deliver [F8] on Commitments [F9]" in rebound_hint
		and active_cue == default_hint
		and SurfaceGraph.tab_key("X/charge") == InputBindingRegistry.key_label("charge")
		and reap_routed and not VerbGrammar.is_reap_chord(reap_event)
		and VerbGrammar.reap_chord() == "Ctrl+Shift+Space"
		and claim != null and claim.text == "[R] Claim"
		and not _contains_label(ready_card, "Millwright contracts")
	)
	ready_card.free()
	overlay.free()
	if not ok:
		push_error("Unexpected Timber Teaching cues: %s / %s" % [default_hint, rebound_hint])
		quit(1)
		return
	print("Key hint smoke passed")
	quit()


func _contains_label(node: Node, phrase: String) -> bool:
	if node is Label and phrase in node.text:
		return true
	for child in node.get_children():
		if _contains_label(child, phrase):
			return true
	return false
