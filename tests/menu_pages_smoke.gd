extends "res://tests/smoke_test_base.gd"

## One host: every page opens through OverlayManager.show_page, on the real stack and the
## real overlays. Also the doors that go through it (routes, the board doors, the Network
## page's R), the lock line, the worn hat's step list and the Ace's time page.

const OverlayManagerScript = preload("res://UI/Managers/OverlayManager.gd")
const OverlayStackScript = preload("res://UI/Managers/OverlayStackManager.gd")
const MenuRegistryScript = preload("res://UI/Core/MenuRegistry.gd")
const ToolConfigScript = preload("res://Core/GameState/ToolConfig.gd")


class QMStub:
	extends Node
	var active_quests: Dictionary = {}
	var story_offers: Dictionary = {}


class ShellStub:
	extends Node
	var quest_manager: Node = null
	var overlay_manager: Node = null
	var hints: Array = []
	func show_hint(text: String, _importance: int = 1, _path: String = "", _route: String = "") -> void:
		hints.append(text)


class FarmStub:
	extends Node
	var story_flags_fired: Dictionary = {}
	var terminal_pool = null


class TimeFarmStub:
	extends Node
	var grid = null
	var past := false
	var seeks: Array = []
	var nows := 0
	func time_marks() -> Array:
		return [{"t": 5.0, "kind": "story", "label": "older mark"},
				{"t": 75.0, "kind": "strike", "label": "newer mark"}]
	func is_past() -> bool:
		return past
	func transport_seek(t: float) -> void:
		seeks.append(t)
		past = true
	func transport_now() -> void:
		nows += 1
		past = false


class BiomeStub:
	extends Node
	func get_biome_type() -> String:
		return "Village"


class GridStub:
	extends RefCounted
	var biome: Node = null
	func get_biome(_name):
		return biome


class GraphFarmStub:
	extends Node
	var grid = null


var om: Node
var stack: Node
var base: Control
var shell: ShellStub


func _init() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _build() -> void:
	stack = OverlayStackScript.new()
	root.add_child(stack)
	base = Control.new()
	root.add_child(base)
	stack.push_base(base)
	om = OverlayManagerScript.new()
	root.add_child(om)
	om.set_overlay_stack(stack)
	var layer := Control.new()
	root.add_child(layer)
	var board := QuestBoard.new()
	board.visible = false
	layer.add_child(board)
	om.quest_board = board
	var microscope := BiomeInspectorOverlay.new()
	layer.add_child(microscope)
	om.biome_inspector = microscope
	om._create_overlays(layer)
	var menu := EscapeMenu.new()
	menu.deactivate()
	layer.add_child(menu)
	om.register_overlay("escape_menu", menu)


func _run() -> void:
	var gsm = root.get_node_or_null("/root/GameStateManager")
	if gsm == null:
		_fail("GameStateManager autoload available")
		_finish("Menu pages smoke")
		return
	var prev_farm = gsm.active_farm
	gsm.active_farm = null  # no farm: every page is unlocked
	var prev_hat: String = ToolConfigScript.get_current_frame()
	ToolConfigScript.current_frame = "captain"
	var qm := QMStub.new()
	root.add_child(qm)
	shell = ShellStub.new()
	shell.quest_manager = qm
	shell.add_to_group("player_shell")
	root.add_child(shell)
	_build()
	shell.overlay_manager = om
	await _frames(3)

	_hat_lists()
	_every_page_opens()
	_titles_follow_the_page()
	_title_survives_a_graph_rebuild()
	_routes_land_on_pages()
	_network_r_opens_scoped_deals()
	_time_page()
	_locked_pages_and_step_list(gsm, qm)

	om.close_all_overlays()
	gsm.active_farm = prev_farm
	ToolConfigScript.current_frame = prev_hat
	_finish("Menu pages smoke")


func _hat_lists() -> void:
	for hat in ToolConfigScript.FRAME_IDS:
		var pages: Array = MenuRegistryScript.pages_for_hat(hat)
		var second := "quests/deals" if hat == "merchant" else "controls/arc"
		_check(pages[0] == "play" and pages[1] == second, "%s: the farm, then %s" % [hat, second], str(pages))
		for page in MenuRegistryScript.SHARED_PAGES:
			_check(pages.count(page) == 1, "%s lists %s once" % [hat, page])


func _every_page_opens() -> void:
	_check(om.page_id() == "play", "an empty stack is the farm")
	for page in MenuRegistryScript.PAGES:
		var reg: String = MenuRegistryScript.page_overlay(page)
		var frame: String = MenuRegistryScript.page_frame(page)
		var opened: bool = om.show_page(page)
		var top = stack.get_top()
		_check(opened and top == om.overlays.get(reg), "%s opens %s" % [page, reg])
		if frame != "":
			_check(str(top.frame_id) == frame, "%s is on its frame" % page, str(top.frame_id))
		_check(stack.size() == 2 and om.page_id() == page, "%s is the one page open" % page,
				"size %d page_id %s" % [stack.size(), om.page_id()])
		_check(om.show_page(page) and om.page_id() == page, "%s stays open when asked again" % page)
	_check(not om.show_page("nowhere"), "an unknown id is refused")
	var before: String = om.page_id()
	_check(not om.show_page("escape_menu/run") and not om.show_page("escape_menu"),
			"the system menu is not a page")
	_check(om.page_id() == before, "a refusal leaves the page alone")
	om.close_all_overlays()
	om.open_overlay("escape_menu")
	_check(om.page_id() == "", "the system menu on top has no page id")
	om.close_all_overlays()


func _title_of(reg: String) -> String:
	return str(om.overlays[reg].panel_title)


func _titles_follow_the_page() -> void:
	om.show_page("controls/arc")
	_check(_title_of("controls") == "Captain · Arc", "the title names hat and page", _title_of("controls"))
	om.overlays["controls"].show_page("guide")
	_check(_title_of("controls") == "Captain · Guide", "a tab change inside the page retitles it",
			_title_of("controls"))
	om.show_page("atlas/hints")
	om.overlays["atlas"].show_page("affinity")
	_check(om.page_id() == "atlas/affinity" and _title_of("atlas") == "Captain · Affinity",
			"the atlas announces its frame change", _title_of("atlas"))
	om.close_all_overlays()
	ToolConfigScript.current_frame = "druid"
	om.toggle_overlay("controls")
	_check(_title_of("controls") == "Druid · Guide", "a door that is not show_page titles the page too",
			_title_of("controls"))
	om.close_all_overlays()
	ToolConfigScript.current_frame = "captain"


## A redraw of an open page leaves the host's title alone.
func _title_survives_a_graph_rebuild() -> void:
	om.show_page("neighborhood_graph")
	var page = om.overlays["neighborhood_graph"]
	var biome := BiomeStub.new()
	root.add_child(biome)
	var farm := GraphFarmStub.new()
	root.add_child(farm)
	farm.grid = GridStub.new()
	farm.grid.biome = biome
	page.farm = farm
	page._on_biome_icons_changed("Village")
	_check(page._view._graph != null, "the rebuild drew the Village graph")
	_check(_title_of("neighborhood_graph") == "Captain · Neighborhood graph",
			"a graph rebuild keeps the host's title", _title_of("neighborhood_graph"))
	page.farm = null
	om.close_all_overlays()


func _routes_land_on_pages() -> void:
	om.open_event_home(MenuRegistryScript.PAGE_ARC)
	_check(om.page_id() == "controls/arc", "the Arc route opens the Arc", om.page_id())
	_check(om.is_event_home_open(MenuRegistryScript.PAGE_ARC), "the Arc is reported open")
	_check(not om.is_event_home_open("commitments:7") and not om.is_event_home_open("controls/guide"),
			"and nothing else is")
	om.open_event_home("commitments:7")
	_check(om.page_id() == "quests/deals", "a commitments route lands on Deals", om.page_id())
	_check(om.is_event_home_open("commitments_history"), "a commitments route reads Deals as open")
	_check(not om.is_event_home_open("supply:🧺"), "a supply walk is never 'already there'")
	var board = om.overlays["quests"]
	om.open_board_on_commitments(-1, "history")
	_check(board._deals_view == "history", "the history door opens History")
	om.show_page("quests/deals")
	_check(board._deals_view == "open", "asking for Deals lands on the live deals")
	om.show_page("controls/guide")
	om.open_board_on_supply("🧺")
	_check(om.page_id() == "quests/deals" and stack.size() == 2, "the supply door lands on Deals", om.page_id())
	om.close_all_overlays()


func _network_r_opens_scoped_deals() -> void:
	om.show_page("inspector/network")
	var net = om.overlays["inspector"]
	net._network_edges = [{"a": "StarterForest", "b": "Village"}]
	net._network_selected = 0
	net._update_action_labels()
	_check(net.handle_action("R") and om.page_id() == "quests/deals", "the Network page's R opens Deals",
			om.page_id())
	var board = om.overlays["quests"]
	_check(board._pair_a_name == "StarterForest" and board._pair_b_name == "Village",
			"scoped to the selected pair", "%s x %s" % [board._pair_a_name, board._pair_b_name])
	om.close_all_overlays()


func _time_page() -> void:
	var farm := TimeFarmStub.new()
	root.add_child(farm)
	om.farm = farm
	ToolConfigScript.current_frame = "ace"
	_check(om.show_page("time"), "the time page opens")
	om.farm = null
	var page = om.overlays["time"]
	_check(_title_of("time") == "Ace · Time", "titled for the Ace", _title_of("time"))
	_check(page.reads_live_state == false, "the past does not veil it")
	var lines: Array = page._rows_box.get_children()
	_check(lines.size() == 2, "one row per mark", "%d" % lines.size())
	_check(lines.size() == 2 and "newer mark" in lines[0].text() and "older mark" in lines[1].text()
			and "1:15" in lines[0].text(), "newest first, with its clock")
	_check(page.get_action_labels().get("F") == "—", "F has nothing to do in the present")
	page.handle_action("R")
	_check(farm.seeks == [75.0], "R seeks the selected mark", str(farm.seeks))
	_check(page.get_action_labels().get("F") == "Now", "F returns once in the past")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_H
	page.handle_input(key)
	page.handle_action("R")
	_check(farm.seeks == [75.0, 5.0], "H picks the second row", str(farm.seeks))
	page.handle_action("F")
	_check(farm.nows == 1 and not farm.past, "F returns to now")
	om.close_all_overlays()
	ToolConfigScript.current_frame = "captain"


func _locked_pages_and_step_list(gsm, qm) -> void:
	_check(not RuntimeEnv.flag("RIG_UNLOCK_ALL", false), "the unlock bypass is off")
	var farm := FarmStub.new()
	root.add_child(farm)
	gsm.active_farm = farm
	qm.active_quests = {0: {"category": "TUTORIAL", "tutorial_step": 0}}
	shell.hints.clear()
	_check(not om.show_page("atlas/lexicon"), "a locked page is refused")
	_check(om.page_id() == "play", "and nothing opens")
	_check(shell.hints.size() == 1 and "🔒" in str(shell.hints[0]), "with one lock line", str(shell.hints))
	_check(om.step_list() == ["play", "controls/arc", "controls/guide"], "the Captain at step 0",
			str(om.step_list()))
	qm.active_quests = {0: {"category": "TUTORIAL", "tutorial_step": 1}}
	_check(om.step_list() == ["play", "controls/arc", "quests/deals", "controls/guide"],
			"Deals joins at step 1", str(om.step_list()))
