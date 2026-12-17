class_name QuestBoard
extends "res://UI/Core/Surface.gd"

const IconNames = preload("res://UI/Core/IconNames.gd")
const UIProgression = preload("res://UI/Core/UIProgression.gd")

## C — Contract Surface, pipeline-aligned.
##
## Two tabs:
##   T  manifold     — physics tracer: live H/L/marginals/tensions per qubit pair
##   Y  deals        — ONE page of glyph lines (GlyphPage): offers and the deals you
##                     hold, grouped under their issuer's scope. A held deal is a lit
##                     line and takes one hand per undelivered piece (hands N/6, kept
##                     by QuestManager). Sort 1/2/3 = comfort/magnitude/tension;
##                     [4] swaps the open deals for the history (completed / failed).
##
## The board opens on Deals. Arc lives on X. The six-key ring G H J K L ; addresses
## the rows of the page being shown; A/D turn the page.

# =============================================================================
# SIGNALS (used by OverlayManager + HUD listeners)
# =============================================================================

signal quest_accepted(quest: Dictionary)
signal quest_completed(quest_id: int, rewards: Dictionary)
signal quest_abandoned(quest_id: int)
# =============================================================================
# FRAME / KEY GRAMMAR
# =============================================================================

const PredicateGloss = preload("res://Core/Quests/PredicateGloss.gd")
const LindbladHandler = preload("res://Core/Instrumentation/Handlers/LindbladHandler.gd")
const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")
const FRAME_MANIFOLD := "manifold"
const FRAME_DEALS := "deals"
const GlyphLineScript := preload("res://UI/Widgets/GlyphLine.gd")
const GlyphPageScript := preload("res://UI/Widgets/GlyphPage.gd")
const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")

## C and X share one grammar (SurfaceRooms; the campaign keymap mirrors it
## for SurfaceGraph): T identity, Y offers. On C the deals you hold are lit lines on the
## same page as the offers — signed story beats live on X → Charge.
const TAB_ROW := [
	{"key": SurfaceRooms.KEY_IDENTITY, "frame": FRAME_MANIFOLD, "name": SurfaceRooms.NAME_MANIFOLD},
	{"key": SurfaceRooms.KEY_OFFERS,   "frame": FRAME_DEALS,    "name": SurfaceRooms.NAME_DEALS},
]

# Item labels (G-;); keycode→slot via InputBindingRegistry.plot_index_for_keycode.
const ITEM_KEYS := ["G", "H", "J", "K", "L", ";"]
const MAX_VISIBLE_ITEMS: int = 6
const MARKET_FETCH_LIMIT: int = 24

# Armed-abandon quest id (confirm-chord law: Q arms, F confirms, else cancels).
var _abandon_arm_qid: int = -1
var _abandon_arm_channel: Dictionary = {}   # the channel row Q armed to close (F confirms)

# Sort modes of the offers on the Deals page — chord 1/2/3.
const MARKET_SORT_BY_KEY := {
	KEY_1: MarketView.SortMode.COMFORT,
	KEY_2: MarketView.SortMode.MAGNITUDE,
	KEY_3: MarketView.SortMode.TENSION,
}
const MARKET_SORT_LABELS := {
	MarketView.SortMode.COMFORT:   "Comfort↓",
	MarketView.SortMode.MAGNITUDE: "Magnitude↓",
	MarketView.SortMode.TENSION:   "Tension↓",
}

# The open deals, or what is over (completed / failed) — [4] swaps them.
const DEALS_HISTORY_KEY := KEY_4

# =============================================================================
# COLORS
# =============================================================================

# =============================================================================
# STATE
# =============================================================================

var quest_manager: Node = null
var current_biome: Node = null

var _pair_a_name: String = ""
var _pair_b_name: String = ""
var _nb_name: String = ""
var _nb_auto_scoped: bool = false

var _offer_pool: Array = []
# A deal depends on the register layouts that can supply its offers.
var _pool_layout: Array = []
var _selected_index: int = 0
# Which block of MAX_VISIBLE_ITEMS rows the GHJKL; ring is currently pointed at.
# The ring is exactly six keys wide, so a list longer than six needs a page
# offset or its tail is unreachable — items past the sixth were never added to
# the tree at all, and the old "… N more not shown" footer was a dead end.
# _selected_index stays ABSOLUTE (indexes the full list); the page decides which
# absolute slice the six keys address.
var _item_page: int = 0
var _market_status_note: String = ""

var _market_sort_mode: int = MarketView.SortMode.COMFORT
var _deals_view: String = "open"   # "open" | "history"

# UI nodes
var _status_line: Label = null
var _scope_line: Label = null
var _tab_row_box: HBoxContainer = null
var _tab_labels: Dictionary = {}
var _body_box: VBoxContainer = null
var _verb_palette: PanelContainer = null
var _verb_chip_box: HBoxContainer = null
var _verb_chip_cells: Dictionary = {}
var _close_hint: Label = null

# =============================================================================
# INIT
# =============================================================================

func _init() -> void:
	name = "QuestBoard"
	add_to_group("quest_board")
	panel_title = "CONTRACTS"
	panel_title_size = 24
	panel_border_color = Color(0.5, 0.4, 0.6, 0.8)
	panel_size_mode = PanelSizeMode.LARGE
	use_scroll_container = true
	overlay_name = "quests"
	overlay_icon = ""
	overlay_tier = 14
	navigation_mode = NavigationMode.NONE
	surface_id = "C"
	frame_ids = [FRAME_MANIFOLD, FRAME_DEALS]
	frame_id = FRAME_DEALS
	action_labels = {"Q": "—", "E": "Refresh", "R": "—", "F": "—"}

# =============================================================================
# EXTERNAL API (OverlayManager / TestAutorun)
# =============================================================================

func set_quest_manager(quest_mgr: Node) -> void:
	quest_manager = quest_mgr
	if quest_manager:
		if quest_manager.has_signal("quest_offered") and not quest_manager.quest_offered.is_connected(_on_quest_pool_changed):
			quest_manager.quest_offered.connect(_on_quest_pool_changed)
		if quest_manager.has_signal("active_quests_changed") and not quest_manager.active_quests_changed.is_connected(_on_quest_pool_changed):
			quest_manager.active_quests_changed.connect(_on_quest_pool_changed)
		if quest_manager.has_signal("quest_completed") and not quest_manager.quest_completed.is_connected(_on_quest_completed):
			quest_manager.quest_completed.connect(_on_quest_completed)

func set_biome(biome: Node) -> void:
	if biome != current_biome:
		current_biome = biome
		_offer_pool.clear()
		_pool_layout.clear()
		_reset_item_cursor()
		if visible:
			_sync_market_pool()
			_render_all()

## The supply door (OverlayManager.open_board_on_supply): land on Deals with
## the trade that pays `emoji` selected. Navigation ONLY — the row is
## left unaccepted: only R accepts.
func show_supply_focused(emoji: String) -> void:
	_deals_view = "open"
	if frame_id != FRAME_DEALS:
		set_frame(FRAME_DEALS)
	_sync_market_pool(true)
	_inject_supply_offers()
	var rows: Array = _deal_rows()
	for i in range(rows.size()):
		var data = rows[i].get("data", {})
		if data is Dictionary and _is_supply(data) and str(data.get("supply_emoji", "")) == emoji:
			_select(i)
			break
	_render_all()


## The HUD door: land on Deals for a held deal (or the history when
## view == "history"). C and the contract chip open this page.
## Navigation ONLY — the claim stays a deliberate press on the board, so
## a programmatic focus never claims: only R does.
func show_commitments_focused(quest_id: int = -1, view: String = "active") -> void:
	_deals_view = "history" if str(view) == "history" else "open"
	if frame_id != FRAME_DEALS:
		set_frame(FRAME_DEALS)
	if quest_id >= 0:
		var rows: Array = _deal_rows()
		for i in range(rows.size()):
			var data = rows[i].get("data", {})
			if data is Dictionary and int(data.get("id", -1)) == quest_id:
				_select(i)
				break
	_render_all()

# =============================================================================
# UI BUILD
# =============================================================================

func _build_content(container: Control) -> void:
	_status_line = Label.new()
	_status_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_line.add_theme_font_size_override("font_size", 12)
	_status_line.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	container.add_child(_status_line)

	_scope_line = Label.new()
	_scope_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_scope_line.add_theme_font_size_override("font_size", 11)
	_scope_line.add_theme_color_override("font_color", UIStyleFactory.COLOR_VALUE)
	_scope_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	container.add_child(_scope_line)

	_build_tab_row(container)

	var sep := HSeparator.new()
	sep.add_theme_color_override("color", Color(0.4, 0.35, 0.5, 0.5))
	container.add_child(sep)

	_body_box = VBoxContainer.new()
	_body_box.add_theme_constant_override("separation", 4)
	_body_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.add_child(_body_box)

	var sep2 := HSeparator.new()
	sep2.add_theme_color_override("color", Color(0.4, 0.35, 0.5, 0.3))
	container.add_child(sep2)

	_build_verb_chips(container)
	_build_close_hint(container)
	_render_all()

func _build_tab_row(container: Control) -> void:
	# Shared frame-tab builder (slop knot #17); ClickWire replaces the old
	# hand-rolled gui_input handler — same release edge and accept-then-
	# set_frame order, plus the pointing-hand cursor the other tab rows had.
	var row := _build_frame_tab_row(container, TAB_ROW,
		{"name_prefix": "BoardTab_", "font_size": 15})
	_tab_row_box = row["box"]
	_tab_labels = row["labels"]
	for tab_key in _tab_labels:
		ObjectiveTargets.register(str(tab_key), _tab_labels[tab_key])

func _build_verb_chips(container: Control) -> void:
	_verb_palette = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.12, 0.85)
	sb.border_color = Color(0.5, 0.55, 0.65, 0.6)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	_verb_palette.add_theme_stylebox_override("panel", sb)
	container.add_child(_verb_palette)

	_verb_chip_box = HBoxContainer.new()
	_verb_chip_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_verb_chip_box.add_theme_constant_override("separation", 24)
	_verb_palette.add_child(_verb_chip_box)

	_verb_chip_cells.clear()
	for key in ["Q", "E", "R", "F"]:
		var cell := VBoxContainer.new()
		cell.name = "BoardVerb_%s" % key
		# Accept / Claim / Deliver is [R], Flatten [F]: a chip is the target
		# when the objective names its key and no action-bar button took it.
		ObjectiveTargets.register(key, cell)
		cell.alignment = BoxContainer.ALIGNMENT_CENTER
		cell.add_theme_constant_override("separation", 2)
		cell.custom_minimum_size = Vector2(90, 44)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.mouse_filter = Control.MOUSE_FILTER_STOP
		cell.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		cell.gui_input.connect(_on_verb_chip_gui_input.bind(key))
		_verb_chip_box.add_child(cell)

		var key_lbl := Label.new()
		key_lbl.text = "[%s]" % key
		key_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		key_lbl.add_theme_font_size_override("font_size", 16)
		key_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_KEY_CHIP)
		cell.add_child(key_lbl)

		var label_lbl := Label.new()
		label_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label_lbl.add_theme_font_size_override("font_size", 11)
		cell.add_child(label_lbl)

		_verb_chip_cells[key] = {"key": key_lbl, "label": label_lbl}

func _build_close_hint(container: Control) -> void:
	_close_hint = Label.new()
	_close_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_close_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_close_hint.add_theme_font_size_override("font_size", 11)
	_close_hint.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	container.add_child(_close_hint)

# =============================================================================
# INPUT
# =============================================================================

func _on_unhandled_key(keycode: int, event: InputEvent) -> bool:
	if super._on_unhandled_key(keycode, event):
		_on_frame_changed_local()
		return true
	# A/D = step INNER (the item page inside the active tab), the same layer
	# ControlsOverlay/EscapeMenu/QubitAtlasOverlay bind. Before this the board's
	# six-key ring could only ever address the first six rows of any list.
	if keycode == KEY_A:
		_on_navigate(Vector2i(-1, 0))
		return true
	if keycode == KEY_D:
		_on_navigate(Vector2i(1, 0))
		return true
	var item_idx := InputBindingRegistry.plot_index_for_keycode(keycode, ITEM_KEYS.size())
	if item_idx >= 0:
		# GHJKL; give a SLOT on the current page; _select takes an absolute index.
		_select(_page_first_row() + item_idx)
		return true
	if frame_id == FRAME_DEALS and keycode == DEALS_HISTORY_KEY:
		_deals_view = "open" if _deals_view == "history" else "history"
		_reset_item_cursor()
		_deals_sig = ""
		_render_all()
		return true
	if frame_id == FRAME_DEALS and _deals_view != "history" and MARKET_SORT_BY_KEY.has(keycode):
		_market_sort_mode = int(MARKET_SORT_BY_KEY[keycode])
		_reset_item_cursor()
		_render_all()
		return true
	return false


## The first absolute row the six-key ring addresses right now: the page being shown.
func _page_first_row() -> int:
	if frame_id == FRAME_DEALS and _deals_page != null and is_instance_valid(_deals_page):
		return _deals_page.first_row_of_page()
	return _item_page * MAX_VISIBLE_ITEMS


## Send the cursor back to row 0 / page 0, disarmed. Every event that reshuffles
## or replaces the underlying list calls this — a stale page would otherwise
## render an empty ring over a list that does have rows.
func _reset_item_cursor() -> void:
	_selected_index = 0
	_item_page = 0
	_pinned_market_id = null
	_pick_cleared = false
	_deals_sig = ""

func _on_frame_changed(_new_frame_id: String, _prev_frame_id: String) -> void:
	_on_frame_changed_local()

func _on_frame_changed_local() -> void:
	_disarm_abandon(true)
	_reset_item_cursor()
	_render_all()

func _on_activated() -> void:
	super._on_activated()
	# C opens on Deals: the held deals are its lit lines, the offers sit beside
	# them. A history door (expired toast) overrides this immediately via
	# show_commitments_focused.
	if frame_id != FRAME_DEALS:
		set_frame(FRAME_DEALS)
	# Opening the board reads the live list: History is a look back you chose,
	# not a state the next visit should inherit (R acts on the open deals only).
	_deals_view = "open"
	# Channel records follow the register flags (a rig driver or an old save
	# can set a flag with no contract): reconcile before listing them.
	var lattice = _market_lattice()
	if lattice != null and lattice.has_method("sync_channels"):
		lattice.sync_channels()
	_sync_market_pool(true)
	# Trades come and go with the live quest, so re-sync them on every open.
	_sync_supply_offers()
	_render_all()

# =============================================================================
# MOUSE PARITY — every keyboard verb has a click twin (EscapeMenu pattern).
# =============================================================================

func _on_verb_chip_gui_input(event: InputEvent, key: String) -> void:
	if not ClickWire.is_release(event):
		return
	accept_event()
	if _read_only_blocks_key(key):
		return
	match key:
		"Q": _on_action_q()
		"E": _on_action_e()
		"R": _on_action_r()
		"F": _on_action_f()

## Corner-toast feedback through the shell — board verbs must visibly land.
func _toast_feedback(text: String) -> void:
	var shell = InstrumentLocator.resolve_player_shell(self)
	if shell and shell.has_method("show_hint"):
		shell.show_hint(text, 2)

# =============================================================================
# VERB ACTIONS
# =============================================================================

func _on_action_q() -> void:
	# Q = leave / change current run state.
	match frame_id:
		FRAME_DEALS:
			if _deals_view != "history":
				_abandon_selected()
		_:
			pass

func _on_action_e() -> void:
	# E = pause + inspect / refresh.
	_disarm_abandon()
	match frame_id:
		FRAME_MANIFOLD:
			_refresh_pool()
			_render_all()
		FRAME_DEALS:
			# E is info only: the toast OverlayBase raises from get_inspect_text.
			# It never accepts, locks or re-rolls the list under the cursor.
			if _selected_row().is_empty():
				_toast_feedback("🛒 %s" % (_market_status_note if _market_status_note != "" else "no offers yet"))
		_:
			pass

func _on_action_r() -> void:
	# R = stay / commit current run state forward.
	_disarm_abandon()
	match frame_id:
		FRAME_DEALS:
			if _pick_cleared:
				_toast_feedback("• pick a row first — G H J K L ;")
				return
			if _deals_view == "history":
				return
			match str(_selected_row().get("kind", "")):
				"offer": _accept_selected()
				"held": _complete_selected()
		_:
			pass

func _on_action_f() -> void:
	# F = confirm an armed abandon (confirm-chord law) on a held deal, which has
	# no clock. On an offer, F locks its price (or unlocks it): the offer stays on
	# offer, its ask stops moving.
	if frame_id == FRAME_DEALS and _deals_view != "history" and _abandon_arm_qid >= 0:
		_abandon_confirmed()
	elif frame_id == FRAME_DEALS and str(_selected_row().get("kind", "")) == "offer":
		_toggle_lock_selected()

# =============================================================================
# INSPECT TEXT — what E pops up as a toast (OverlayBase calls get_inspect_text).
# =============================================================================

func get_inspect_text() -> String:
	match frame_id:
		FRAME_DEALS:       return _deal_inspect_text()
		FRAME_MANIFOLD:    return _manifold_inspect_text()
		_:                 return ""


func _manifold_inspect_text() -> String:
	if current_biome == null or current_biome.quantum_computer == null:
		return ""
	var qc = current_biome.quantum_computer
	if qc.register_map == null:
		return ""
	var n: int = int(qc.register_map.num_qubits)
	if _selected_index < 0 or _selected_index >= n:
		return ""
	var pair = qc.get_emoji_pair_for_qubit(_selected_index) if qc.has_method("get_emoji_pair_for_qubit") else null
	if pair == null:
		return "qubit Q%d" % _selected_index
	var p1: float = qc.get_marginal(_selected_index, 1) if qc.has_method("get_marginal") else 0.5
	return "Q%d  ·  %s\nmarginal pole_1 p = %.2f" % [_selected_index,
		IconNames.label(str(pair.get("north", "?")), str(pair.get("south", "?"))), p1]

# =============================================================================
# RENDER PIPELINE
# =============================================================================

# Rows read continuously-evolving state (berries N/M held/asked, quest progress
# bars) and froze at render-time values while the board stayed open (fleet #8:
# "berries 1/3 unchanged after the second incorporation"). Same heartbeat law
# as the action bar. The heartbeat also REQUOTES the market from live ρ: an
# offer's ask moves while you look (owner, 2026-11-13), which is why Lock exists.
const BOARD_HEARTBEAT_S := 1.0
var _board_heartbeat_accum: float = 0.0
## Heartbeats the board has completed (requote + render). Probes sync on it
## rather than on wall time, which a starved frame loop does not honour.
var heartbeat_count: int = 0


func _process(delta: float) -> void:
	if not visible:
		return
	if _sync_market_pool():
		_render_all()
	_board_heartbeat_accum += delta
	if _board_heartbeat_accum >= BOARD_HEARTBEAT_S:
		_board_heartbeat_accum = 0.0
		_requote_pool()
		_render_all()
		heartbeat_count += 1


## The market derives its stalls from a biome's registers: re-quote the moment
## they change rather than on the next heartbeat.
func _on_biome_icons_changed(_biome_name: String) -> void:
	if _sync_market_pool():
		_render_all()


func _market_lattice():
	var farm = InstrumentLocator.resolve_active_farm(self)
	if farm == null or not farm.has_method("_ensure_market_lattice"):
		return null
	return farm._ensure_market_lattice()


## Requote every live offer in the pool from ρ (MarketLattice.requote). An
## unlocked offer takes the new ask; a locked one keeps its quote and carries
## the live ask beside it; a trade (table price) never moves. A moved ask
## re-sorts the ring, so the cursor follows the offer it was on, not the index.
func _requote_pool() -> void:
	if _offer_pool.is_empty():
		return
	var lattice = _market_lattice()
	if lattice == null or not lattice.has_method("requote"):
		return
	var keep_id = null
	if frame_id == FRAME_DEALS:
		var sel: Dictionary = _get_selected_offer()
		if not sel.is_empty():
			keep_id = sel.get("id", null)
	for o in _offer_pool:
		if not (o is Dictionary) or _is_supply(o) or not o.has("market_offer_id"):
			continue
		if bool(o.get("fee_only", false)):
			continue   # a dephase channel stakes nothing: its fee never moves
		var c = lattice.get_contract(int(o["market_offer_id"]))
		if c == null:
			continue
		var q: Dictionary = lattice.requote(c)
		if not bool(q.get("ok", false)):
			continue
		if c.is_locked():
			o["locked"] = true
			o["lock_seconds_left"] = c.lock_seconds_left
			o["live_ask"] = int(q.get("live_ask", c.ask()))
			continue
		# A lock that ran out rejoins live pricing at today's ask.
		o.erase("locked")
		o.erase("lock_seconds_left")
		o.erase("live_ask")
		_set_offer_ask(o, c.ask(), c.cost_amount, int(q.get("moved", 0)))
		if _is_channel_offer(o):
			var cq: Dictionary = lattice.channel_quote(_resolve_live_biome(str(o.get("biome", ""))),
					int(o.get("register_id", -1)), str(o.get("direction", "")), str(o.get("channel_kind", "")))
			if bool(cq.get("ok", false)):
				o["cost"] = cq.get("cost", {})
	MarketView.annotate(_offer_pool, _get_inventory())
	if keep_id != null:
		_reselect_offer(keep_id)


## Write a new ask into a board row in place. The voiced text carries the
## number too ("deliver 12× 🌾"); only the number changes, so the phrasing
## never flickers.
static func _set_offer_ask(o: Dictionary, ask: int, price: float, moved: int) -> void:
	var old := int(o.get("quantity", ask))
	var res := str(o.get("resource", ""))
	Deal.set_live_ask(o, ask)   # the deal's ask (and its resource/quantity mirror)
	o["quantity"] = ask
	o["cost_amount"] = price
	o["quote_moved"] = moved
	var proj = o.get("market_projection", {})
	if proj is Dictionary:
		proj["base_cost"] = ask
		proj["effective_cost"] = ask
	if old != ask and res != "":
		o["body"] = str(o.get("body", "")).replace("deliver %d× %s" % [old, res], "deliver %d× %s" % [ask, res])
		o["full_text"] = str(o.get("full_text", "")).replace("seek %d× %s" % [old, res], "seek %d× %s" % [ask, res])


func _reselect_offer(offer_id) -> void:
	var rows: Array = _deal_rows()
	for i in range(rows.size()):
		var data = rows[i].get("data", {})
		if data is Dictionary and data.get("id", null) == offer_id:
			if i != _selected_index:
				_selected_index = i
				_item_page = clampi(i / MAX_VISIBLE_ITEMS, 0, _item_page_count(rows.size()) - 1)
			return


## Locked offers stay on the board through any re-deal (E refresh, a biome
## change, a faction's re-deal): the row is the one the player locked — its ask
## and its reward — stamped with the time left. Locks from other biomes show
## too; there are at most MarketLattice.LOCK_SLOTS of them.
func _inject_locked_offers() -> void:
	var lattice = _market_lattice()
	if lattice == null or not lattice.has_method("get_locked_offers"):
		return
	var held: Dictionary = quest_manager.active_quests if quest_manager and "active_quests" in quest_manager else {}
	for c in lattice.get_locked_offers():
		if c.locked_view.is_empty() or held.has(c.id):
			continue
		var row: Dictionary = c.locked_view.duplicate(true)
		row["locked"] = true
		row["lock_seconds_left"] = c.lock_seconds_left
		var placed := false
		for i in range(_offer_pool.size()):
			if _offer_pool[i] is Dictionary and _offer_pool[i].get("id", null) == c.id:
				_offer_pool[i] = row
				placed = true
				break
		if not placed:
			_offer_pool.append(row)
	MarketView.annotate(_offer_pool, _get_inventory())


## F on the Market tab: lock the selected offer's quote, or unlock it. Free,
## no obligation, MarketLattice.LOCK_SLOTS at once, LOCK_SECONDS of play.
## Accept (R) is the promise; Lock only stops the price from moving.
func _toggle_lock_selected() -> void:
	var offer: Dictionary = _get_selected_offer()
	if offer.is_empty():
		return
	if _is_supply(offer):
		_toast_feedback("• a trade's price is fixed — nothing to lock")
		return
	if bool(offer.get("fee_only", false)):
		_toast_feedback("• a dephase channel costs only its fee — nothing to lock")
		return
	var lattice = _market_lattice()
	var cid := int(offer.get("market_offer_id", -1))
	if lattice == null or not lattice.has_method("lock") or cid < 0 or lattice.get_contract(cid) == null:
		_toast_feedback("• this offer can't be locked")
		return
	var ask_words := "%s × %d" % [str(offer.get("resource", "?")), int(offer.get("quantity", 0))]
	if lattice.is_locked(cid):
		lattice.unlock(cid)
		offer.erase("locked")
		offer.erase("lock_seconds_left")
		offer.erase("live_ask")
		_toast_feedback("🔓 unlocked — %s moves with the market again" % ask_words)
		_render_all()
		return
	var r: Dictionary = lattice.lock(cid, offer)
	if not bool(r.get("ok", false)):
		if str(r.get("error", "")) == "locks_full":
			_toast_feedback("• locks full (%d/%d) — unlock one or accept it [R]" % [
				int(r.get("locked", 0)), int(r.get("slots", 0))])
		else:
			_toast_feedback("✗ couldn't lock this offer (%s)" % str(r.get("error", "?")))
		return
	offer["locked"] = true
	offer["lock_seconds_left"] = float(r.get("seconds_left", 0.0))
	offer["live_ask"] = int(offer.get("quantity", 0))
	_toast_feedback("🔒 %s held for %ds (%d/%d locks) — [R] accepts at this price" % [
		ask_words, int(round(float(r.get("seconds_left", 0.0)))), int(r.get("locked", 0)), int(r.get("slots", 0))])
	_render_all()


func _render_all() -> void:
	# A5: keep the selection valid after a row is removed (accept/claim/abandon shrink the
	# list, so a stale _selected_index would highlight the wrong row or nothing). Clamp to
	# the live row count → the cursor lands on the next/last item, not off the end.
	var _rc := _current_row_count()
	if _rc > 0:
		_selected_index = clampi(_selected_index, 0, _rc - 1)
	# Same for the page: a list that shrank under the cursor (accept/claim/
	# abandon, or a market refresh) must not leave the ring parked past the end
	# showing six empty slots over a non-empty list.
	_item_page = clampi(_item_page, 0, _item_page_count(_rc) - 1)
	_refresh_status()
	_refresh_tab_row()
	_refresh_body()
	_refresh_verb_chips()
	_refresh_close_hint()

func _refresh_close_hint() -> void:
	if not _close_hint:
		return
	if ToolConfig.get_current_frame() == ToolConfig.FRAME_DEMOS:
		_close_hint.text = "Read only · tap a row to inspect"
		return
	var paging_hint := "  ·  A/D page" if _current_row_count() > MAX_VISIBLE_ITEMS else ""
	if frame_id == FRAME_DEALS:
		var sort_label := str(MARKET_SORT_LABELS.get(_market_sort_mode, "?"))
		_close_hint.text = "tap a row — again to act  ·  prices move live, [F] locks one  ·  ESC close  ·  T Y tabs%s  ·  [1] Comfort↓  [2] Magnitude↓  [3] Tension↓  [4] history  ·  active: %s" % [paging_hint, sort_label]
	else:
		_close_hint.text = "tap a row  ·  ESC close   ·   T Y tabs%s" % paging_hint

func _refresh_status() -> void:
	if not _status_line:
		return
	var biome_name: String = str(current_biome.name) if current_biome and "name" in current_biome else "—"
	var pool_n: int = _offer_pool.size()
	var inv_norm: float = MarketView._l2_norm(_get_inventory())
	var selected_label: String = _selected_label_for_tab()
	var page_idx: int = get_page_index()
	var page_count: int = maxi(1, get_page_count())
	_status_line.text = "%s · page %d/%d · selected: %s · |inv|=%.1f · pool=%d · %s" % [
		biome_name, page_idx, page_count,
		selected_label if selected_label != "" else "—",
		inv_norm, pool_n, frame_id,
	]
	if _market_status_note != "":
		_status_line.text += " · %s" % _market_status_note
	if _scope_line:
		_scope_line.text = "selected: %s · scope: %s · source: %s" % [
			selected_label if selected_label != "" else "—",
			_scope_mode_label(),
			_scope_source_label(),
		]

func _current_tab_label() -> String:
	for entry in TAB_ROW:
		if str(entry.get("frame", "")) == frame_id:
			return str(entry.get("name", frame_id))
	return str(frame_id)

func _refresh_tab_row() -> void:
	_refresh_frame_tab_row(TAB_ROW, _tab_labels)

func _refresh_body() -> void:
	if not _body_box:
		return
	for child in _body_box.get_children():
		# Detach BEFORE queue_free: doomed rows linger in-tree until end of
		# frame with the same names, so name-based lookups (probes, tools)
		# would race the freed twin of the row they meant.
		# The live page owns the token hit boxes and survives a quote refresh.
		if child == _deals_page:
			child.hide()
			continue
		_body_box.remove_child(child)
		child.queue_free()
	match frame_id:
		FRAME_MANIFOLD:    _build_manifold_body()
		FRAME_DEALS:       _build_deals_body()

func _refresh_verb_chips() -> void:
	if _verb_chip_cells.is_empty():
		return
	var labels: Dictionary = _current_verb_labels()
	for key in ["Q", "E", "R", "F"]:
		var cell: Dictionary = _verb_chip_cells.get(key, {})
		if cell.is_empty():
			continue
		var label_lbl: Label = cell["label"]
		var key_lbl: Label = cell["key"]
		var txt := str(labels.get(key, ""))
		if txt == "" or txt == "—":
			label_lbl.text = "—"
			label_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_ITEM_EMPTY)
			key_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_ITEM_EMPTY)
		else:
			label_lbl.text = txt
			label_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_VERB_ACTIVE)
			key_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_KEY_CHIP)
	push_action_label_strings(labels)

func _current_verb_labels() -> Dictionary:
	if ToolConfig.get_current_frame() == ToolConfig.FRAME_DEMOS:
		return {"E": "Inspect" if frame_id == FRAME_DEALS else "—"}
	match frame_id:
		FRAME_MANIFOLD:
			return {"Q": "—", "E": "Refresh", "R": "—", "F": "—"}
		FRAME_DEALS:
			if _deals_view == "history":
				return {"Q": "—", "E": "Inspect", "R": "—", "F": "—"}
			var mrow: Dictionary = _selected_row()
			if str(mrow.get("kind", "")) == "held":
				return _held_verb_labels(mrow.get("data", {}))
			var mdata = mrow.get("data", {})
			var f_label := "—"
			if mdata is Dictionary and not mdata.is_empty() and not _is_supply(mdata):
				f_label = "Unlock" if bool(mdata.get("locked", false)) else "Lock"
			return {"Q": "—", "E": "Info", "R": "Accept", "F": f_label}
	return {"Q": "—", "E": "—", "R": "—", "F": "—"}


func _held_verb_labels(hq: Dictionary) -> Dictionary:
	if _abandon_arm_qid >= 0:
		if _is_channel(hq) and int(hq.get("id", -1)) == _abandon_arm_qid:
			return {"Q": "Cancel", "E": "—", "R": "—", "F": "⚠ Confirm Close"}
		return {"Q": "Cancel", "E": "—", "R": "—", "F": "⚠ Confirm Abandon"}
	if hq.is_empty():
		return {"Q": "—", "E": "Inspect", "R": "—", "F": "—"}
	if _is_channel(hq):
		return {"Q": "Close", "E": "Inspect", "R": "—", "F": "—"}
	var r_label := "Complete"
	var h_status := str(hq.get("status", "")).to_lower()
	var h_type = hq.get("type", 0)
	var h_ti := int(h_type) if (typeof(h_type) == TYPE_INT or typeof(h_type) == TYPE_FLOAT) else int(QuestTypes.Type.DELIVERY)
	if h_status == "ready":
		r_label = "Claim"
	elif h_ti == int(QuestTypes.Type.DELIVERY):
		r_label = "Deliver"
	else:
		r_label = "Go there"
	return {"Q": "Abandon", "E": "Inspect", "R": r_label, "F": "—"}

# =============================================================================
# MANIFOLD BODY (T tab — physics tracer)
# =============================================================================

func _build_manifold_body() -> void:
	if _is_pair_scope_active():
		_build_manifold_edge_body()
		return
	_ensure_biome()
	if current_biome == null:
		_body_box.add_child(_make_muted_label("no neighborhood bound — load a live biome", 12))
		return
	var qc = current_biome.quantum_computer if "quantum_computer" in current_biome else null
	if qc == null or qc.register_map == null:
		_body_box.add_child(_make_muted_label("biome has no live quantum computer", 12))
		return

	# Header — biome-level scalars (purity, attractor gap)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	_body_box.add_child(header)

	var biome_name: String = str(current_biome.name) if "name" in current_biome else "—"
	var purity: float = current_biome.get_purity() if current_biome.has_method("get_purity") else -1.0
	var attractor: Dictionary = current_biome.get_attractor_state() if current_biome.has_method("get_attractor_state") else {}
	var gap: float = float(attractor.get("eigenvalue_gap", 0.0))

	var hdr_lbl := Label.new()
	hdr_lbl.add_theme_font_size_override("font_size", 12)
	hdr_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_VALUE)
	var purity_str: String = "—" if purity < 0.0 else "%.3f" % purity
	hdr_lbl.text = "%s · purity=%s · gap=%.3f · qubits=%d · %s" % [
		biome_name, purity_str, gap, int(qc.register_map.num_qubits),
		_scope_mode_label(),
	]
	header.add_child(hdr_lbl)

	# Per-qubit rows — the six GHJKL; keys address one page of qubits at a time.
	var num_q: int = int(qc.register_map.num_qubits)
	var start: int = _item_page_start(num_q)
	for i in range(MAX_VISIBLE_ITEMS):
		var q: int = start + i
		if q < num_q:
			_body_box.add_child(_make_manifold_row(qc, q, ITEM_KEYS[i], q == _selected_index))
		else:
			# Empty slots fill out the GHJKL; row.
			_body_box.add_child(_make_empty_row(ITEM_KEYS[i]))
	if num_q > MAX_VISIBLE_ITEMS:
		_body_box.add_child(_make_item_pager(num_q, "qubits"))

func _make_manifold_row(qc, qubit_idx: int, key_str: String, selected: bool) -> Control:
	var row := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.10, 0.13, 0.85) if not selected else Color(0.18, 0.16, 0.10, 0.95)
	sb.border_color = Color(0.4, 0.35, 0.45, 0.5) if not selected else UIStyleFactory.COLOR_TAB_ACTIVE
	sb.border_width_left = 4 if selected else 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	row.add_theme_stylebox_override("panel", sb)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	row.add_child(hbox)

	hbox.add_child(_make_key_chip(key_str, selected))

	var pair: Dictionary = qc.get_emoji_pair_for_qubit(qubit_idx) if qc.has_method("get_emoji_pair_for_qubit") else {}
	var north: String = str(pair.get("north", ""))
	var south: String = str(pair.get("south", ""))
	var p1: float = qc.get_marginal(qubit_idx, 1) if qc.has_method("get_marginal") else 0.5
	var p0: float = 1.0 - p1

	var pair_lbl := Label.new()
	pair_lbl.text = "Q%d %s" % [qubit_idx, IconNames.label(north, south)]
	pair_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pair_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pair_lbl.add_theme_font_size_override("font_size", 14)
	pair_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_TAB_ACTIVE if selected else UIStyleFactory.COLOR_ITEM_IDLE)
	pair_lbl.custom_minimum_size = Vector2(120, 0)
	hbox.add_child(pair_lbl)

	var marg_lbl := Label.new()
	marg_lbl.text = "p₀=%.2f %s · p₁=%.2f %s" % [p0, _ratio_bar(p0, 5), p1, _ratio_bar(p1, 5)]
	marg_lbl.add_theme_font_size_override("font_size", 12)
	marg_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_VALUE)
	marg_lbl.custom_minimum_size = Vector2(220, 0)
	hbox.add_child(marg_lbl)

	# Forward trace: count offers in pool whose pair matches this qubit's emojis.
	var offer_count: int = 0
	var tension_max: float = 0.0
	for offer in _offer_pool:
		var r: String = str(offer.get("resource", ""))
		if r == north or r == south:
			offer_count += 1
			tension_max = maxf(tension_max, float(offer.get("tension", 0.0)))

	var trace_lbl := Label.new()
	if offer_count > 0:
		trace_lbl.text = "→ %d offers · τ_max=%.2f" % [offer_count, tension_max]
		trace_lbl.add_theme_color_override("font_color", _tension_color(tension_max))
	else:
		trace_lbl.text = "→ —"
		trace_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	trace_lbl.add_theme_font_size_override("font_size", 11)
	trace_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(trace_lbl)

	return row

## Two-column edge view: emojis tradable across the active edge, with each
## biome's marginal + tension between them. Side A and B can each be either a
## live biome (read live QC marginals) or a neighborhood spec (read Lindblad
## steady-state marginals from spec).
## The ordered emoji list across the active edge, plus the marginals behind it.
## Extracted from the body builder so the row-count authority
## (_manifold_row_count) and the renderer read the SAME ordering — a paged list
## whose length is derived a second, different way is how page/selection
## off-by-ones get in.
func _edge_ordered_emojis() -> Dictionary:
	var marg_a: Dictionary = _resolve_marginals(_pair_a_name)
	var marg_b: Dictionary = _resolve_marginals(_pair_b_name)

	# Partition emojis: shared first (most informative), then A-only, then B-only.
	var shared: Array = []
	var a_only: Array = []
	var b_only: Array = []
	var seen: Dictionary = {}
	for e in marg_a.keys():
		seen[e] = true
		if marg_b.has(e):
			shared.append(e)
		else:
			a_only.append(e)
	for e in marg_b.keys():
		if not seen.has(e):
			b_only.append(e)

	# Score shared by tension desc; A-only / B-only by marginal desc.
	shared.sort_custom(func(x, y):
		return absf(float(marg_a[x].p) - float(marg_b[x].p)) > absf(float(marg_a[y].p) - float(marg_b[y].p)))
	a_only.sort_custom(func(x, y): return float(marg_a[x].p) > float(marg_a[y].p))
	b_only.sort_custom(func(x, y): return float(marg_b[x].p) > float(marg_b[y].p))

	return {
		"ordered": shared + a_only + b_only,
		"marg_a": marg_a,
		"marg_b": marg_b,
		"shared": shared,
		"a_only": a_only,
		"b_only": b_only,
	}


func _build_manifold_edge_body() -> void:
	var edge: Dictionary = _edge_ordered_emojis()
	var marg_a: Dictionary = edge["marg_a"]
	var marg_b: Dictionary = edge["marg_b"]
	var shared: Array = edge["shared"]
	var a_only: Array = edge["a_only"]
	var b_only: Array = edge["b_only"]
	var ordered: Array = edge["ordered"]

	# Header: edge identity + total tension + shared count.
	var total_tension: float = 0.0
	for e in shared:
		total_tension += absf(float(marg_a[e].p) - float(marg_b[e].p))
	var header := Label.new()
	header.add_theme_font_size_override("font_size", 12)
	header.add_theme_color_override("font_color", UIStyleFactory.COLOR_VALUE)
	header.text = "Edge %s ⊗ %s · τ_total=%.2f · shared=%d · A-only=%d · B-only=%d" % [
		_pair_a_name, _pair_b_name, total_tension, shared.size(), a_only.size(), b_only.size(),
	]
	_body_box.add_child(header)

	# Subheader columns.
	var col_hdr := HBoxContainer.new()
	col_hdr.add_theme_constant_override("separation", 10)
	_body_box.add_child(col_hdr)
	var key_pad := Label.new()
	key_pad.custom_minimum_size = Vector2(28, 0)
	col_hdr.add_child(key_pad)
	var emoji_pad := Label.new()
	emoji_pad.custom_minimum_size = Vector2(36, 0)
	col_hdr.add_child(emoji_pad)
	var col_a := Label.new()
	col_a.text = _pair_a_name
	col_a.add_theme_font_size_override("font_size", 11)
	col_a.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	col_a.custom_minimum_size = Vector2(180, 0)
	col_hdr.add_child(col_a)
	var col_b := Label.new()
	col_b.text = _pair_b_name
	col_b.add_theme_font_size_override("font_size", 11)
	col_b.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	col_b.custom_minimum_size = Vector2(180, 0)
	col_hdr.add_child(col_b)
	var col_t := Label.new()
	col_t.text = "tension · offers"
	col_t.add_theme_font_size_override("font_size", 11)
	col_t.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	col_hdr.add_child(col_t)

	# Rows — one page of the ordered emoji list per GHJKL; ring.
	var edge_start: int = _item_page_start(ordered.size())
	for i in range(MAX_VISIBLE_ITEMS):
		var abs_i: int = edge_start + i
		if abs_i < ordered.size():
			var emoji: String = str(ordered[abs_i])
			_body_box.add_child(_make_edge_row(emoji, marg_a, marg_b, ITEM_KEYS[i], abs_i == _selected_index))
		else:
			_body_box.add_child(_make_empty_row(ITEM_KEYS[i]))
	if ordered.size() > MAX_VISIBLE_ITEMS:
		_body_box.add_child(_make_item_pager(ordered.size(), "emojis"))

func _make_edge_row(emoji: String, marg_a: Dictionary, marg_b: Dictionary, key_str: String, selected: bool) -> Control:
	var row := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.10, 0.13, 0.85) if not selected else Color(0.18, 0.16, 0.10, 0.95)
	sb.border_color = Color(0.4, 0.35, 0.45, 0.5) if not selected else UIStyleFactory.COLOR_TAB_ACTIVE
	sb.border_width_left = 4 if selected else 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	row.add_theme_stylebox_override("panel", sb)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	row.add_child(hbox)
	hbox.add_child(_make_key_chip(key_str, selected))

	var emoji_lbl := Label.new()
	emoji_lbl.text = emoji
	emoji_lbl.add_theme_font_size_override("font_size", 16)
	emoji_lbl.custom_minimum_size = Vector2(36, 0)
	hbox.add_child(emoji_lbl)

	hbox.add_child(_make_side_label(marg_a.get(emoji, null)))
	hbox.add_child(_make_side_label(marg_b.get(emoji, null)))

	var has_a: bool = marg_a.has(emoji)
	var has_b: bool = marg_b.has(emoji)
	var tension: float = 0.0
	if has_a and has_b:
		tension = absf(float(marg_a[emoji].p) - float(marg_b[emoji].p))

	var offer_count: int = 0
	for offer in _offer_pool:
		if str(offer.get("resource", "")) == emoji:
			offer_count += 1

	var trace_lbl := Label.new()
	trace_lbl.add_theme_font_size_override("font_size", 11)
	if has_a and has_b:
		trace_lbl.text = "τ=%.2f · →%d offers" % [tension, offer_count]
		trace_lbl.add_theme_color_override("font_color", _tension_color(tension))
	elif offer_count > 0:
		trace_lbl.text = "→%d offers" % offer_count
		trace_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	else:
		trace_lbl.text = "—"
		trace_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	trace_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(trace_lbl)
	return row

func _make_side_label(side) -> Label:
	var lbl := Label.new()
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.custom_minimum_size = Vector2(180, 0)
	if side == null:
		lbl.text = "(—)"
		lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_ITEM_EMPTY)
	else:
		var p: float = float(side.get("p", 0.0))
		var q: int = int(side.get("q", -1))
		if q < 0:
			# Neighborhood spec — no live qubit; show steady-state marginal only.
			lbl.text = "spec  p=%.2f %s" % [p, _ratio_bar(p, 5)]
		else:
			lbl.text = "Q%d  p=%.2f %s" % [q, p, _ratio_bar(p, 5)]
		lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_VALUE)
	return lbl

## Resolve any biome name to its emoji-marginals dict. Tries live biome first
## (reads QC marginals), then falls back to neighborhood spec from BiomeRegistry
## (reads Lindblad steady-state marginals from the spec). Format:
##   {emoji → {q: int, p: float, pole: int}}
##   q = -1 indicates a static-spec source (no live qubit).
func _resolve_marginals(biome_name: String) -> Dictionary:
	if biome_name == "":
		return {}
	var live = _resolve_live_biome(biome_name)
	if live != null and "quantum_computer" in live:
		return _emoji_marginals_with_qubit(live.quantum_computer)
	# Neighborhood / static spec path.
	var br = BiomeRegistry.get_shared()
	if br == null:
		return {}
	var spec = br.get_by_name(biome_name)
	if spec == null:
		return {}
	# Openness is a place: the prior follows the board biome's own regime,
	# the same prior the market prices against.
	_ensure_biome()
	var here_qc = current_biome.quantum_computer if current_biome != null and "quantum_computer" in current_biome else null
	var closed_here = null if here_qc == null else not MarketLattice._qc_open(here_qc)
	var static_marg: Dictionary = MarketLattice._static_marginals_from_spec(spec, closed_here)
	var out: Dictionary = {}
	for e in static_marg.keys():
		out[str(e)] = {"q": -1, "p": float(static_marg[e]), "pole": -1}
	return out

## {emoji → {q: qubit_idx, p: marginal_for_this_emoji, pole: 0|1}} from a live QC.
func _emoji_marginals_with_qubit(qc) -> Dictionary:
	var out: Dictionary = {}
	if qc == null or qc.register_map == null:
		return out
	var n: int = int(qc.register_map.num_qubits)
	for q in range(n):
		var pair: Dictionary = qc.get_emoji_pair_for_qubit(q) if qc.has_method("get_emoji_pair_for_qubit") else {}
		var north: String = str(pair.get("north", ""))
		var south: String = str(pair.get("south", ""))
		var p1: float = qc.get_marginal(q, 1) if qc.has_method("get_marginal") else 0.5
		if north != "":
			out[north] = {"q": q, "p": 1.0 - p1, "pole": 0}
		if south != "":
			out[south] = {"q": q, "p": p1, "pole": 1}
	return out

# =============================================================================
# MARKET BODY (Y tab — offer pool with provenance)
# =============================================================================

# =============================================================================
# COMMITMENTS BODY (U tab — only player-accepted, no ARC)
# =============================================================================

# =============================================================================
# DEALS BODY (Y tab): offers and held deals, one page of glyph lines
# =============================================================================
#
# One page, built on GlyphPage. A section is a scope, `faction/<issuer>@tag`
# (GlyphLanguage.faction_scope); under it each deal is a line of the language:
#
#   an offer   |4🍞⟩⟨3~🌾|            the ask carries ~ while its quote is live
#              |4🍞⟩⟨3~🌾|  2🌾 ▲     ▲ ▼ say it moved since you last looked (the
#                                        count is where it stood then)
#   a trade    |4🍞⟩⟨3🌾 1🧺|         a table price: nothing moves, no ~
#   a held deal|4🍞⟩⟨3🌾 1🧺|  1🧺  🚦✅   lit; the count after it is what is still
#                                        owed, the light says whether the next piece is covered
#   a channel  |🌊⟩⟨🌾|  2🌾            an edge, its cost after it
#
# A held deal holds one hand per undelivered piece (QuestManager.HANDS_MAX).

## The scope of an issuer's section: the poles its stalls here are written in.
func _issuer_scope(issuer: String, entries: Array) -> String:
	var pairs: Array = []
	var seen := {}
	for e in entries:
		var d: Dictionary = e.get("data", {})
		var bname := str(d.get("biome_name", d.get("biome", "")))
		var biome = _resolve_live_biome(bname)
		if biome == null and current_biome != null and bname == _board_biome_name():
			biome = current_biome
		var qc = biome.quantum_computer if biome != null and "quantum_computer" in biome else null
		if qc == null or qc.register_map == null:
			continue
		var emojis: Array = Deal.ask_of(d).keys() + Deal.pay_of(d).keys()
		for em in emojis:
			var qi: int = qc.qubit(str(em)) if qc.has_method("qubit") else -1
			if qi < 0:
				continue
			var pair = qc.get_emoji_pair_for_qubit(qi) if qc.has_method("get_emoji_pair_for_qubit") else null
			if not (pair is Dictionary):
				continue
			var north := str(pair.get("north", pair.get("pole_0", "")))
			var south := str(pair.get("south", pair.get("pole_1", "")))
			var key := IconNames.key(north, south)
			if not seen.has(key):
				seen[key] = true
				pairs.append([north, south])
	return GlyphLanguage.faction_scope(issuer, pairs)


## The ordered offers a board shows: the live faction's stalls first, then the urgent
## trades (staples first), the rest of the market, channels, and the calm trades. (What
## the old Market ring did; the page groups them under their issuer.)
func _ordered_offers() -> Array:
	var normal: Array = []
	var urgent: Array = []
	var calm: Array = []
	var channels: Array = []
	for o in _get_visible_offers():
		if not (o is Dictionary):
			continue
		if _is_supply(o):
			if _supply_urgent(o):
				urgent.append(o)
			else:
				calm.append(o)
		elif _is_channel_offer(o):
			channels.append(o)
		else:
			normal.append(o)
	var out: Array = []
	var want := _live_board_faction()
	var lead_n := 0
	if want != "":
		while lead_n < normal.size() and str(normal[lead_n].get("faction", "")) == want:
			lead_n += 1
	for i in range(lead_n):
		out.append(normal[i])
	# The economy loop's staples (👥 strike · 🍞 attend · 🧺 gather) lead their group:
	# with none of them the loop cannot turn, so they are the rescue a stranded player
	# is looking for.
	out.append_array(_staples_first(urgent))
	for i in range(lead_n, normal.size()):
		out.append(normal[i])
	out.append_array(channels)
	out.append_array(_staples_first(calm))
	return out


## Every deal the page can show, flat and ungrouped: held ones (lit) first, then offers.
## History view: the contracts that are over.
func _deal_entries() -> Array:
	var seq: Array = []
	if _deals_view == "history":
		var done: Array = []
		if quest_manager:
			if "completed_quests" in quest_manager and quest_manager.completed_quests is Array:
				done.append_array(quest_manager.completed_quests)
			if "failed_quests" in quest_manager and quest_manager.failed_quests is Array:
				done.append_array(quest_manager.failed_quests)
		# Newest first by terminal timestamp.
		done.sort_custom(func(a, b):
			return int(a.get("completed_at", a.get("failed_at", 0))) > int(b.get("completed_at", b.get("failed_at", 0))))
		for q in done:
			seq.append({"kind": "history", "data": q})
		return seq
	# Insertion (dict) order of the held list is a CONTRACT: the arc claim flow
	# re-selects index 0 after a list shift, and reordering broke the campaign.
	# commitment_quests() filters out auto-advancing tutorial steps (contract
	# purity); the fallback keeps test mocks and older stubs working unfiltered.
	if quest_manager and quest_manager.has_method("commitment_quests"):
		for q in quest_manager.commitment_quests():
			seq.append({"kind": "held", "data": q})
	elif quest_manager and "active_quests" in quest_manager and quest_manager.active_quests is Dictionary:
		for q in quest_manager.active_quests.values():
			seq.append({"kind": "held", "data": q})
	# Merchant channels you hold ride after the deliveries (they take no hand).
	for ch in _channel_rows():
		seq.append({"kind": "held", "data": ch})
	for o in _ordered_offers():
		seq.append({"kind": "offer", "data": o})
	return seq


## The page's rows, grouped under their issuer: sections in order of first appearance,
## held deals before offers inside one (each row {kind, data, issuer}).
func _deal_rows() -> Array:
	var order: Array = []
	var held_by: Dictionary = {}
	var rest_by: Dictionary = {}
	for e in _deal_entries():
		var d = e.get("data", {})
		if not (d is Dictionary):
			continue
		var who := str(d.get("faction", "")).strip_edges()
		if who == "":
			who = "the Bath" if _is_channel(d) or _is_channel_offer(d) else "unsigned"
		if not held_by.has(who):
			order.append(who)
			held_by[who] = []
			rest_by[who] = []
		var row := {"kind": str(e.get("kind", "offer")), "data": d, "issuer": who}
		if str(row["kind"]) == "offer":
			rest_by[who].append(row)
		else:
			held_by[who].append(row)
	var rows: Array = []
	for who in order:
		rows.append_array(held_by[who])
		rows.append_array(rest_by[who])
	return rows


## "moved since you last looked": the board remembers the marginal and the ask each live
## offer showed when it was last selected, locked or accepted (state of this board only,
## never saved). A row is NEWS when the relative entropy of its marginal now from then
## would make a mention more likely than not (GlyphLanguage.mention_probability > 1/2:
## a coin wobbling .5 to .6 is quiet, a certainty breaking .9 to .1 is news).
var _shown: Dictionary = {}    # offer id → {p, ask}


func _looked_at(offer: Dictionary) -> void:
	if offer.is_empty() or not offer.has("id"):
		return
	_shown[offer.get("id")] = {"p": float(offer.get("quote_p", 0.5)), "ask": int(offer.get("quantity", 0))}


## ▲ or ▼ with the ask it moved from, or {} when this offer is quiet.
func _news_of(offer: Dictionary) -> Dictionary:
	if _is_supply(offer) or _is_channel_offer(offer) or bool(offer.get("locked", false)):
		return {}
	var id = offer.get("id", null)
	if id == null:
		return {}
	if not _shown.has(id):
		_looked_at(offer)
		return {}
	var then: Dictionary = _shown[id]
	var d := GlyphLanguage.relative_entropy(float(offer.get("quote_p", 0.5)), float(then.get("p", 0.5)))
	if GlyphLanguage.mention_probability(d) <= 0.5:
		return {}
	var now := int(offer.get("quantity", 0))
	var was := int(then.get("ask", now))
	if now == was:
		return {}
	return {"dir": "up" if now > was else "down", "was": was}


## The sentence of one deal line, WITHOUT its scope (the page prints the scope above).
func _deal_line_text(row: Dictionary) -> String:
	var d: Dictionary = row["data"]
	var kind := str(row["kind"])
	if _is_channel(d) or _is_channel_offer(d):
		return _channel_line_text(d, kind)
	var ask := Deal.ask_of(d)
	if ask.is_empty() or Deal.pay_of(d).is_empty():
		return _other_commitment_text(d, kind)
	var live := kind == "offer" and not _is_supply(d) and not bool(d.get("locked", false))
	var text := Deal.operator_text(d, live)
	if kind == "offer":
		var news := _news_of(d)
		if not news.is_empty():
			var res: String = str(ask.keys()[0])
			text += "%s%s %s" % [GlyphLanguage.CLAUSE_SEP, GlyphLanguage.count(res, int(news["was"])),
					"▲" if str(news["dir"]) == "up" else "▼"]
		return text
	# Held or over. What is still owed, once some piece has landed.
	var left := Deal.pieces_left(d)
	if kind == "held" and left.size() < ask.size():
		var owed := {}
		for e in left:
			owed[e] = ask[e]
		text += GlyphLanguage.CLAUSE_SEP + GlyphLanguage.counts(owed)
	if kind == "history":
		return text + GlyphLanguage.CLAUSE_SEP + GlyphLanguage.light(str(d.get("status", "")) == "completed")
	# The light: green when the wallet covers a piece (R lands it), red when it covers none.
	var lamp = null
	var econ = _get_economy()
	if econ != null and not left.is_empty():
		lamp = false
		for e in left:
			if int(econ.get_resource(str(e))) >= int(ask[e]):
				lamp = true
				break
	return text + GlyphLanguage.CLAUSE_SEP + GlyphLanguage.light(lamp)


## A channel: the edge it flips (§13) and, for an offer, its cost after it.
func _channel_line_text(d: Dictionary, kind: String) -> String:
	var north := str(d.get("north", ""))
	var south := str(d.get("south", ""))
	var export := str(d.get("direction", "")) == "export"
	var into := south if export else north
	var from_pole := north if export else south
	var text := ""
	if into != "" and from_pole != "":
		text = GlyphLanguage.operator(into, from_pole)
	if kind == "offer":
		var cost = d.get("cost", {})
		if text != "" and cost is Dictionary and not (cost as Dictionary).is_empty():
			var fee := {}
			for k in cost:
				if int(cost[k]) > 0:
					fee[str(k)] = int(cost[k])
			if not fee.is_empty():
				return text + GlyphLanguage.CLAUSE_SEP + GlyphLanguage.counts(fee)
		return text if text != "" else _fallback_line(d, null)
	if text == "":
		text = _fallback_line(d, null)
		return text
	return text + GlyphLanguage.CLAUSE_SEP + GlyphLanguage.light(str(d.get("status", "")) == "flowing")


## A held commitment that is not a delivery (a quantum ask). An amplitude ask is a
## threshold, a charge (§16); anything else is a ledger line carrying only its light.
func _other_commitment_text(q: Dictionary, kind: String) -> String:
	var obs := str(q.get("observable", ""))
	var lamp = null
	if kind == "history":
		lamp = str(q.get("status", "")) == "completed"
	elif str(q.get("status", "")).to_lower() == "ready":
		lamp = true
	if obs.begins_with("population:"):
		var atom := obs.trim_prefix("population:")
		var cmp := ">=" if str(q.get("comparison", ">")) in [">", ">="] else "<="
		var gate := GlyphLanguage.threshold(atom, cmp, clampf(float(q.get("target", 0.5)), 0.0, 1.0),
				clampf(float(q.get("progress", 0.0)), 0.0, 1.0))
		if gate != "":
			return gate + GlyphLanguage.CLAUSE_SEP + GlyphLanguage.light(lamp)
	return _fallback_line(q, lamp)


func _fallback_line(q: Dictionary, lamp) -> String:
	return "%s%s%s" % [GlyphLanguage.ledger_scope(str(q.get("faction", "held")), []), GlyphLanguage.CLAUSE_SEP, GlyphLanguage.light(lamp)]


## One token list per line, every token a target: a click selects the row (a verb is
## R, F, Q: a click never accepts or delivers).
func _line_tokens(text: String, row_index: int) -> Array:
	var tokens: Array = GlyphLineScript.tokens_from_text(text)
	for t in tokens:
		t["activate"] = _select.bind(row_index)
	return tokens


## The sections the page shows: [{scope, lines, marks, rows}].
func _deal_sections(rows: Array) -> Array:
	var sections: Array = []
	var i := 0
	while i < rows.size():
		var who := str(rows[i]["issuer"])
		var j := i
		var group: Array = []
		while j < rows.size() and str(rows[j]["issuer"]) == who:
			group.append(rows[j])
			j += 1
		var scope := _issuer_scope(who, group)
		var lines: Array = []
		var marks: Array = []
		for k in range(group.size()):
			var text := _deal_line_text(group[k])
			lines.append(_line_tokens(text, i + k))
			var d: Dictionary = group[k]["data"]
			marks.append("lit" if str(group[k]["kind"]) == "held" else ("locked" if bool(d.get("locked", false)) else ""))
		# Keep the canonical sentence intact for the scope parser and snapshots.
		var header := scope
		var identity := IconNames.faction_label(who)
		if identity != who:
			header += identity.trim_prefix(who)
		sections.append({"scope": scope, "header": header, "lines": lines, "marks": marks})
		i = j
	return sections


func _build_deals_body() -> void:
	# Cross-pointer (playtest 2026-08-24: two blind mouse seats searched THIS board for a
	# pending STORY offer and burned ~20% of their runs before finding the Arc). Story
	# offers live on the Arc — say so, right where the search happens, only while one pends.
	if quest_manager and "story_offers" in quest_manager \
			and quest_manager.story_offers is Dictionary \
			and not quest_manager.story_offers.is_empty():
		var pending: int = quest_manager.story_offers.size()
		_body_box.add_child(_make_muted_label(
			"📜 %d story offer%s waiting on the ARC, not this board — %s"
			% [pending, "s" if pending > 1 else "", SurfaceRooms.walk_open_offers("X")], 11))
	if _deals_view == "history":
		_body_box.add_child(_make_muted_label("history  ·  [4] back to the open deals", 11))
	else:
		_body_box.add_child(_make_muted_label(_hands_words(), 11))
	var rows: Array = _deal_rows()
	_reanchor_selection(rows)
	if rows.is_empty():
		var empty_msg: String = "no past contracts yet" if _deals_view == "history" else _market_status_note
		if empty_msg == "":
			empty_msg = "no offers here yet"
		if _deals_view != "history":
			empty_msg += "\nthe market follows your active biome — walk somewhere with factions, or press a row key [G H J K L ;] for details"
		_body_box.add_child(_make_muted_label(empty_msg, 12))
		return
	_selected_index = clampi(_selected_index, 0, rows.size() - 1)
	var page = _ensure_deals_page()
	var sections := _deal_sections(rows)
	var sig := JSON.stringify([sections.map(func(s): return [s["scope"], s["marks"], (s["lines"] as Array).map(func(l): return _tokens_sig(l))])])
	if sig != _deals_sig:
		_deals_sig = sig
		page.set_sections(sections)
	if page.selected_row() != _selected_index:
		_syncing_page = true
		page.select_row(_selected_index)
		_syncing_page = false
	if page.get_parent() == null:
		_body_box.add_child(page)
	else:
		_body_box.move_child(page, -1)
		page.show()
	for slot in range(page.rows_on_page()):
		var line_node = page.visible_line(slot)
		if line_node != null and slot < ITEM_KEYS.size():
			ObjectiveTargets.register(ObjectiveTargets.row_id(ITEM_KEYS[slot]), line_node)
	var detail := _deal_detail_text(rows[_selected_index])
	if detail != "":
		var lbl := _make_muted_label(detail, 11)
		lbl.name = "DealDetail"
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_body_box.add_child(lbl)


func _tokens_sig(tokens: Array) -> String:
	var out := ""
	for t in tokens:
		out += GlyphLineScript.token_text(t) + "|"
	return out


var _deals_page = null
var _deals_sig: String = ""
var _syncing_page := false


func _ensure_deals_page():
	if _deals_page == null or not is_instance_valid(_deals_page):
		_deals_page = GlyphPageScript.new()
		_deals_page.name = "DealsPage"
		_deals_page.set_row_keys(ITEM_KEYS)
		_deals_sig = ""
		_deals_page.selection_changed.connect(_on_page_selection)
		_deals_page.page_changed.connect(func(_p: int) -> void: _disarm_abandon(true))
	return _deals_page


func _on_page_selection(row: int) -> void:
	if _syncing_page or row == _selected_index:
		return
	_select(row)


## "hands 2/6 · 4 open  ·  locks 1/3 [F]". Hands are the six faces of a block: each
## undelivered piece of a held deal takes one.
func _hands_words() -> String:
	var held_n: int = quest_manager.hands_held() if quest_manager and quest_manager.has_method("hands_held") else 0
	var cap: int = QuestManager.HANDS_MAX
	var free_n: int = maxi(0, cap - held_n)
	var hands := "hands %d/%d" % [held_n, cap]
	if free_n == 0:
		hands += " — full. deliver or abandon a held deal to take another"
	else:
		hands += " · %d open" % free_n
	# Prices move with ρ; F locks one in place without taking a hand.
	var lattice = _market_lattice()
	if lattice != null and lattice.has_method("locked_count"):
		hands += "  ·  locks %d/%d [F]" % [lattice.locked_count(), MarketLattice.LOCK_SLOTS]
	return hands


## The selected row's one muted line: provenance, lock and pieces: what the glyph
## line does not carry.
func _deal_detail_text(row: Dictionary) -> String:
	var d: Dictionary = row["data"]
	var kind := str(row["kind"])
	if _is_channel(d):
		return "    ⇄ channel on %s Q%d · %s" % [str(d.get("biome", "")), int(d.get("register_id", -1)), _channel_flow_words(d)]
	if _is_channel_offer(d):
		return "    ⇄ channel on %s Q%d · open ground · runs until you close it (Merchant F, or Q on this page)" % [
			str(d.get("biome", "")), int(d.get("register_id", -1))]
	var parts: PackedStringArray = []
	if kind == "offer":
		if _is_supply(d):
			parts.append("⇄ trade · table price, it doesn't move — on the %s board while you're short" % str(d.get("biome", "")))
		else:
			var a := str(d.get("pair_a", ""))
			var b := str(d.get("pair_b", str(d.get("biome", ""))))
			if a != "" and b != "":
				parts.append("from %s ⊗ %s · τ=%.2f" % [a, b, float(d.get("tension", 0.0))])
			else:
				parts.append("from %s · τ=%.2f" % [b, float(d.get("tension", 0.0))])
			var lock := _lock_words(d)
			if lock != "":
				parts.append(lock)
			var rep := float(d.get("standing_reward_bonus", 0.0))
			if rep > 0.005:
				parts.append("⭐ pays +%d%% for your standing" % int(round(rep * 100.0)))
		var need := Deal.hands_needed(d)
		if need > 1:
			parts.append("needs %d hands" % need)
	else:
		var total := Deal.pieces(d).size()
		if total > 0:
			parts.append("pieces %d of %d" % [total - Deal.pieces_left(d).size(), total])
		var body := str(d.get("body", "")).strip_edges()
		if kind == "held" and body != "":
			parts.append(body)
	return "    " + "  ·  ".join(parts) if not parts.is_empty() else ""


## "🔒 held 42s · now 9▼" on a locked offer: the time left and where the live price went.
static func _lock_words(offer: Dictionary) -> String:
	if not bool(offer.get("locked", false)):
		return ""
	var left := int(ceil(float(offer.get("lock_seconds_left", 0.0))))
	var note := "🔒 held %ds" % left
	if offer.has("live_ask"):
		var live := int(offer.get("live_ask", 0))
		var ask := int(offer.get("quantity", 0))
		var dir := "▲" if live > ask else ("▼" if live < ask else "=")
		note += " · now %d%s" % [live, dir]
	return note


func _channel_flow_words(q: Dictionary) -> String:
	var p := float(q.get("p", -1.0))
	var credited := int(q.get("credited", 0))
	var parts: PackedStringArray = ["rate %.2f" % float(q.get("rate", 0.0))]
	if p >= 0.0:
		parts.append("p(%s) %.2f" % [str(q.get("resource", "")), p])
	if str(q.get("direction", "")) == "export" and str(q.get("channel_kind", "")) != "dephase":
		parts.append("credited %s" % GlyphLanguage.count(str(q.get("north", "")), credited))
	var stake := int(q.get("live_stake", -1))
	if stake >= 0:
		parts.append("signing now %d%s" % [stake, str(q.get("resource", ""))])
	if str(q.get("status", "")) == "sealed":
		parts.append("sealed ground — it doesn't tick here")
	return " · ".join(parts)


## The selected row follows the deal it was on, not the index (the page re-sorts live).
func _reanchor_selection(rows: Array) -> void:
	if frame_id != FRAME_DEALS or _pinned_market_id == null:
		return
	for i in range(rows.size()):
		var d = rows[i].get("data", {})
		if d is Dictionary and d.get("id") == _pinned_market_id:
			_selected_index = i
			return


## The page re-sorts live (by what you hold; supply trades move between the urgent and
## calm groups as staples change), so an index can point at a different offer a moment
## later: wave 26's distractible pressed L then R and took a 231👥 contract that was not
## the row on screen. The pick pins the offer's id; rendering and the verbs re-find it
## before acting.
var _pinned_market_id = null
var _pick_cleared := false


func _pin_selection() -> void:
	_pinned_market_id = null
	if frame_id != FRAME_DEALS:
		return
	var rows: Array = _deal_rows()
	if _selected_index >= 0 and _selected_index < rows.size():
		var d = rows[_selected_index].get("data", {})
		if d is Dictionary and d.has("id"):
			_pinned_market_id = d.get("id")


func _selected_row() -> Dictionary:
	if frame_id != FRAME_DEALS:
		return {}
	var rows: Array = _deal_rows()
	_reanchor_selection(rows)
	if _selected_index < 0 or _selected_index >= rows.size():
		return {}
	return rows[_selected_index]


func _get_selected_offer() -> Dictionary:
	var row: Dictionary = _selected_row()
	if str(row.get("kind", "")) != "offer":
		return {}
	var data = row.get("data", {})
	return data if data is Dictionary else {}


## The held (or finished) deal under the cursor, {} on an offer.
func _selected_held_quest() -> Dictionary:
	var row: Dictionary = _selected_row()
	if str(row.get("kind", "")) not in ["held", "history"]:
		return {}
	var data = row.get("data", {})
	return data if data is Dictionary else {}


## E on the selected row: the faction card, the physics behind a quote, or a held deal's text.
func _deal_inspect_text() -> String:
	var row: Dictionary = _selected_row()
	if row.is_empty():
		return ""
	if str(row.get("kind", "")) != "offer":
		var held_q = row.get("data", {})
		return _held_inspect_text(held_q if held_q is Dictionary else {})
	var offer: Dictionary = row.get("data", {})
	if offer.is_empty():
		return ""
	if _is_channel_offer(offer):
		return _channel_inspect_text(offer)
	var proj: Dictionary = offer.get("market_projection", {})
	var lines: Array[String] = []
	lines.append("%s · %s" % [str(offer.get("faction", "?")), Deal.operator_text(offer, false)])
	lines.append("[M %.2f s%.2f a%.2f e%+.2f]" % [
		float(proj.get("market_score", 0.0)),
		float(proj.get("scarcity", 0.0)),
		float(proj.get("alignment", 0.0)),
		float(proj.get("directional_edge", 0.0)),
	])
	# Faction↔biome resonance: how the faction's 12 axial preferences sit with
	# this biome's live quantum observables (FactionStateMatcher). Physics-derived
	# mood, not flavor dice.
	if offer.has("faction_alignment"):
		var res: float = float(offer.get("faction_alignment", 0.0))
		lines.append("resonance %.2f — %s" % [res, _resonance_gloss(res)])
		var prefs := str(offer.get("faction_preferences", ""))
		if prefs != "":
			lines.append("their axioms: %s" % prefs)
		# The scalar decomposed: the axiom that sings and the one that grates —
		# explain_alignment rows, the same terms the resonance number averages.
		var best: Dictionary = {}
		var worst: Dictionary = {}
		for r in offer.get("faction_axiom_rows", []):
			if not (r is Dictionary) or not bool(r.get("known", false)):
				continue
			if best.is_empty() or float(r.fit) > float(best.fit):
				best = r
			if worst.is_empty() or float(r.fit) < float(worst.fit):
				worst = r
		if not best.is_empty():
			lines.append("sings: %s — they want %s, it reads %s (%.2f)" % [
					str(best.channel), str(best.want), str(best.have), float(best.fit)])
		if not worst.is_empty() and str(worst.get("channel", "")) != str(best.get("channel", "")):
			lines.append("grates: %s — they want %s, it reads %s (%.2f)" % [
					str(worst.channel), str(worst.want), str(worst.have), float(worst.fit)])
	# Player↔faction kinship: how they sit with who YOU are becoming — geometric
	# mean of per-axis agreement between your identity ρ's principal axes and
	# their live alignment (FactionDensityMatrix.kinship; Core/Documentation/glossary/soul.md).
	var kin_farm = InstrumentLocator.resolve_active_farm(self)
	if kin_farm != null and ("faction_density" in kin_farm) and kin_farm.faction_density != null \
			and kin_farm.faction_density.has_method("kinship"):
		var reg = kin_farm.faction_density.get_registry()
		var fac = reg.get_by_name(str(offer.get("faction", ""))) if reg != null else null
		var kin: float = kin_farm.faction_density.kinship(fac)
		if kin >= 0.0:
			lines.append("they and you: %.2f — %s" % [kin, FactionDensityMatrix.kinship_gloss(kin)])
	var explanation = offer.get("market_explanation", [])
	if explanation is Array:
		for line in explanation:
			lines.append(str(line))
	var farm = InstrumentLocator.resolve_active_farm(self)
	var card_tip: String = _faction_card_tooltip(str(offer.get("faction", "")), farm)
	if card_tip != "":
		lines.append("")
		lines.append(card_tip)
	return "\n".join(lines)


func _held_inspect_text(quest: Dictionary) -> String:
	if quest.is_empty():
		return ""
	if _is_channel(quest):
		return _channel_inspect_text(quest)
	var farm = InstrumentLocator.resolve_active_farm(self)
	# Face is the operator line. E holds the what, the how, and the math.
	var lines: Array[String] = []
	lines.append("%s · %s" % [str(quest.get("faction", "?")), _commitment_ask_text(quest, true)])
	var body_text := str(quest.get("body", "")).strip_edges()
	if body_text != "":
		lines.append(body_text)
	var hint := str(quest.get("tutorial_hint", "")).strip_edges()
	if hint == "":
		hint = str(quest.get("hint", "")).strip_edges()
	if hint != "":
		lines.append(hint)
	var card_tip: String = _faction_card_tooltip(str(quest.get("faction", "")), farm)
	if card_tip != "":
		lines.append(card_tip)
	return "\n".join(lines)


func _commitment_ask_text(quest: Dictionary, show_held: bool = false) -> String:
	var t = quest.get("type", QuestTypes.Type.DELIVERY)
	var ti := int(t) if (typeof(t) == TYPE_INT or typeof(t) == TYPE_FLOAT) else int(QuestTypes.Type.DELIVERY)
	if ti == int(QuestTypes.Type.DELIVERY) and not Deal.ask_of(quest).is_empty():
		var text := Deal.operator_text(quest, false)
		if show_held:
			var econ = _get_economy()
			var holds: PackedStringArray = []
			for e in Deal.pieces_left(quest):
				var have := int(econ.get_resource_units(str(e))) if econ != null else 0
				holds.append("%s %d of %d held" % [e, have, int(Deal.ask_of(quest)[e])])
			if not holds.is_empty():
				return "%s  (%s)" % [text, ", ".join(holds)]
		return text
	if quest.has("observable"):
		var obs_label := str(quest.get("observable", "?"))
		# Player-facing names for internal observable keys.
		if obs_label == "max_mutual_information":
			obs_label = "entanglement (MI)"
		elif obs_label.begins_with("population:"):
			obs_label = "%s population" % obs_label.trim_prefix("population:")
		elif obs_label.begins_with("balance:"):
			var pr := obs_label.trim_prefix("balance:").split("/")
			if pr.size() == 2:
				obs_label = "%s over %s" % [pr[0], pr[1]]
		return "%s → %.2f" % [obs_label, float(quest.get("target", 0.0))]
	if quest.has("target_coherence"):
		return "coherence → %.2f" % float(quest.get("target_coherence", 0.0))
	# Composed (multi) asks: predicates joined as threads of one weave.
	var preds = quest.get("state_predicates", [])
	if preds is Array and not preds.is_empty():
		var parts: Array[String] = []
		for p in preds:
			if p is Dictionary:
				parts.append(PredicateGloss.summary(p, quest_manager))
		if not parts.is_empty():
			return " ∧ ".join(parts)
	return QuestTypes.get_type_name(ti)


func _selected_label_for_tab() -> String:
	match frame_id:
		FRAME_MANIFOLD:
			_ensure_biome()
			if current_biome == null:
				return ""
			var qc = current_biome.quantum_computer if "quantum_computer" in current_biome else null
			if qc == null or qc.register_map == null:
				return ""
			if _selected_index < 0 or _selected_index >= int(qc.register_map.num_qubits):
				return ""
			var pair: Dictionary = qc.get_emoji_pair_for_qubit(_selected_index) if qc.has_method("get_emoji_pair_for_qubit") else {}
			return "Q%d %s" % [_selected_index, IconNames.label(str(pair.get("north", "")), str(pair.get("south", "")))]
		FRAME_DEALS:
			var row: Dictionary = _selected_row()
			var data = row.get("data", {})
			if not (data is Dictionary) or data.is_empty():
				return ""
			if str(row.get("kind", "")) == "offer":
				var line := Deal.operator_text(data, false)
				return line if line != "" else str(data.get("faction", ""))
			return _commitment_ask_text(data, true)
	return ""


func _current_row_count() -> int:
	match frame_id:
		FRAME_DEALS:
			return _deal_rows().size()
		FRAME_MANIFOLD:
			return _manifold_row_count()
		_:
			return MAX_VISIBLE_ITEMS


## For the Guide's key chords: where row `i` of the deals page sits. A page is one
## issuer's slice of at most six lines, so the page and slot are the page's own, not i / 6.
func deal_page() -> int:
	return _deals_page.page() if _deals_page != null and is_instance_valid(_deals_page) else 0


func deal_page_of(i: int) -> int:
	return _deals_page.page_of(i) if _deals_page != null and is_instance_valid(_deals_page) else i / MAX_VISIBLE_ITEMS


func deal_slot_of(i: int) -> int:
	if _deals_page != null and is_instance_valid(_deals_page):
		return i - _deals_page.first_row_of_page(_deals_page.page_of(i))
	return i % MAX_VISIBLE_ITEMS


## Row index of the held deal `quest_id` on the open-deals page, -1 when it is not there.
func deal_row_of_held(quest_id: int) -> int:
	var rows: Array = _deal_rows()
	for i in range(rows.size()):
		var d = rows[i].get("data", {})
		if str(rows[i].get("kind", "")) == "held" and d is Dictionary and int(d.get("id", -1)) == quest_id:
			return i
	return -1


## The key that addresses row `i` on the page showing now: "G".."; ", or "" when the
## row is on another page.
func _row_key(i: int) -> String:
	var vis: int = i - _page_first_row()
	if vis >= 0 and vis < ITEM_KEYS.size() and vis < _current_row_count():
		return str(ITEM_KEYS[vis])
	return ""


## Market stalls are fillable deliveries. Arc / standing quests (mill
## apprentice) live on Arc — parking them on this page made R "Go there" and
## dumped lost-lambs to the farm (waves 10-11).
func _is_fill_stall(q: Dictionary) -> bool:
	return not Deal.ask_of(q).is_empty()


## Banner cue while this board is open. Names the next pressable key for
## the live faction's deal: Accept / Deliver / Refresh. Does not accept
## or fill for them.
func board_walk_cue(q: Dictionary) -> String:
	var want := str(q.get("faction", "")).strip_edges()
	var held_cue := _held_walk_cue(want)
	if held_cue != "":
		return held_cue
	if frame_id != FRAME_DEALS:
		return "▸ %s" % SurfaceRooms.tab_cue(SurfaceRooms.KEY_OFFERS, SurfaceRooms.NAME_DEALS).trim_prefix("▸ ")
	var rows: Array = _deal_rows()
	for i in range(rows.size()):
		var entry: Dictionary = rows[i]
		var data = entry.get("data", {})
		if not (data is Dictionary) or str(entry.get("kind", "")) != "offer":
			continue
		if _is_supply(data):
			continue
		var fac := str(data.get("faction", ""))
		if want != "" and fac != want:
			continue
		if i == _selected_index:
			return "▸ [R] Accept"
		var key := _row_key(i)
		if key == "":
			return "▸ [R] Accept"
		return "▸ [%s] for details, [R] Accept" % key
	if want != "":
		return "▸ no %s offer yet — walk the market, or [Y] to look again" % want
	return "▸ [E] Refresh"


## A deal already accepted is delivered on this same page, lit.
## "" when `want`'s board holds none.
func _held_walk_cue(want: String) -> String:
	var rows: Array = _deal_rows() if _deals_view != "history" else []
	for i in range(rows.size()):
		var entry: Dictionary = rows[i]
		var data = entry.get("data", {})
		if str(entry.get("kind", "")) != "held" or not (data is Dictionary):
			continue
		if not _is_fill_stall(data) or _is_supply(data):
			continue
		if want != "" and str(data.get("faction", "")) != want:
			continue
		var short: Dictionary = _held_shortfall(data)
		if not short.is_empty():
			var res := str(short.get("res", "?"))
			var have := int(short.get("have", 0))
			var need := int(short.get("need", 0))
			# Wave 14 lost-lamb: 104/221 and the cue still named Deliver.
			if have * 2 < need:
				return "▸ ESC closes — stall %s %d of %d" % [res, need, have]
			return "▸ ESC closes — gather %s %d of %d" % [res, need, have]
		var verb := "Claim" if str(data.get("status", "")).to_lower() == "ready" else "Deliver"
		if frame_id != FRAME_DEALS:
			return "▸ [Y] then [R] %s" % verb
		if i == _selected_index:
			return "▸ [R] %s" % verb
		var key := _row_key(i)
		if key == "":
			return "▸ [R] %s" % verb
		return "▸ [%s] then [R] %s" % [key, verb]
	return ""


## READY claim on this page (wave 15 literalist).
func claim_walk_cue(q: Dictionary) -> String:
	if frame_id != FRAME_DEALS:
		return "▸ [Y] then [R] Claim"
	var want_id := int(q.get("id", -1))
	var want := str(q.get("faction", "")).strip_edges()
	var rows: Array = _deal_rows()
	for i in range(rows.size()):
		var entry: Dictionary = rows[i]
		var data = entry.get("data", {})
		if str(entry.get("kind", "")) != "held" or not (data is Dictionary):
			continue
		if str(data.get("status", "")).to_lower() != "ready":
			continue
		var id_hit: bool = want_id >= 0 and int(data.get("id", -2)) == want_id
		var fac_hit: bool = want != "" and str(data.get("faction", "")) == want
		if not id_hit and not fac_hit:
			continue
		if i == _selected_index:
			return "▸ [R] Claim"
		var key := _row_key(i)
		if key == "":
			return "▸ [R] Claim"
		return "▸ [%s] then [R] Claim" % key
	return "▸ [Y] then [R] Claim"


## Supply walk while this board is open (UIProgression._supply_walk_line):
## ONE next key toward the trade that pays `emoji`: the Deals tab [Y],
## the row key, then [R] Accept / [R] Deliver. "" when this board does not
## carry that trade. Never accepts or delivers for them.
func supply_walk_cue(emoji: String) -> String:
	var tag := "the %s trade" % emoji
	if frame_id != FRAME_DEALS or _deals_view == "history":
		return "▸ Deals [Y] — %s" % tag
	var rows: Array = _deal_rows()
	for i in range(rows.size()):
		var data = rows[i].get("data", {})
		if not (data is Dictionary) or not _is_supply(data) or str(data.get("supply_emoji", "")) != emoji:
			continue
		return _supply_row_cue(data, str(rows[i].get("kind", "")), i)
	return ""


func _supply_row_cue(q: Dictionary, kind: String, i: int) -> String:
	var deal := _supply_deal_words(q)
	var verb := "Deliver" if kind == "held" else "Accept"
	if kind == "held":
		var econ = _get_economy()
		var give := Deal.ask_of(q)
		for k in Deal.pieces_left(q):
			var have := int(econ.get_resource(str(k))) if econ else 0
			if have < int(give[k]):
				return "▸ ESC closes — the trade needs %s %d of %d" % [str(k), int(give[k]), have]
	if i == _selected_index:
		return "▸ [R] %s — %s" % [verb, deal]
	var vis: int = i - _page_first_row()
	if vis < 0:
		return "▸ [A] previous page — the %s trade" % str(q.get("supply_emoji", ""))
	if vis >= ITEM_KEYS.size():
		return "▸ [D] next page — the %s trade" % str(q.get("supply_emoji", ""))
	return "▸ [%s] then [R] %s — %s" % [str(ITEM_KEYS[vis]), verb, deal]


# =============================================================================
# CHANNELS — Merchant channels are contracts on this board (settle by flow)
# =============================================================================

static func _is_channel(q) -> bool:
	return q is Dictionary and bool(q.get("channel", false))


static func _is_channel_offer(q) -> bool:
	return q is Dictionary and bool(q.get("channel_offer", false))


const DIRECTION_ICON := {"import": "📥", "export": "📤"}
const KIND_ICON := {"thermal": "🌡", "dephase": "💨", "damp": "🌊"}


## The plot whose binding resolves to this register — the position the
## Merchant hat's own verbs (sign, settle) act on. INVALID when none does.
func _plot_for_register(biome_name: String, register_id: int) -> Vector2i:
	var farm = InstrumentLocator.resolve_active_farm(self)
	if farm == null or not ("grid" in farm) or farm.grid == null or register_id < 0:
		return GridSentinel.INVALID_POSITION
	var biome = farm.grid.get_biome(biome_name) if farm.grid.has_biome(biome_name) else null
	if biome == null:
		return GridSentinel.INVALID_POSITION
	for pos in farm.grid.get_plot_positions_for_biome(biome_name):
		var binding: Dictionary = LindbladHandler._resolve_axis_binding(farm, pos, biome)
		if int(binding.get("register_id", -1)) == register_id:
			return pos
	return GridSentinel.INVALID_POSITION


## Held channels, as Commitments rows. They take no hand: a channel is
## infrastructure on one register, at most one per register.
func _channel_rows() -> Array:
	var out: Array = []
	var lattice = _market_lattice()
	if lattice == null or not lattice.has_method("get_channels"):
		return out
	for c in lattice.get_channels():
		var st: Dictionary = lattice.channel_status(c)
		var axis: Dictionary = lattice._channel_pole(_resolve_live_biome(c.biome_name), c.register_id, c.channel_direction)
		out.append({
			"north": str(axis.get("north", "")),
			"south": str(axis.get("south", "")),
			"id": c.id,
			"channel": true,
			"status": "flowing" if bool(st.get("open", false)) else "sealed",
			"faction": c.faction if c.faction != "" else "the Bath",
			"resource": c.resource,
			"biome": c.biome_name,
			"biome_name": c.biome_name,
			"register_id": c.register_id,
			"direction": c.channel_direction,
			"channel_kind": c.channel_kind,
			"rate": c.channel_rate,
			"credited": int(st.get("credited", 0)),
			"p": float(st.get("p", -1.0)),
			"live_stake": int(st.get("live_stake", -1)),
			"signed_cost": c.signed_cost.duplicate(true),
			"plot_pos": _plot_for_register(c.biome_name, c.register_id),
		})
	return out


static func _cost_words(cost) -> String:
	var parts: PackedStringArray = []
	if cost is Dictionary:
		for k in cost:
			if int(cost[k]) > 0:
				parts.append("%d%s" % [int(cost[k]), str(k)])
	return " + ".join(parts) if not parts.is_empty() else "nothing"


## "📤 export 🌾→🌊 · 🌡 thermal · Village": export drains the north pole
## toward the south (and pays the north into the wallet), import pumps north.
func _channel_line(q: Dictionary) -> String:
	var n := str(q.get("north", ""))
	var s := str(q.get("south", ""))
	var flow := "%s→%s" % [n, s] if str(q.get("direction", "")) == "export" else "%s→%s" % [s, n]
	return "%s %s %s · %s %s · %s" % [
		str(DIRECTION_ICON.get(str(q.get("direction", "")), "⇄")),
		str(q.get("direction", "?")), flow,
		str(KIND_ICON.get(str(q.get("channel_kind", "")), "")), str(q.get("channel_kind", "?")),
		str(q.get("biome", "?"))]


## Channel offers for the board's biome, on open ground only: one per
## register with no channel, both directions (export only for dephase), at
## the Merchant hat's current kind. Live contracts — the heartbeat requotes
## them and F locks them like any offer. Locked ones are injected separately.
func _inject_channel_offers() -> void:
	_ensure_biome()
	var lattice = _market_lattice()
	if lattice == null or current_biome == null or not lattice.has_method("propose_channel_offers"):
		return
	var have := {}
	for o in _offer_pool:
		if o is Dictionary:
			have[o.get("id", null)] = true
	for c in lattice.propose_channel_offers(current_biome, _merchant_kind()):
		if c == null or c.is_locked() or have.has(c.id):
			continue
		var row := _channel_offer_row(c)
		if not row.is_empty():
			_offer_pool.append(row)
	MarketView.annotate(_offer_pool, _get_inventory())


func _merchant_kind() -> String:
	var kind := ToolConfig.get_frame_mode_name(ToolConfig.FRAME_MERCHANT)
	return kind if kind in ["thermal", "dephase", "damp"] else "thermal"


func _channel_offer_row(c) -> Dictionary:
	var pos := _plot_for_register(c.biome_name, c.register_id)
	if pos == GridSentinel.INVALID_POSITION:
		return {}
	var lattice = _market_lattice()
	var biome = _resolve_live_biome(c.biome_name)
	var q: Dictionary = lattice.channel_quote(biome, c.register_id, c.channel_direction, c.channel_kind) if lattice and biome else {}
	var fee_only: bool = c.channel_kind == "dephase"
	var row := {
		"north": str(q.get("north", "")),
		"south": str(q.get("south", "")),
		"id": c.id,
		"market_offer_id": c.id,
		"channel_offer": true,
		"status": "offered",
		"faction": c.faction if c.faction != "" else "the Bath",
		"resource": c.resource,
		"quantity": 0 if fee_only else c.ask(),
		"cost": q.get("cost", {}),
		"biome": c.biome_name,
		"biome_name": c.biome_name,
		"register_id": c.register_id,
		"plot_pos": pos,
		"direction": c.channel_direction,
		"channel_kind": c.channel_kind,
		"fee_only": fee_only,
		"reward_resources": {},
		"source": "channel",
		"pair_a": c.biome_name,
		"tension": 0.0,
	}
	row["body"] = "%s — signing takes %s; it runs until you close it" % [_channel_line(row), _cost_words(row["cost"])]
	return row


## R on a channel offer signs it through the Merchant hat's own verbs
## (QuantumInstrument.action_drain / action_pump on the register's plot): the
## same price (MarketLattice.channel_quote, the lock honoured), the same
## refusals. A channel takes no hand.
func _sign_channel_offer(offer: Dictionary) -> void:
	var inst = InstrumentLocator.resolve_quantum_instrument(self)
	var pos: Vector2i = offer.get("plot_pos", GridSentinel.INVALID_POSITION)
	if inst == null or pos == GridSentinel.INVALID_POSITION:
		_toast_feedback("✗ no plot carries this register — sign it from the Merchant hat [6]")
		return
	var ps: Array[Vector2i] = [pos]
	var kind := str(offer.get("channel_kind", "thermal"))
	var result: Dictionary
	if str(offer.get("direction", "")) == "import":
		result = inst.action_pump(ps, kind)
	else:
		result = inst.action_drain(ps, kind)
	if bool(result.get("success", false)):
		_drop_from_pool(offer.get("id", -1))
		_render_all()
		_toast_feedback("✓ channel signed — %s. It runs on Commitments [U] until you close it" % _channel_line(offer))
	else:
		_toast_feedback("✗ %s" % str(result.get("message", "couldn't sign this channel")))


## Close a held channel through the Merchant hat's own settle (free,
## standing-neutral, regime-blind). What already moved stays in the wallet.
func _close_channel_row(q: Dictionary) -> void:
	var inst = InstrumentLocator.resolve_quantum_instrument(self)
	var pos: Vector2i = q.get("plot_pos", GridSentinel.INVALID_POSITION)
	var ok := false
	if inst != null and pos != GridSentinel.INVALID_POSITION:
		var ps: Array[Vector2i] = [pos]
		ok = bool(inst.action_settle(ps).get("success", false))
	if not ok:
		# No plot maps to the register any more: clear the flags directly.
		var biome = _resolve_live_biome(str(q.get("biome", "")))
		var reg := int(q.get("register_id", -1))
		if biome != null and biome.quantum_computer != null and reg >= 0:
			var infra: Dictionary = biome.quantum_computer._ensure_register_infra(reg)
			infra["lindblad_pump_active"] = false
			infra["lindblad_drain_active"] = false
			infra["lindblad_harvest_visible"] = false
			infra.erase("lindblad_channel_kind")
		var lattice = _market_lattice()
		if lattice != null:
			lattice.close_channel(str(q.get("biome", "")), reg)
		ok = true
	_toast_feedback("✓ channel closed — %s. What moved stays in your wallet" % _channel_line(q))
	_render_all()


func _channel_inspect_text(q: Dictionary) -> String:
	var lines: Array[String] = []
	lines.append("%s · %s channel" % [str(q.get("faction", "?")), str(q.get("channel_kind", "?"))])
	lines.append(_channel_line(q))
	if _is_channel_offer(q):
		lines.append("signing takes %s · the stake moves with p (−kT·log p × standing)" % _cost_words(q.get("cost", {})))
	else:
		lines.append("signed for %s · rate %.2f · closing is free and leaves standing alone" % [
			_cost_words(q.get("signed_cost", {})), float(q.get("rate", 0.0))])
	lines.append("the physics is a Lindblad channel to the Bath; %s issues the contract" % str(q.get("faction", "?")))
	return "\n".join(lines)


func _faction_card_tooltip(quest_name: String, farm) -> String:
	if quest_name == "" or farm == null:
		return ""
	var card: Dictionary = FactionCard.gather(quest_name, farm)
	if not bool(card.get("present", false)):
		return ""
	var standing: float = float(card.get("standing", 0.0))
	var cloud_arr: Array = card.get("cloud", [])
	var biomes_arr: Array = card.get("biomes_of_presence", [])
	var lines: Array[String] = []
	lines.append("%s  ·  standing %+.2f" % [quest_name, standing])
	if not cloud_arr.is_empty():
		lines.append("speaks: " + " ".join(cloud_arr))
	if not biomes_arr.is_empty():
		lines.append("biomes: " + ", ".join(biomes_arr))
	return "\n".join(lines)


## Words for a faction's resonance with a biome — the alignment of its 12 axial
## preferences against the biome's live quantum observables, in [0, 1].
func _resonance_gloss(a: float) -> String:
	if a >= 0.75:
		return "this place sings to them"
	if a >= 0.55:
		return "at ease here"
	if a >= 0.35:
		return "wary of this place"
	return "restless — the biome grates on their axioms"


## Compact reward-payload summary for history rows.
func _format_reward_summary(rewards) -> String:
	if not (rewards is Dictionary):
		return ""
	var parts: Array[String] = []
	var resource_rewards = rewards.get("resource_rewards", {})
	if resource_rewards is Dictionary:
		for k in resource_rewards:
			parts.append(GlyphLanguage.count(str(k), int(resource_rewards[k])))
	var learned_pairs = rewards.get("learned_pairs", [])
	if learned_pairs is Array:
		for p in learned_pairs:
			if p is Dictionary:
				parts.append("%s/%s" % [str(p.get("north", "?")), str(p.get("south", "?"))])
	return "→ " + ", ".join(parts) if not parts.is_empty() else ""

# =============================================================================
# MARKET POOL + VIEW (preserved logic, sort uses _market_sort_mode)
# =============================================================================

func _sync_market_pool(refresh_empty: bool = false) -> bool:
	_ensure_biome()
	if _market_layout() == _pool_layout and not (refresh_empty and _offer_pool.is_empty()):
		return false
	_refresh_pool()
	return true


func _refresh_pool() -> void:
	# Every scope also carries the current biome's trades, locks and channels.
	_ensure_biome()
	_refresh_market_pool()
	_inject_supply_offers()
	_inject_locked_offers()
	_inject_channel_offers()
	_pool_layout = _market_layout()


func _market_layout() -> Array:
	var sources: Dictionary = {}
	var here := _board_biome_name()
	if _is_pair_scope_active():
		sources[_pair_a_name] = _resolve_live_biome(_pair_a_name)
		sources[_pair_b_name] = _resolve_live_biome(_pair_b_name)
	elif not _nb_auto_scoped:
		# Any live biome can become the fallback pair partner.
		var farm = InstrumentLocator.resolve_active_farm(self)
		if farm != null and farm.grid != null:
			sources = farm.grid.get_all_biomes().duplicate()
	sources[here] = current_biome
	var layouts: Dictionary = {}
	for name in sources:
		var biome = sources[name]
		var qc = biome.quantum_computer if is_instance_valid(biome) and "quantum_computer" in biome else null
		layouts[name] = qc.register_map.signature() if qc != null and qc.register_map != null else null
	return [here, layouts]


## Supply trades (campaign `resources` table) for the biome this
## board is scoped to, built through QuestPipeline.supply_offer. An accepted
## trade is already a held stall — it is not re-offered (stable ids).
func _supply_offers() -> Array:
	var out: Array = []
	_ensure_biome()
	if current_biome == null:
		return out
	var bname := _board_biome_name()
	for trade in CampaignRuntime.trades_for_biome(bname):
		var offer := QuestPipeline.supply_offer(trade)
		if offer.is_empty():
			continue
		if quest_manager and "active_quests" in quest_manager \
				and quest_manager.active_quests.has(offer.get("id", -1)):
			continue
		if not _rescue_open(str(offer.get("supply_emoji", ""))):
			continue
		out.append(offer)
	# A signed lesson that teaches the board loop guarantees its own contract:
	# while it is held, its lesson_offer stands on the lesson's board.
	for lo in _lesson_offers(bname):
		if quest_manager and "active_quests" in quest_manager \
				and quest_manager.active_quests.has(lo.get("id", -1)):
			continue
		out.append(lo)
	return out


func _vital_stock(emoji: String) -> int:
	var econ = _get_economy()
	return int(econ.get_resource(emoji)) if econ else 0


## When a standing (rescue) trade is on its board. The three vitals (👥 people,
## 🍞 bread, 🧺 baskets) while critical (2 or fewer); 🌱 🔥 🔨 🪓 🌊 🪔 only
## while a live quest asks for them; anything else while it is below the
## campaign table's low-water mark — 📜, the Captain's chart commission, is
## one of those: it stands from the first day, so the Market sells it before
## Captain is taught (no home register carries it). Everything else on a board is procedural or arc-spawned.
func _rescue_open(emoji: String) -> bool:
	if emoji == "":
		return false
	# Owner ruling 2026-10-29. A staple's rescue (👥 🍞 🧺) stands on the
	# Village board while that staple is critical — STAPLE_CRITICAL or fewer.
	if emoji in STAPLES:
		# Fee deadlock (wave 19 strict follower, 43 flags): 0 🧺 and 3 👥. 👥 is
		# gathered (Q costs 🧺), 🧺 is bought with more 👥 than held, and the 👥
		# rescue stayed shut because 3 > critical. While the gather fee is
		# unaffordable, a gathered staple can't be gathered — its rescue stands.
		if emoji != "🧺" and _vital_stock("🧺") < UIProgression.gather_price():
			return true
		return _vital_stock(emoji) <= STAPLE_CRITICAL
	# 🌱 🔥 🔨 🪓 🌊 🪔 stand only while a live quest asks for them: not
	# before (no stockpiling ahead of the story), not after (the door closes).
	if emoji in QUEST_GATED_RESCUES:
		return UIProgression.quest_requests_resource(emoji)
	return _vital_stock(emoji) < maxi(1, CampaignRuntime.low_water(emoji))


func _was_completed(quest_id) -> bool:
	if quest_manager == null or not ("completed_quests" in quest_manager):
		return false
	for q in quest_manager.completed_quests:
		if q is Dictionary and q.get("id", -2) == quest_id:
			return true
	return false


func _lesson_offers(bname: String) -> Array:
	var out: Array = []
	if quest_manager == null or not ("active_quests" in quest_manager):
		return out
	for q in quest_manager.active_quests.values():
		if not (q is Dictionary) or str(q.get("category", "")) != "TUTORIAL":
			continue
		var lo = q.get("lesson_offer", null)
		if not (lo is Dictionary) or str(q.get("biome", "")) != bname:
			continue
		var trade: Dictionary = (lo as Dictionary).duplicate(true)
		trade["biome"] = bname
		var offer := QuestPipeline.supply_offer(trade)
		if offer.is_empty():
			continue
		# A one-time contract: once it has been delivered it does not return.
		if _was_completed(offer.get("id", -1)):
			continue
		offer["lesson_offer"] = true
		out.append(offer)
	return out


## The grid name of the biome this board is scoped to ("" when none).
func _board_biome_name() -> String:
	if current_biome == null:
		return ""
	var farm = InstrumentLocator.resolve_active_farm(self)
	if farm != null and "grid" in farm and farm.grid != null and farm.grid.has_method("get_all_biomes"):
		var all: Dictionary = farm.grid.get_all_biomes()
		for k in all:
			if all[k] == current_biome:
				return str(k)
	if current_biome.has_method("get_biome_type"):
		return str(current_biome.get_biome_type())
	return str(current_biome.name)


## Held trades leave the offer pool; completed / abandoned ones come back —
## whichever path (board, Commitments, rig) moved them.
func _sync_supply_offers() -> void:
	if quest_manager == null or not ("active_quests" in quest_manager):
		return
	var kept: Array = []
	for o in _offer_pool:
		if _is_supply(o) and quest_manager.active_quests.has(o.get("id", -1)):
			continue
		if _is_supply(o) and not bool(o.get("lesson_offer", false)) \
				and not _rescue_open(str(o.get("supply_emoji", ""))):
			continue
		kept.append(o)
	_offer_pool = kept
	_inject_supply_offers()


func _inject_supply_offers() -> void:
	var have_ids := {}
	for o in _offer_pool:
		if o is Dictionary:
			have_ids[o.get("id", -1)] = true
	var added := false
	for offer in _supply_offers():
		if have_ids.has(offer.get("id", -1)):
			continue
		_offer_pool.append(offer)
		added = true
	if added:
		MarketView.annotate(_offer_pool, _get_inventory())


func _refresh_market_pool() -> void:
	_offer_pool.clear()
	_market_status_note = ""
	var farm = InstrumentLocator.resolve_active_farm(self)
	if farm == null:
		_market_status_note = "market unavailable: no active farm"
		return

	if not farm.has_method("_ensure_market_lattice"):
		_market_status_note = "market unavailable: neighborhood lattice required"
		return

	var lattice = farm._ensure_market_lattice()
	if lattice == null:
		_market_status_note = "market unavailable: neighborhood lattice required"
		return

	# Explicit pair scope — opt-in only (OverlayManager / neighborhood-graph hands the board a
	# specific live↔live edge via set_pair_scope). The auto-scope below never sets these fields.
	if _is_pair_scope_active():
		var biome_a = _resolve_live_biome(_pair_a_name)
		var biome_b = _resolve_live_biome(_pair_b_name)
		if biome_a == null or biome_b == null:
			_market_status_note = "pair market unavailable: live biome missing"
			return
		var pair_offers: Array = lattice.propose_pair_offers(biome_a, biome_b, MARKET_FETCH_LIMIT)
		if pair_offers.is_empty():
			_market_status_note = "pair market empty: no offers for %s × %s" % [_pair_a_name, _pair_b_name]
			return
		_offer_pool = _adapt_contracts_for_view(pair_offers)
		MarketView.annotate(_offer_pool, _get_inventory())
		_ensure_live_faction_offers(lattice)
		return

	_ensure_biome()
	if current_biome == null:
		_market_status_note = "market unavailable: no current neighborhood"
		return

	# Neighborhood-primary: ONE market across the active biome's neighborhood. This is the
	# market the player sees wherever they stand — the local faction offers (Millwright /
	# Hearth / …). It is NOT overridden by a live↔live tension pair just because a second
	# biome happens to be evolving; that cross-biome edge is opt-in (set_pair_scope) or the
	# fallback below when the active biome has no neighborhood at all.
	_nb_name = lattice.best_neighborhood_name(current_biome)
	_nb_auto_scoped = _nb_name != ""
	if _nb_name != "":
		var raw: Array = lattice.propose_neighborhood_offers_scoped(current_biome, _nb_name, MARKET_FETCH_LIMIT)
		if raw.is_empty():
			_market_status_note = "market empty: no neighborhood offers for %s" % _nb_name
			return
		_offer_pool = _adapt_contracts_for_view(raw)
		MarketView.annotate(_offer_pool, _get_inventory())
		_ensure_live_faction_offers(lattice)
		return

	# Fallback: the active biome has no neighborhood spec — fall back to the highest-tension
	# live↔live edge so the board is never empty. Uses local vars only; does NOT pin a
	# persistent pair scope (so a neighborhood reappearing isn't shadowed by a stale pair).
	var all_biomes: Dictionary = farm.grid.get_all_biomes() if farm.grid and farm.grid.has_method("get_all_biomes") else {}
	var best_pair: Dictionary = lattice.best_live_tension_pair(all_biomes)
	if not best_pair.is_empty():
		var fb_a = _resolve_live_biome(str(best_pair.get("a", "")))
		var fb_b = _resolve_live_biome(str(best_pair.get("b", "")))
		if fb_a != null and fb_b != null:
			var fb_offers: Array = lattice.propose_pair_offers(fb_a, fb_b, MARKET_FETCH_LIMIT)
			if not fb_offers.is_empty():
				_offer_pool = _adapt_contracts_for_view(fb_offers)
				MarketView.annotate(_offer_pool, _get_inventory())
				_ensure_live_faction_offers(lattice)
				return
	_market_status_note = "market unavailable: no neighborhood partner"

func _is_pair_scope_active() -> bool:
	return _pair_a_name != "" and _pair_b_name != ""

func _resolve_live_biome(bname: String):
	if bname == "":
		return null
	var farm = InstrumentLocator.resolve_active_farm(self)
	if farm == null or not ("grid" in farm) or farm.grid == null:
		return null
	if farm.grid.has_method("get_all_biomes"):
		return farm.grid.get_all_biomes().get(bname, null)
	return null

func _adapt_contracts_for_view(contracts: Array) -> Array:
	# Route every contract through the ONE canonical construction path so the
	# keyboard market is identical to the offer_all_faction_quests pool: DELIVER
	# contracts pre-roll coupling-tied RESOURCE rewards (incl. scarce ones like 🔨)
	# and get faction-voiced text. Previously this only called to_quest_offer_dict(),
	# so the board market silently lacked reward_resources — the player could never
	# earn scarce resources by keyboard even though the rig pool had them.
	var out: Array = []
	for c in contracts:
		if c == null:
			continue
		# A locked offer keeps the row the player locked (_inject_locked_offers);
		# re-adapting it would re-roll its reward.
		if c.has_method("is_locked") and c.is_locked():
			continue
		var quest: Dictionary = QuestPipeline.from_market_contract(c, current_biome)
		if quest.is_empty():
			continue
		out.append(quest)
	return out

func set_pair_scope(name_a: String, name_b: String) -> void:
	_pair_a_name = name_a
	_pair_b_name = name_b
	_nb_name = ""
	_nb_auto_scoped = false
	_offer_pool.clear()
	_pool_layout.clear()
	_reset_item_cursor()
	if _body_box != null:
		_refresh_pool()
		_render_all()

func clear_pair_scope() -> void:
	if _pair_a_name == "" and _pair_b_name == "" and _nb_name == "":
		return
	_pair_a_name = ""
	_pair_b_name = ""
	_nb_name = ""
	_nb_auto_scoped = false
	_offer_pool.clear()
	_pool_layout.clear()
	_reset_item_cursor()

func _drop_from_pool(offer_id) -> void:
	var kept: Array = []
	for o in _offer_pool:
		if o is Dictionary and o.get("id", -1) == offer_id:
			continue
		kept.append(o)
	_offer_pool = kept


## A delivered contract re-deals that faction's offers, and only theirs.
func _on_quest_completed(quest_id: int, _rewards: Dictionary = {}) -> void:
	if quest_manager == null or not ("completed_quests" in quest_manager):
		return
	var faction := ""
	for q in quest_manager.completed_quests:
		if q is Dictionary and int(q.get("id", -1)) == quest_id:
			faction = str(q.get("faction", "")).strip_edges()
	if faction == "" or _offer_pool.is_empty():
		return
	var kept: Array = []
	for o in _offer_pool:
		# A locked offer is not re-dealt: the player froze that quote. Nor is a
		# channel offer: it belongs to a register, not to the delivery.
		if o is Dictionary and not _is_supply(o) and not bool(o.get("locked", false)) \
				and not _is_channel_offer(o) and str(o.get("faction", "")) == faction:
			continue
		kept.append(o)
	_offer_pool = kept
	_ensure_biome()
	var farm = InstrumentLocator.resolve_active_farm(self)
	if farm != null and current_biome != null and farm.has_method("_ensure_market_lattice"):
		var lattice = farm._ensure_market_lattice()
		if lattice != null and lattice.has_method("propose_faction_offers"):
			var fresh: Array = lattice.propose_faction_offers(current_biome, faction, 3)
			_offer_pool.append_array(_adapt_contracts_for_view(fresh))
			MarketView.annotate(_offer_pool, _get_inventory())
	if visible:
		_render_all()


func _ensure_live_faction_offers(lattice) -> void:
	var want := _live_board_faction()
	if want == "" or lattice == null or current_biome == null:
		return
	for o in _offer_pool:
		if o is Dictionary and str(o.get("faction", "")) == want:
			return
	if not lattice.has_method("propose_faction_offers"):
		return
	var extra: Array = lattice.propose_faction_offers(current_biome, want, 3)
	if extra.is_empty():
		return
	_offer_pool.append_array(_adapt_contracts_for_view(extra))
	MarketView.annotate(_offer_pool, _get_inventory())


func _held_shortfall(hq: Dictionary) -> Dictionary:
	if not _is_fill_stall(hq):
		return {}
	# A piece the wallet covers can land now: only when none is covered is the deal short,
	# and the shortfall named is the next piece owed.
	var econ = _get_economy()
	var ask := Deal.ask_of(hq)
	var first := {}
	for e in Deal.pieces_left(hq):
		var have := int(econ.get_resource(str(e))) if econ else 0
		if have >= int(ask[e]):
			return {}
		if first.is_empty():
			first = {"res": str(e), "have": have, "need": int(ask[e])}
	return first


## Closed-board gather / abandon cue. Empty if the live stall is fillable.
func fill_shortfall_cue(q: Dictionary) -> String:
	var want := str(q.get("faction", "")).strip_edges()
	if quest_manager == null or not quest_manager.has_method("commitment_quests"):
		return ""
	for hq in quest_manager.commitment_quests():
		if not (hq is Dictionary) or not _is_fill_stall(hq) or _is_supply(hq):
			continue
		if want != "" and str(hq.get("faction", "")) != want:
			continue
		var s: Dictionary = _held_shortfall(hq)
		if s.is_empty():
			continue
		var res := str(s.get("res", "?"))
		var have := int(s.get("have", 0))
		var need := int(s.get("need", 0))
		if have * 2 < need:
			return "▸ [C] then [Q] Abandon — the ask is %s %d of %d" % [res, need, have]
		return "▸ gather %s %d of %d — [F] Attend then [R] Strike" % [res, need, have]
	return ""


func _offer_is_keepable(o: Dictionary) -> bool:
	var need := int(o.get("quantity", 0))
	if need <= 0:
		return false
	if need <= 8:
		return true
	var res := str(o.get("resource", "")).strip_edges()
	var have := 0
	var econ = _get_economy()
	if econ:
		have = int(econ.get_resource(res))
	return have * 2 >= need


func _get_visible_offers() -> Array:
	var all_sorted: Array = MarketView.sort_view(_offer_pool, _get_inventory(), _market_sort_mode)
	# Supply trades ride at the end (urgent first) and never join the
	# live-faction ordering below — a Millwright supply trade is not the mill.
	var sorted: Array = []
	var supply: Array = []
	for o in all_sorted:
		if _is_supply(o):
			supply.append(o)
		else:
			sorted.append(o)
	supply = _order_supply(supply)
	# Live mill stall first so [G] is the advertised faction, not a random
	# Fencebreaker. Unkeepable 200👥 stalls go to the back (wave 15).
	# Does not accept for them.
	var want := _live_board_faction()
	if want == "":
		sorted.append_array(supply)
		return sorted
	var keepable: Array = []
	var stretch: Array = []
	var rest: Array = []
	for o in sorted:
		if o is Dictionary and str(o.get("faction", "")) == want:
			if _offer_is_keepable(o):
				keepable.append(o)
			else:
				stretch.append(o)
		else:
			rest.append(o)
	keepable.append_array(rest)
	keepable.append_array(stretch)
	keepable.append_array(supply)
	return keepable


## "6👥 → 4🧺" for a supply-trade quest dict.
static func _supply_deal_words(q: Dictionary) -> String:
	var parts: PackedStringArray = []
	var give = q.get("give", {})
	if give is Dictionary and not give.is_empty():
		for k in give:
			parts.append(GlyphLanguage.count(str(k), int(give[k])))
	else:
		parts.append(GlyphLanguage.count(str(q.get("resource", "?")), int(q.get("quantity", 0))))
	var got: PackedStringArray = []
	var rr = q.get("reward_resources", {})
	if rr is Dictionary:
		for k in rr:
			got.append(GlyphLanguage.count(str(k), int(rr[k])))
	return "%s → %s" % [" + ".join(parts), " + ".join(got)]


static func _is_supply(q) -> bool:
	return q is Dictionary and bool(q.get("supply_trade", false))


## A supply trade is URGENT when the wallet already sits below the resource's
## low-water mark (or is empty) — the rescue rides near the top of the ring.
func _supply_urgent(q: Dictionary) -> bool:
	var emoji := str(q.get("supply_emoji", ""))
	if emoji == "":
		return false
	var have := 0
	var econ = _get_economy()
	if econ:
		have = int(econ.get_resource(emoji))
	return have < maxi(1, CampaignRuntime.low_water(emoji))


## Urgent first, then table order (stable).
func _order_supply(offers: Array) -> Array:
	var urgent: Array = []
	var calm: Array = []
	for o in offers:
		if _supply_urgent(o):
			urgent.append(o)
		else:
			calm.append(o)
	urgent.append_array(calm)
	return urgent


func _live_board_faction() -> String:
	var q: Dictionary = IntroVoice.live_quest()
	if q.is_empty():
		return ""
	return str(q.get("faction", "")).strip_edges()


const STAPLES: Array = ["👥", "🍞", "🧺"]
const QUEST_GATED_RESCUES: Array = ["🌱", "🔥", "🔨", "🪓", "🌊", "🪔"]
const STAPLE_CRITICAL: int = 2

## Stable: staples in STAPLES order, then the rest in table order.
func _staples_first(offers: Array) -> Array:
	var out: Array = []
	for st in STAPLES:
		for o in offers:
			if str(o.get("supply_emoji", "")) == st:
				out.append(o)
	for o in offers:
		if not (str(o.get("supply_emoji", "")) in STAPLES):
			out.append(o)
	return out


func _get_inventory() -> Dictionary:
	var farm = InstrumentLocator.resolve_active_farm(self)
	if farm == null or farm.economy == null:
		return {}
	return farm.economy.get_all_resources()

func _get_economy():
	var farm = InstrumentLocator.resolve_active_farm(self)
	return farm.economy if farm else null

func _ensure_biome() -> void:
	# The neighborhood market follows the player: ALWAYS re-resolve to the ACTIVE biome
	# (where the player currently stands) so switching biomes re-scopes the board. A sticky
	# current_biome was pinning the market to whatever biome was first touched, which left
	# the player seeing one biome's neighborhood market everywhere.
	var farm = InstrumentLocator.resolve_active_farm(self)
	if farm == null:
		return
	# Primary focus signal: the ActiveBiomeManager's active biome (the biome-row TYUIOP keys
	# drive this in both live play and headless drive). Re-resolve every refresh.
	var bname := ""
	var abm = (Engine.get_main_loop().root.get_node_or_null("/root/ActiveBiomeManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if abm and abm.has_method("get_active_biome"):
		bname = str(abm.get_active_biome())
	# Fallbacks: instrument's selected biome, then the farm's neutral/current biome.
	if bname == "":
		var inst = InstrumentLocator.resolve_quantum_instrument(self)
		if inst and "current_biome" in inst:
			bname = str(inst.current_biome)
	var obs = farm.observation_frame if "observation_frame" in farm else null
	if bname == "" and obs and obs.has_method("get_neutral_biome"):
		bname = str(obs.get_neutral_biome())
	if bname != "" and farm.grid and farm.grid.has_biome(bname):
		current_biome = farm.grid.get_biome(bname)

# =============================================================================
# VERB DISPATCHERS
# =============================================================================

func _accept_selected() -> void:
	var offer: Dictionary = _get_selected_offer()
	if offer.is_empty():
		return
	if _is_channel_offer(offer):
		_sign_channel_offer(offer)
		return
	if quest_manager == null:
		return
	if quest_manager.has_method("accept_quest"):
		# The lattice can re-propose a contract the player already holds —
		# name that case honestly instead of blaming the cost.
		var offer_id = offer.get("id", -1)
		if "active_quests" in quest_manager and quest_manager.active_quests.has(offer_id):
			_toast_feedback("• already accepted — it's lit on this page")
			return
		if quest_manager.accept_quest(offer):
			quest_accepted.emit(offer)
			# The accepted offer leaves the ring and the rest stay put: accepting
			# never re-deals the board. A delivery re-deals that faction's
			# offers (_on_quest_completed).
			_drop_from_pool(offer.get("id", -1))
			_render_all()
			# Raw economy: accepting beyond your means is LEGAL (chaos in the
			# deal) — but the gap must speak (round-3 tester read the debt as
			# 'the system's own mistake' because nothing said 'you hold 5 of
			# 64'). The ask accepted is the one on the row: the locked quote
			# if locked, else this heartbeat's live quote.
			var econ = _get_economy()
			var short := ""
			for e in Deal.pieces_left(offer):
				var need := int(Deal.ask_of(offer)[e])
				var have := int(econ.get_resource(str(e))) if econ != null else 0
				if have < need:
					short += "%s%s %d of %d" % [" " if short != "" else "", e, need, have]
			if _is_supply(offer):
				_toast_feedback("✓ trade accepted — [R] on its line delivers %s" % _supply_deal_words(offer))
			elif short != "":
				_toast_feedback("✓ accepted — the ask is %s. It waits lit on this page while you gather" % short)
			else:
				_toast_feedback("✓ deal accepted — lit on this page")
		else:
			var why := str(quest_manager.get("last_accept_error")) if "last_accept_error" in quest_manager else ""
			_toast_feedback("✗ %s" % (why if why != "" else "couldn't accept this contract"))

func _complete_selected() -> void:
	# A refused R must SAY why (anti-gating law) — this used to fail in total
	# silence, which played as "the trade system is broken" (playtest 4: the
	# core deliver verb settled nothing and said nothing).
	if quest_manager == null:
		return
	var quest: Dictionary = _selected_held_quest()
	if quest.is_empty():
		return
	if _is_channel(quest):
		_toast_feedback("• a channel settles as it flows — nothing to deliver. [Q] closes it")
		return
	var qid: int = int(quest.get("id", -1))
	if qid < 0:
		return
	var status := str(quest.get("status", ""))
	var qt = quest.get("type", QuestTypes.Type.DELIVERY)
	var qti := int(qt) if (typeof(qt) == TYPE_INT or typeof(qt) == TYPE_FLOAT) else int(QuestTypes.Type.DELIVERY)
	var is_delivery: bool = qti == int(QuestTypes.Type.DELIVERY)
	# A READY row with no real ask is a CLAIM whatever its type field says —
	# arc quests saved with string/absent types read as DELIVERY here, and
	# their empty ask made ready rows IMMORTAL (seven piled up by act 3,
	# overflowing the board; claims refused with "deliver needs ×1").
	if is_delivery and status == "ready" and Deal.ask_of(quest).is_empty():
		is_delivery = false

	if is_delivery:
		# R delivers the next piece the wallet covers (QuestManager.complete_quest).
		var pending: Array = Deal.pieces_left(quest)
		var ask: Dictionary = Deal.ask_of(quest)
		var econ = _get_economy()
		var covered := false
		for e in pending:
			if econ != null and int(econ.get_resource(str(e))) >= int(ask[e]):
				covered = true
				break
		if not covered and not pending.is_empty():
			var need := str(pending[0])
			_toast_feedback("• deliver needs %s — you hold %d" % [
					GlyphLanguage.count(need, int(ask[need])), int(econ.get_resource(need)) if econ != null else 0])
			# Same shunt as a not-ready claim: the puzzle is gathering, not
			# staring at a stall you cannot fill. A masher clicking through
			# C lands on the field (pick the tool, tap).
			_scoot_held(quest)
			return
		if quest_manager.has_method("complete_quest") and quest_manager.complete_quest(qid):
			if not quest_manager.active_quests.has(qid):
				quest_completed.emit(qid, {})   # the last piece landed: the deal is done
			if _is_supply(quest):
				# The trade re-opens on the board at once.
				_sync_supply_offers()
			_render_all()
			if _is_supply(quest) and not quest_manager.active_quests.has(qid):
				_toast_feedback("✓ traded %s" % _supply_deal_words(quest))
			elif quest_manager.active_quests.has(qid):
				var left_n := Deal.pieces_left(quest_manager.active_quests[qid]).size()
				_toast_feedback("✓ piece delivered — %d to go, %d hand%s held" % [left_n, left_n, "" if left_n == 1 else "s"])
			# Floating rewards + the next banner are the landing. A gold
			# "payout is in your stores" sat over wayfinding into the forest.
		else:
			var why := str(quest_manager.get("last_complete_error")) if "last_complete_error" in quest_manager else ""
			_toast_feedback("✗ delivery failed — %s" % (why if why != "" else "the market could not settle this contract"))
		return

	if status == "ready" and quest_manager.has_method("claim_quest"):
		if quest_manager.claim_quest(qid):
			quest_completed.emit(qid, {})
			_render_all()
			# A teaching claim already speaks as 📖 icon_learned. A second
			# "✓ claimed" card for the same tap was leftover parallel voice.
			var taught := str(quest.get("reward_north", "")).strip_edges() != "" \
					or str(quest.get("reward_south", "")).strip_edges() != ""
			if not taught:
				var payload = quest.get("reward_payload", {})
				if payload is Dictionary:
					var pairs = payload.get("learned_pairs", [])
					taught = pairs is Array and not pairs.is_empty()
			if not taught:
				_toast_feedback("✓ claimed — reward granted")
		else:
			_toast_feedback("✗ claim failed")
	else:
		# Not ready: scoot toward the task (ClickLadder rung 3) instead of
		# a dead R. Delivery shortfalls already toasted and scooted above.
		_scoot_held(quest)

func _scoot_held(quest: Dictionary) -> void:
	var biome := str(quest.get("biome", ""))
	var shell = InstrumentLocator.resolve_player_shell(self)
	var om = shell.overlay_manager if (shell != null and "overlay_manager" in shell) else null
	if om != null and om.has_method("scoot_toward"):
		om.scoot_toward(biome)
		return
	if biome != "":
		var abm := get_node_or_null("/root/ActiveBiomeManager")
		if abm != null and abm.has_method("set_active_biome"):
			abm.set_active_biome(biome)
	if has_method("deactivate"):
		deactivate()


func _abandon_selected() -> void:
	# Confirm-chord law: Abandon FAILS the quest (standing penalty) and was
	# a single instant Q press — the sweep runner nuked a commitment with no
	# takeback. Q arms, ONLY F confirms, any other key cancels.
	if quest_manager == null:
		return
	var quest: Dictionary = _selected_held_quest()
	if quest.is_empty():
		_toast_feedback("• nothing selected to abandon — G H J K L ; picks a stall")
		return
	var qid: int = int(quest.get("id", -1))
	if qid < 0:
		_toast_feedback("• only an active commitment can be abandoned")
		return
	if _abandon_arm_qid == qid:
		_disarm_abandon()
		return
	_abandon_arm_qid = qid
	_abandon_arm_channel = quest.duplicate(true) if _is_channel(quest) else {}
	if _is_channel(quest):
		_toast_feedback("⚠ close %s — free, standing unchanged. F confirms · any other key cancels" \
				% _channel_line(quest))
	else:
		_toast_feedback("⚠ abandon %s — counts as FAILED. F confirms · any other key cancels" \
				% str(quest.get("faction", "this commitment")))
	_refresh_verb_chips()


## Closing the board cancels an armed abandon. ESC left it armed: the "⚠
## abandon … any other key cancels" toast stayed up and the board reopened on
## "Confirm Abandon" (orchestrator wave 6, to_dist_5). Not silent: the
## standing toast must be replaced by the truth.
func _on_deactivated() -> void:
	_disarm_abandon()
	super._on_deactivated()


func _disarm_abandon(silent: bool = false) -> void:
	if _abandon_arm_qid < 0:
		return
	_abandon_arm_qid = -1
	_abandon_arm_channel = {}
	if not silent:
		_toast_feedback("abandon cancelled")
	_refresh_verb_chips()


func _abandon_confirmed() -> void:
	var qid: int = _abandon_arm_qid
	_abandon_arm_qid = -1
	if not _abandon_arm_channel.is_empty():
		# A channel is closed, not failed: free and standing-neutral.
		var ch: Dictionary = _abandon_arm_channel
		_abandon_arm_channel = {}
		_close_channel_row(ch)
		return
	if quest_manager != null and quest_manager.has_method("fail_quest"):
		quest_manager.fail_quest(qid, "player_action")
		quest_abandoned.emit(qid)
	_render_all()

# =============================================================================
# HELPERS
# =============================================================================

func _manifold_row_count() -> int:
	if _is_pair_scope_active():
		return _edge_ordered_emojis()["ordered"].size()
	_ensure_biome()
	if current_biome == null:
		return 0
	var qc = current_biome.quantum_computer if "quantum_computer" in current_biome else null
	if qc == null or qc.register_map == null:
		return 0
	return int(qc.register_map.num_qubits)


# =============================================================================
# ITEM PAGING — the GHJKL; ring is six keys wide; longer lists page.
# =============================================================================

func _item_page_count(total: int) -> int:
	return maxi(1, ceili(float(total) / float(MAX_VISIBLE_ITEMS)))


## Clamp the page into range for a list of `total` rows and return its first
## absolute index. Every body builder calls this before slicing.
func _item_page_start(total: int) -> int:
	_item_page = clampi(_item_page, 0, _item_page_count(total) - 1)
	return _item_page * MAX_VISIBLE_ITEMS


## Step the page by ±1 and drag the cursor onto the new page, so the Q/E/R/F
## chips never act on a row the player can no longer see.
func _step_item_page(step: int) -> void:
	var total := _current_row_count()
	if frame_id == FRAME_DEALS and _deals_page != null and is_instance_valid(_deals_page):
		# The page decides its own slices (a section never straddles a line budget).
		_disarm_abandon(true)
		_deals_page.step_page(step)
		_selected_index = clampi(_deals_page.first_row_of_page(), 0, maxi(0, total - 1))
		_pin_selection()
		_render_all()
		return
	var last_page := _item_page_count(total) - 1
	var next := clampi(_item_page + step, 0, last_page)
	if next == _item_page:
		return
	_disarm_abandon(true)
	_item_page = next
	_selected_index = clampi(_item_page * MAX_VISIBLE_ITEMS, 0, maxi(0, total - 1))
	_render_all()


## A/D step the item page (KEYBOARD_GRAMMAR "selection layer": A/D = step INNER).
func _on_navigate(direction: Vector2i) -> void:
	if direction.x == 0:
		return
	_step_item_page(signi(direction.x))


func _select(idx: int) -> void:
	# idx is ABSOLUTE (a row's index in the full list), not a slot in the
	# six-key ring — callers on the current page pass page_start + slot.
	_disarm_abandon()
	var total := _current_row_count()
	# An empty slot ("—") is not a row. Clamping sent it to the LAST row —
	# often on another page — and the next R accepted a contract nobody saw
	# (wave 26 distractible: L on "—", then R took Hearth Keepers ×231).
	if idx >= total:
		_toast_feedback("• no row on that key — G H J K L ; pick a row on this page")
		# …and nothing stays picked: the old row still took the next R (wave 33
		# distractible: L on "—", R accepted the earlier Hearth Keepers row).
		_pick_cleared = true
		_refresh_body()
		_refresh_verb_chips()
		return
	_pick_cleared = false
	_selected_index = clampi(idx, 0, maxi(0, total - 1))
	_pin_selection()
	# Keep the cursor and the visible page in agreement.
	_item_page = clampi(_selected_index / MAX_VISIBLE_ITEMS, 0, _item_page_count(total) - 1)
	if frame_id == FRAME_DEALS:
		_looked_at(_get_selected_offer())
	_refresh_body()
	_refresh_verb_chips()

func _on_quest_pool_changed(_quest: Dictionary = {}) -> void:
	if visible:
		_sync_supply_offers()
		_render_all()

func _make_key_chip(key_str: String, selected: bool = false, empty: bool = false) -> Label:
	var color := UIStyleFactory.COLOR_KEY_CHIP
	if empty:
		color = UIStyleFactory.COLOR_ITEM_EMPTY
	elif selected:
		color = UIStyleFactory.COLOR_TAB_ACTIVE
	return OverlayChrome.key_chip(key_str, 14, 28, color)

func _make_empty_row(key_str: String) -> Control:
	return OverlayChrome.empty_row(_make_key_chip(key_str, false, true))

func _make_muted_label(text: String, icon_size: int) -> Label:
	return OverlayChrome.muted_label(text, icon_size, UIStyleFactory.COLOR_MUTED, true)


## Footer pager for lists longer than the six-key ring. Arrows are click twins
## of the A/D keys through the same _on_navigate() the keyboard calls — one
## authority, matching ControlsOverlay/EscapeMenu/QubitAtlasOverlay.
func _make_item_pager(total: int, noun: String) -> Control:
	var row := HBoxContainer.new()
	row.name = "BoardPager"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	var prev_lbl := _make_muted_label("◀", 11)
	prev_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	prev_lbl.name = "BoardPagerPrev"
	ClickWire.attach(prev_lbl, _on_navigate.bind(Vector2i(-1, 0)))
	row.add_child(prev_lbl)
	var pages := _item_page_count(total)
	var first: int = _item_page * MAX_VISIBLE_ITEMS + 1
	var last: int = mini(total, first + MAX_VISIBLE_ITEMS - 1)
	var page_lbl := _make_muted_label(
		"%d–%d of %d %s  ·  page %d/%d  ·  A/D" % [first, last, total, noun, _item_page + 1, pages], 10)
	page_lbl.name = "BoardPagerLabel"
	page_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(page_lbl)
	var next_lbl := _make_muted_label("▶", 11)
	next_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	next_lbl.name = "BoardPagerNext"
	ClickWire.attach(next_lbl, _on_navigate.bind(Vector2i(1, 0)))
	row.add_child(next_lbl)
	return row

func _ratio_bar(ratio: float, length: int) -> String:
	return OverlayChrome.ratio_bar(ratio, length)

func _tension_color(tension: float) -> Color:
	if tension > 0.4:
		return Color(0.95, 0.55, 0.5, 1.0)
	if tension > 0.15:
		return Color(0.95, 0.75, 0.35, 1.0)
	return UIStyleFactory.COLOR_MUTED

# =============================================================================
# Surface API
# =============================================================================

func get_visible_data() -> Dictionary:
	var selected_offer: Dictionary = _get_selected_offer()
	var payload := build_surface_visible_data(
		_current_tab_label(),
		_selected_index,
		_selected_label_for_tab(),
		"%s · %s" % [_scope_mode_label(), _scope_source_label()],
		{
			"pool_size": _offer_pool.size(),
			"biome": str(current_biome.name) if current_biome and "name" in current_biome else "",
			"market_sort": str(MARKET_SORT_LABELS.get(_market_sort_mode, "")),
		}
	)
	payload["selected_offer"] = selected_offer
	payload["scope_mode"] = _scope_mode_label()
	payload["scope_source"] = _scope_source_label()
	payload["scope_counterparty"] = _scope_counterparty_name()
	payload["scope_pair_a"] = _pair_a_name
	payload["scope_pair_b"] = _pair_b_name
	payload["scope_auto"] = _nb_auto_scoped
	return payload

func get_snapshot() -> Dictionary:
	var slots: Array = []
	match frame_id:
		FRAME_DEALS:
			var deal_list: Array = _deal_rows()
			for i in range(deal_list.size()):
				var entry = deal_list[i]
				var kind := str(entry.get("kind", "offer"))
				var data = entry.get("data", {})
				slots.append({
					"index": i,
					"kind": kind,
					"issuer": str(entry.get("issuer", "")),
					"state": str(data.get("status", "offered")) if data is Dictionary else "offered",
					"offer": data if kind == "offer" else {},
					"quest_id": int(data.get("id", -1)) if data is Dictionary else -1,
				})
		FRAME_MANIFOLD:
			_ensure_biome()
			if current_biome != null:
				var qc = current_biome.quantum_computer if "quantum_computer" in current_biome else null
				if qc != null and qc.register_map != null:
					for i in range(int(qc.register_map.num_qubits)):
						slots.append({"index": i, "qubit": i})
	return {
		"frame_id": frame_id,
		"page_index": get_page_index(),
		"page_count": get_page_count(),
		"selected_index": _selected_index,
		"selected_label": _selected_label_for_tab(),
		"surface_hint": "%s · %s" % [_scope_mode_label(), _scope_source_label()],
		"pool_size": _offer_pool.size(),
		# Item paging inside the active tab (distinct from page_index/page_count,
		# which are the TAB ring). These used to be hardcoded 1/0 — an instrument
		# lie that read "one page, nothing beyond" over a truncated list.
		"total_pages": _item_page_count(_current_row_count()),
		"current_page": _item_page,
		"row_count": _current_row_count(),
		"slots": slots,
		"market_sort": str(MARKET_SORT_LABELS.get(_market_sort_mode, "")),
		"scope_mode": _scope_mode_label(),
		"scope_source": _scope_source_label(),
		"scope_counterparty": _scope_counterparty_name(),
	}

func get_transitions() -> Array:
	return [
		{"surface_id": "farm", "reason": "return to live instrument"},
		{"surface_id": "M", "reason": "manage active/ready contracts (canonical lifecycle view)"},
		{"surface_id": "V", "reason": "explain faction symbols and standings"},
	]

func _scope_counterparty_name() -> String:
	if _nb_name != "":
		return _nb_name
	if _pair_b_name != "":
		return _pair_b_name
	return ""

func _scope_source_label() -> String:
	if _pair_a_name != "" and _pair_b_name != "":
		return "N handoff"
	if _nb_name != "" and _nb_auto_scoped:
		return "auto (N to choose)"
	if _nb_name != "":
		return "N handoff"
	return "current biome"

func _scope_mode_label() -> String:
	var counterparty := _scope_counterparty_name()
	if counterparty == "":
		# Neighborhood-auto-scoped market = the live biome trading with its neighborhood.
		return "live ↔ neighborhood" if _nb_auto_scoped else "current biome"
	return "%s × %s" % [str(current_biome.name) if current_biome and "name" in current_biome else "—", counterparty]
