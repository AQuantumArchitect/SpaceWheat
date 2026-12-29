extends "res://tests/smoke_test_base.gd"

## One host: every page opens through OverlayManager.show_page, on the real stack and the
## real overlays. Also the doors that go through it (routes, the board doors, the Network
## page's R), the lock line, the worn hat's step list and the Ace's time page. Then the same
## pages walked on a real PlayerShell by the two step keys, the menu row and the pager.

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
	var time_history := FieldHistory.new()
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
	gsm.active_farm = null
	for node in [shell, om, stack, base, qm]:
		node.queue_free()
	await _frames(3)
	await _shell_steps()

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


## The alpha of the thickest ground a page paints over what is behind it.
func _ground_alpha(node: Node) -> float:
	var alpha := 0.0
	if node is CanvasItem and not node.visible:
		return alpha
	if node is ColorRect:
		alpha = node.color.a
	elif node is PanelContainer or node is Panel:
		var style = node.get_theme_stylebox("panel")
		if style is StyleBoxFlat:
			alpha = style.bg_color.a
	for child in node.get_children():
		alpha = maxf(alpha, _ground_alpha(child))
	return alpha


func _time_page() -> void:
	var farm := TimeFarmStub.new()
	root.add_child(farm)
	# The drawn graph was attended from 70 s to 76 s; the story mark at 5 s is unmeasured.
	farm.time_history.drawn_graph = "G"
	for t in [70.0, 70.02]:
		farm.time_history.record("G", t, {"0": {"north": "🌾"}})
	farm.time_history.record("Other", 5.0, {"0": {"north": "🌾"}})
	_check(MenuRegistryScript.pages_for_hat("ace").has("time"), "the Ace lists the time page")
	for hat in ToolConfigScript.FRAME_IDS:
		if hat != "ace":
			_check(not MenuRegistryScript.pages_for_hat(hat).has("time"), "%s does not" % hat)
	om.farm = farm
	ToolConfigScript.current_frame = "ace"
	_check(om.show_page("time"), "the time page opens")
	om.farm = null
	var page = om.overlays["time"]
	_check(_title_of("time") == "Ace · Time", "titled for the Ace", _title_of("time"))
	_check(page.reads_live_state == false, "the past does not veil it")
	_check(_ground_alpha(page) <= 0.4, "the field shows behind it", str(_ground_alpha(page)))
	_check(not page.is_transparent_overlay if "is_transparent_overlay" in page else true,
			"it keeps its own keys")
	var lines: Array = page._rows_box.get_children()
	_check(lines.size() == 2, "one row per mark", "%d" % lines.size())
	_check(lines.size() == 2 and "newer mark" in lines[0].text() and "older mark" in lines[1].text()
			and "1:15" in lines[0].text(), "newest first, with its clock")
	# the strike at 75 s is past the last frame: a strike is measured all the same
	_check(lines.size() == 2 and not lines[0].text().ends_with("?")
			and lines[0].modulate != TimePage.DARK_ROW, "the strike row is lit", lines[0].text())
	_check(lines.size() == 2 and lines[1].text().ends_with("?") and lines[1].modulate == TimePage.DARK_ROW,
			"an unmeasured story mark is a dark row", lines[1].text())
	# a reading on the graph on screen lights it, without reopening the page
	farm.time_history.frames["G"].push_front({"t": 5.0, "join": false, "rows": {"0": {}}})
	page._process(0.0)
	lines = page._rows_box.get_children()
	_check(not lines[1].text().ends_with("?") and lines[1].modulate != TimePage.DARK_ROW,
			"the record lights the row", lines[1].text())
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
	om.show_page("controls/guide")
	_check(_ground_alpha(om.overlays["controls"]) >= 0.9, "another page still covers the field",
			str(_ground_alpha(om.overlays["controls"])))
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
	qm.active_quests = {0: {"category": "TUTORIAL", "tutorial_step": 3}}
	_check(om.step_list() == ["play", "controls/arc", "controls/guide"], "no Deals at step 3",
			str(om.step_list()))
	qm.active_quests = {0: {"category": "TUTORIAL", "tutorial_step": 4}}
	_check(om.step_list() == ["play", "controls/arc", "quests/deals", "controls/guide"],
			"Deals joins at step 4", str(om.step_list()))

# ---------------------------------------------------------------- the step keys, on the shell

const GraphScript = preload("res://Core/Campaign/SurfaceGraph.gd")

var real: Node


func _press(code: Key, echo := false, ctrl := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	event.echo = echo
	event.ctrl_pressed = ctrl
	real._input(event)


func _tap(control: Control) -> void:
	var touch := InputEventScreenTouch.new()
	touch.pressed = false
	# gui_input delivers positions local to the control; ClickableText hit-tests them.
	touch.position = control.size * 0.5
	await process_frame
	control.gui_input.emit(touch)


func _shell_steps() -> void:
	real = load("res://UI/PlayerShell.tscn").instantiate()
	root.add_child(real)
	await _frames(4)
	real._farm_attached = true
	om = real.overlay_manager
	stack = real.overlay_stack
	_check(om != null and stack != null, "the shell mounted its host")
	_each_hat_walks_its_list()
	_no_letter_opens_and_no_tab_key_turns()
	_escape_and_system_stay_apart()
	await _row_and_pager_step_like_keys()
	_pushing_again_connects_once()
	_routes_off_the_list()
	_graph_walks_the_lists()
	_spotlight_finds_the_arrows()
	await _arrows_are_touchable()
	om.close_all_overlays()
	ToolConfigScript.current_frame = "captain"
	real.queue_free()
	await _frames(2)


func _each_hat_walks_its_list() -> void:
	for hat in ToolConfigScript.FRAME_IDS:
		ToolConfigScript.current_frame = hat
		om.close_all_overlays()
		var want: Array = MenuRegistryScript.pages_for_hat(hat)
		_check(om.step_list() == want, "%s: with no flags to lock them, every page is stepped" % hat,
				str(om.step_list()))
		var seen: Array = []
		for _i in range(want.size()):
			_press(KEY_PERIOD)
			seen.append(om.page_id())
		var ahead: Array = want.slice(1)
		ahead.append("play")
		_check(seen == ahead, "%s: period visits its pages in order, then the farm" % hat, str(seen))
		seen = []
		for _i in range(want.size()):
			_press(KEY_COMMA)
			seen.append(om.page_id())
		var back: Array = want.slice(1)
		back.reverse()
		back.append("play")
		_check(seen == back, "%s: comma walks them back" % hat, str(seen))
	ToolConfigScript.current_frame = "captain"
	for code in [KEY_PERIOD, KEY_COMMA]:
		_press(code, true)
		_press(code, false, true)
	_check(om.page_id() == "play" and stack.size() == 1, "a repeat or a chord steps nowhere", om.page_id())


func _no_letter_opens_and_no_tab_key_turns() -> void:
	om.close_all_overlays()
	for code in [KEY_X, KEY_C, KEY_V, KEY_B, KEY_N, KEY_M, KEY_BRACKETLEFT]:
		_press(code)
		_check(stack.size() == 1, "%s on the farm opens nothing" % OS.get_keycode_string(code),
				om.page_id())
		om.close_all_overlays()
	for page in MenuRegistryScript.PAGES:
		om.show_page(page)
		for code in [KEY_T, KEY_Y, KEY_U, KEY_I, KEY_O, KEY_P, KEY_BRACKETLEFT, KEY_BRACKETRIGHT]:
			_press(code)
			if MenuRegistryScript.is_transparent(page) and om.page_id() != page:
				om.show_page(page)  # field keys pass through the microscope
				continue
			_check(om.page_id() == page, "%s leaves %s where it is" % [OS.get_keycode_string(code), page],
					om.page_id())
	om.close_all_overlays()


func _escape_and_system_stay_apart() -> void:
	om.show_page("controls/guide")
	_press(KEY_ESCAPE)
	_check(om.page_id() == "play", "Escape on a page returns to the farm", om.page_id())
	_press(KEY_ESCAPE)
	var menu = om.overlays["escape_menu"]
	_check(stack.get_top() == menu, "Escape on the farm opens the system menu")
	for code in [KEY_PERIOD, KEY_COMMA]:
		_press(code)
		_check(stack.get_top() == menu and om.page_id() == "", "a step key leaves the system menu be")
	_check(menu.find_child("MenuPages", true, false) == null, "the system menu has no pager")
	om.close_all_overlays()
	_press(KEY_Z)
	_check(stack.get_top() == menu, "Z opens the system menu")
	om.close_all_overlays()


func _row_and_pager_step_like_keys() -> void:
	var row = real.menu_row
	_check(row != null, "the shell has a menu row")
	row.visible = true
	om.show_page("controls/arc")
	om.close_all_overlays()
	await _frames(2)
	_check(row.buttons.size() == 4, "farm, two arrows, system", str(row.buttons.size()))
	var next_chip: Control = row.get_button_pulse_target(".")
	var prev_chip: Control = row.get_button_pulse_target(",")
	_check(next_chip != null and next_chip.text == "›" and prev_chip != null and prev_chip.text == "‹",
			"the step keys name the arrows")
	_check(row.get_button_pulse_target("Z") != null and row.get_button_pulse_target("X") == null,
			"Z names the system chip; no letter names a page")
	row._on_button_selected(2)
	_check(om.page_id() == "controls/arc", "the row's right arrow steps forward", om.page_id())
	await _frames(2)
	var arc = stack.get_top()
	_check(arc.pager_arrow(1) != null and arc.pager_arrow(-1) != null, "the page carries its arrows")
	await _tap(arc.pager_arrow(1))
	_check(om.page_id() == "quests/deals" and stack.size() == 2, "the panel's right arrow steps like a key",
			om.page_id())
	await _tap(stack.get_top().pager_arrow(-1))
	_check(om.page_id() == "controls/arc", "and the left arrow steps back", om.page_id())
	await _frames(2)
	row._on_button_selected(1)
	_check(om.page_id() == "play", "the row's left arrow from the first page is the farm", om.page_id())


## The shell re-hears a push of an overlay it already watches: one connection, however often.
func _pushing_again_connects_once() -> void:
	om.close_all_overlays()
	var page = om.overlays["controls"]
	for _i in range(3):
		stack.push(page)
	var mine := 0
	for link in page.action_labels_changed.get_connections():
		if link["callable"] == Callable(real, "_refresh_flatten_label"):
			mine += 1
	_check(mine == 1, "three pushes leave the shell one connection to the chips", str(mine))
	om.close_all_overlays()


func _routes_off_the_list() -> void:
	ToolConfigScript.current_frame = "captain"
	om.open_event_home("controls/story")
	_check(om.page_id() == "controls/story", "a toast route opens a page the worn hat does not list",
			om.page_id())
	_press(KEY_PERIOD)
	_check(om.page_id() == "controls/arc", "and the next step is the hat's first page", om.page_id())
	om.close_all_overlays()


func _graph_walks_the_lists() -> void:
	for hat in ToolConfigScript.FRAME_IDS:
		ToolConfigScript.current_frame = hat
		om.close_all_overlays()
		var arc: Array = GraphScript.path("controls/arc", "field")
		var deals: Array = GraphScript.path("quests/deals", "field")
		var merchant: bool = hat == "merchant"
		_check(arc.size() == (2 if merchant else 1) and str(arc[0][1]) == ".",
				"%s: the Arc is period from the farm" % hat, str(arc))
		_check(deals.size() == (1 if merchant else 2), "%s: Deals is steps from the farm" % hat, str(deals))
	ToolConfigScript.current_frame = "captain"
	var back: Array = GraphScript.path("field", "controls/guide")
	_check(back.size() == 1 and str(back[0][1]) == GraphScript.close_key(),
			"from a page the farm is the close key", str(back))
	_check(GraphScript.path("field", "biome_detail/supports").is_empty(),
			"the microscope passes field keys through")


func _spotlight_finds_the_arrows() -> void:
	var spot: Node = load("res://UI/Widgets/ObjectiveSpotlight.gd").new()
	real.add_child(spot)
	spot.setup(real.action_bar_manager)
	_check(spot != null, "the spotlight is mounted")
	if spot == null:
		return
	om.close_all_overlays()
	real.menu_row._rebuild_buttons()
	_check(spot._resolve_target(".") == real.menu_row.get_button_pulse_target("."),
			"on the farm the pulse is the row's arrow")
	om.show_page("controls/arc")
	_check(spot._resolve_target(".") == stack.get_top().pager_arrow(1),
			"with a page open it is the page's arrow")
	om.close_all_overlays()


## project.godot stretches a 1280x720 canvas; an 800-wide tablet renders it at 0.625.
func _arrows_are_touchable() -> void:
	root.size = Vector2i(800, 450)
	await _frames(3)
	om.show_page("controls/arc")
	await _frames(3)
	var scale: float = root.get_stretch_transform().get_scale().y
	_check(scale < 0.7, "the window is stretched down", str(scale))
	var arrow: Control = stack.get_top().pager_arrow(1)
	_check(arrow.size.x * scale >= 43.9 and arrow.size.y * scale >= 43.9,
			"the panel arrow is 44 rendered pixels", "%s at %.3f" % [arrow.size, scale])
	real.menu_row.visible = true
	real.menu_row._rebuild_buttons()
	om.close_all_overlays()
	await _frames(3)
	var chip: Control = real.menu_row.buttons[2].container
	# A container never lays a child out below its minimum once shown; this shell has no
	# farm, so the row band stays hidden and unsorted: the minimum is the claim.
	_check(chip.custom_minimum_size.x * scale >= 43.9 and chip.custom_minimum_size.y * scale >= 43.9,
			"the row arrow is 44 rendered pixels", "%s at %.3f" % [chip.custom_minimum_size, scale])
	print("row chip visible_in_tree=", chip.is_visible_in_tree(), " size=", chip.size)
	om.close_all_overlays()
