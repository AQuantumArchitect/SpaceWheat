extends "res://tests/smoke_test_base.gd"

## The step list and the row follow story progress: Deals joins at the contracts step (the
## offered-but-unaccepted step counts), and the right arrow lands on it once open; the
## neighborhood graph joins the Captain's list at village_stirs. Also pins the Arc's glyph.

const UIProgressionScript = preload("res://UI/Core/UIProgression.gd")
const MenuRegistryScript = preload("res://UI/Core/MenuRegistry.gd")
const ToolConfigScript = preload("res://Core/GameState/ToolConfig.gd")


class QMStub:
	extends Node
	var active_quests: Dictionary = {}
	var story_offers: Dictionary = {}


class ShellStub:
	extends Node
	var quest_manager: Node = null
	func show_hint(_text: String, _importance: int = 1, _path: String = "", _route: String = "") -> void:
		pass


class FarmStub:
	extends Node
	var story_flags_fired: Dictionary = {}
	# MusicManager polls the active farm every frame; a stub without this
	# property spams script errors from its fallback probe.
	var terminal_pool = null
	var economy = null
	var grid = null
	var faction_density = null


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("\n=== Menu row progression smoke ===")
	_check(str(MenuRegistryScript.PAGES["controls/arc"].glyph) == "📜", "the Arc page's glyph is the scroll")

	var gsm = root.get_node_or_null("/root/GameStateManager")
	if gsm == null:
		_fail("GameStateManager autoload available")
		_finish("Menu row progression smoke")
		return

	# A farm with flags present (empty dict) — without one, the progression
	# tables fail OPEN and every gate reads unlocked.
	var farm := FarmStub.new()
	root.add_child(farm)
	var prev_farm = gsm.active_farm
	gsm.active_farm = farm
	var prev_hat: String = ToolConfigScript.get_current_frame()
	ToolConfigScript.current_frame = "captain"

	var qm := QMStub.new()
	root.add_child(qm)
	var shell := ShellStub.new()
	shell.quest_manager = qm
	shell.add_to_group("player_shell")
	root.add_child(shell)

	var stack := OverlayStackManager.new()
	var om := OverlayManager.new()
	var layer := Control.new()
	var board := QuestBoard.new()
	board.visible = false
	for node in [stack, om, layer]:
		root.add_child(node)
	layer.add_child(board)
	om.set_overlay_stack(stack)
	om.quest_board = board
	om._create_overlays(layer)
	var row := MenuSelectionRow.new()
	root.add_child(row)
	row.set_overlay_manager(om)

	qm.active_quests = {0: {"category": "TUTORIAL", "tutorial_step": 0}}
	_check(UIProgressionScript.current_tutorial_step() == 0, "step 0 reads from active_quests")
	_check("quests/deals" not in om.step_list(), "Deals is not stepped during step 0", str(om.step_list()))
	om.show_page("controls/arc")
	_check(om.page_beside(1) != "quests/deals", "the right arrow skips it", om.page_beside(1))
	om.close_all_overlays()

	qm.active_quests = {7: {"category": "TUTORIAL", "tutorial_step": 3}}
	_check("quests/deals" not in om.step_list(), "Deals is still locked one step before contracts",
		str(om.step_list()))
	qm.active_quests = {7: {"category": "TUTORIAL", "tutorial_step": 4}}
	_check(UIProgressionScript.current_tutorial_step() == 4, "step 4 reads from active_quests")
	_check("quests/deals" in om.step_list(), "Deals joins at the contracts step", str(om.step_list()))
	om.show_page("controls/arc")
	row.refresh_progression()
	for id in row._entry_by_id:
		if int(row._entry_by_id[id].get("step", 0)) == 1:
			row._on_button_selected(id)
			break
	_check(om.page_id() == "quests/deals", "the row's right arrow lands on it once open", om.page_id())
	om.close_all_overlays()

	_check("neighborhood_graph" not in om.step_list(), "the graph is not stepped before village_stirs")
	farm.story_flags_fired = {"village_stirs": true}
	_check("neighborhood_graph" in om.step_list(), "it joins at village_stirs", str(om.step_list()))

	gsm.active_farm = prev_farm
	ToolConfigScript.current_frame = prev_hat
	_finish("Menu row progression smoke")
