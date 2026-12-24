class_name EscapeMenu
extends "res://UI/Core/Surface.gd"
const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")

const UIProgression = preload("res://UI/Core/UIProgression.gd")

## Z — System Surface (Z key + ESC).
##
## Keyboard grammar matches the rest of the game:
##   TYUIO  = tabs (Now / Save / New / Settings / Dev), same row as biome select
##   GHJKL; = items within the active tab, same row as plot slots
##   Q/E/R  = verbs on the current item (rendered as chips inside the panel
##            so the off-screen action bar is never load-bearing)
##   Q ←   = less / retreat / screw-out — leaving goes left (quit, load, −value)
##   R →   = more / advance / screw-in  — entering goes right (resume, save, +value)
##   E ↓   = inspect / open detail on focused item
##   F ↑   = flatten: collapses whatever E opened. In quit-confirm: QF = quit
##            without saving (two deliberate keys, safer than a single confirm).
##            F is never "back" and never navigation — those belong to ESC / [ ].
##   [ / ] = cycle tabs (surface frame cycle)
##   , / . = cycle top-level menus
##   ESC   = close
##
## frame_ids = [run, save_load, new_game, accessibility, dev] — one per tab.

signal resume_pressed()

enum Tab { RUN, KEEP, NEW, BALANCE, DEV }

enum PendingAction {
	NONE,
	QUIT,
	RESTART,
	DEV_RESTART,
	SAVE_OVERWRITE,       # KEEP R on an occupied slot — overwriting destroys a save
	LOAD_DISCARD,         # KEEP Q on a loadable slot — loading discards the live run
	EMPTY_SAVE_REDIRECT,  # RUN F auto-continue found a save with nothing in it yet
	NEW_DISCARD,          # NEW Q with a live run — a new scenario discards the live run
}

# Tab row — TYUIOP slots. We bind T/Y/U/I/O; P is honestly empty
# under the under-fill policy in KEYBOARD_GRAMMAR.md (Verbs reference
# moved to X/Guide). Balance (I) is the live economy/system tunables board.
const TAB_ROW := [
	{"key": "T", "tab": Tab.RUN,     "name": "Now",     "frame": "run"},
	{"key": "Y", "tab": Tab.KEEP,    "name": "Save",    "frame": "save_load"},
	{"key": "U", "tab": Tab.NEW,     "name": "New",     "frame": "new_game"},
	{"key": "I", "tab": Tab.BALANCE, "name": "Balance", "frame": "balance"},
	{"key": "O", "tab": Tab.DEV,     "name": "Dev",     "frame": "dev"},
]

const TAB_BY_KEYCODE := {
	KEY_T: Tab.RUN,
	KEY_Y: Tab.KEEP,
	KEY_U: Tab.NEW,
	KEY_I: Tab.BALANCE,
	KEY_O: Tab.DEV,
}

# Dev actions — navigate with GHJ/W/S, execute with R.
const DEV_ACTIONS := [
	{"id": "print_biome_registry", "label": "print biome registry", "desc": "dump all loaded biomes to console"},
	{"id": "validate_biomes",      "label": "validate biomes",      "desc": "check data integrity of exportable set"},
	{"id": "print_batcher",        "label": "print batcher metrics","desc": "snapshot batcher state to console"},
	{"id": "copy_logs",            "label": "copy logs",            "desc": "version + recent log tail → clipboard (paste in a bug report)"},
	# Opens the beat picker (campaign → act → beat); R on a beat starts a
	# fresh Demos run and builds that beat's opening state
	# (Core/Campaign/CampaignFixture.gd). Same gate as the rest of this tab.
	{"id": "start_at_beat",        "label": "start at beat…",       "desc": "fresh Demos run, jumped to the moment a story beat opens"},
	# LAST on purpose: the cursor boots on row 0, and a save wipe must never be
	# the default-armed action of a tab reachable from the pause menu (QA:
	# a button-masher reached R→Q-confirm in three reflex presses).
	{"id": "full_reset",           "label": "full reset",           "desc": "wipe evolution state and start fresh"},
]

# GHJKL; — the homerow "slot" row, left-to-right for readability.
# (HOMEROW_KEYS is indexed right-to-left, ;=0; we deliberately diverge in X
# so slot 1 is G, slot 2 is H, etc. — the menu reads left-to-right.)
# Item labels (G-;) for display. Keycode→slot lookups go through
# InputBindingRegistry.plot_index_for_keycode (single shared ring source).
const ITEM_KEYS := ["G", "H", "J", "K", "L", ";"]

const NUM_KEEP_SLOTS := 3
# Save tab shows the 3 manual slots (rows 0-2), the 3-slot autosave ring (rows 3-5)
# and this run's story shelf (one row per beat, from row 6) — the last two are
# load/inspect only, the game writes them.
const FIRST_STORY_ROW := NUM_KEEP_SLOTS + SaveStore.NUM_AUTO_SLOTS
# Story rows shown at once; the page follows the selection.
const STORY_PAGE_ROWS := 4

# The scenario a fresh player drops into when there's no save to continue: "The Demos" (the
# guided tutorial). Kept in sync with SaveStore.DEFAULT_SCENARIO_ID so the menu default, a
# bare `godot` launch, headless boot, and the rig all load the same canonical starting world.
const DEFAULT_RUN_SCENARIO_ID := "demos_normal"

# Ordered list of playable scenarios shown in the New tab.
const SCENARIO_LIST := [
	{"id": "demos_normal",  "label": "The Demos",      "desc": "guided tutorial demo"},
	{"id": "new_game_easy", "label": "Easy Farm",      "desc": "open starter scenario"},
]
const FRAME_RUN := "run"
const FRAME_SAVE_LOAD := "save_load"
const FRAME_NEW_GAME := "new_game"
const FRAME_BALANCE := "balance"
const FRAME_DEV := "dev"

const TAB_TO_FRAME := {
	Tab.RUN: FRAME_RUN,
	Tab.KEEP: FRAME_SAVE_LOAD,
	Tab.NEW: FRAME_NEW_GAME,
	Tab.BALANCE: FRAME_BALANCE,
	Tab.DEV: FRAME_DEV,
}
const FRAME_TO_TAB := {
	FRAME_RUN: Tab.RUN,
	FRAME_SAVE_LOAD: Tab.KEEP,
	FRAME_NEW_GAME: Tab.NEW,
	FRAME_BALANCE: Tab.BALANCE,
	FRAME_DEV: Tab.DEV,
}

# Palette

var _current_tab: int = Tab.RUN
var _pending_action: int = PendingAction.NONE

# Tab-local selection indices.
var _keep_slot: int = 0
var _keep_peeking: bool = false  # E toggles expanded save-slot inspector
var _story_rows: Array = []      # SaveStore.list_story_shelf of the live run
var _run_peeking: bool = false   # E toggles expanded run-stats inspector
var _new_item: int = 0           # selected scenario index in New tab
var _new_peeking: bool = false   # E toggles scenario detail panel
var _dev_action_idx: int = 0

# Dev → "start at beat…" picker. Level 0 = closed; 1 = campaigns, 2 = acts of
# the picked campaign, 3 = beats of the picked act. GHJKL; picks within the
# page, A/D pages, R opens/starts, F steps back up, Q closes.
var _beat_pick_level: int = 0
var _beat_pick_idx: int = 0
var _beat_pick_page: int = 0
var _beat_pick_campaign: String = ""
var _beat_pick_act: int = -1

# Balance tab — live economy/system tunables board + read-only action-cost inspector.
var _balance_action_idx: int = 0   # cursor into the read-only action inspector
var _balance_setting_idx: int = 0  # GHJKL; cursor into _balance_settings
var _balance_setting_page: int = 0
var _balance_settings: Array = []  # Array of {id, label, category, value_path, kind, step, min, max, default}
var _balance_biome_idx: int = 0
var _balance_snapshot: Dictionary = {}
var _balance_action_keys: Array[String] = []
var _balance_biomes: Array[String] = []
var _balance_projection: Dictionary = {}

# UI refs.
var _status_line: Label = null
var _tab_row_box: HBoxContainer = null
var _tab_labels: Dictionary = {}  # tab_key(String) → Label
var _body_box: VBoxContainer = null
var _verb_palette: PanelContainer = null
var _verb_chip_box: HBoxContainer = null
var _verb_chip_cells: Dictionary = {}  # "Q"/"E"/"R"/"F" → {key: Label, label: Label, cell: VBoxContainer}
var _close_hint: Label = null
var _confirm_group: VBoxContainer = null
var _confirm_title_label: Label = null
var _confirm_message: Label = null

func _init() -> void:
	name = "EscapeMenu"
	overlay_name = "escape_menu"
	reads_live_state = false   # system page: reads no world, and Save must work in the past
	overlay_tier = 18
	panel_title = "PAUSED"
	panel_title_size = 22
	panel_size_mode = PanelSizeMode.MEDIUM
	panel_border_color = Color(0.5, 0.5, 0.3, 0.8)
	navigation_mode = NavigationMode.NONE
	use_scroll_container = false
	content_spacing = 8
	surface_id = "Z"
	frame_ids = [FRAME_RUN, FRAME_SAVE_LOAD, FRAME_NEW_GAME, FRAME_BALANCE, FRAME_DEV]
	frame_id = TAB_TO_FRAME.get(_current_tab, FRAME_RUN)

# =============================================================================
# BUILD
# =============================================================================

func _build_content(container: Control) -> void:
	_status_line = Label.new()
	_status_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_line.add_theme_font_size_override("font_size", 12)
	_status_line.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	container.add_child(_status_line)

	_build_tab_row(container)

	var sep := HSeparator.new()
	sep.add_theme_color_override("color", Color(0.4, 0.4, 0.3, 0.45))
	container.add_child(sep)

	_body_box = VBoxContainer.new()
	_body_box.add_theme_constant_override("separation", 4)
	_body_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.add_child(_body_box)

	var sep2 := HSeparator.new()
	sep2.add_theme_color_override("color", Color(0.4, 0.4, 0.3, 0.3))
	container.add_child(sep2)

	_build_verb_chips(container)
	_build_close_hint(container)
	_build_confirm_group(container)
	_render_all()

func _build_tab_row(container: Control) -> void:
	_tab_row_box = HBoxContainer.new()
	_tab_row_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_tab_row_box.add_theme_constant_override("separation", 18)
	container.add_child(_tab_row_box)
	_tab_labels.clear()
	for entry in TAB_ROW:
		var lbl := Label.new()
		lbl.name = "MenuTab_%s" % str(entry.get("key", ""))
		lbl.add_theme_font_size_override("font_size", 15)
		# Mouse parity: tabs are tappable, same dispatch as the T/Y/U/I/O keys.
		# Via ClickWire (slop knot #18) — same release edge and STOP filter as
		# the old hand-rolled handler.
		ClickWire.attach(lbl, _on_tab_clicked.bind(int(entry.get("tab", 0))))
		_tab_row_box.add_child(lbl)
		_tab_labels[str(entry.get("key", ""))] = lbl


func _on_tab_clicked(tab: int) -> void:
	# Pending-confirm guard: switching tabs mid-confirm would yank the confirm
	# UI out from under the pointer. Ordering note (knot #18's open question,
	# resolved): ClickWire consumes the release BEFORE this callback runs, so
	# a mid-confirm click now dies here instead of leaking on to viewport
	# unhandled-input — strictly tighter modality, the same direction as the
	# #231 tap-pierce fixes. The old handler returned without accepting.
	if _pending_action != PendingAction.NONE:
		return
	_show_tab(tab)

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
		cell.name = "MenuVerb_%s" % key
		cell.alignment = BoxContainer.ALIGNMENT_CENTER
		cell.add_theme_constant_override("separation", 2)
		cell.custom_minimum_size = Vector2(90, 0)
		# Mouse parity: verb chips are tappable — SAME handlers as the keys
		# (a stranger at the title has only a mouse; "[F] play" must be a
		# button, not a caption).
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

		_verb_chip_cells[key] = {"key": key_lbl, "label": label_lbl, "cell": cell}


func _on_verb_chip_gui_input(event: InputEvent, key: String) -> void:
	if not ClickWire.is_release(event):
		return
	accept_event()
	match key:
		"Q": _on_action_q()
		"E": _on_action_e()
		"R": _on_action_r()
		"F": _on_action_f()

func _build_close_hint(container: Control) -> void:
	_close_hint = Label.new()
	_close_hint.text = "ESC close   ·   T Y U I tabs   ·   G H J K L ; items"
	_close_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_close_hint.add_theme_font_size_override("font_size", 11)
	_close_hint.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	container.add_child(_close_hint)

func _build_confirm_group(container: Control) -> void:
	_confirm_group = VBoxContainer.new()
	_confirm_group.name = "MenuConfirmGroup"  # named so probes can assert the confirm actually armed
	_confirm_group.add_theme_constant_override("separation", 10)
	_confirm_group.visible = false
	container.add_child(_confirm_group)
	_confirm_title_label = Label.new()
	_confirm_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm_title_label.add_theme_font_size_override("font_size", 16)
	_confirm_title_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	_confirm_group.add_child(_confirm_title_label)
	_confirm_message = Label.new()
	_confirm_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm_message.add_theme_font_size_override("font_size", 13)
	_confirm_message.add_theme_color_override("font_color", Color(0.85, 0.8, 0.6))
	_confirm_group.add_child(_confirm_message)

# =============================================================================
# RENDER — everything rebuilds from current state
# =============================================================================

func _render_all() -> void:
	_refresh_status_line()
	_refresh_tab_row()
	_refresh_body()
	_refresh_verb_chips()

func _refresh_status_line() -> void:
	if not _status_line:
		return
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	var seed_text := "—"
	var time_text := "—"
	if gsm and gsm.get("current_state") != null:
		var st = gsm.current_state
		if "seed" in st:
			seed_text = str(st.seed)
	# The running farm holds the clock; current_state only has it as of the last load.
	if gsm and gsm.get("active_farm") != null and is_instance_valid(gsm.active_farm):
		time_text = _format_clock(gsm.active_farm.session_clock_s)
	_status_line.text = "PAUSED  ·  seed %s  ·  %s" % [seed_text, time_text]

func _refresh_tab_row() -> void:
	if _tab_labels.is_empty():
		return
	for entry in TAB_ROW:
		var key_str := str(entry.get("key", ""))
		var tab_enum = int(entry.get("tab", Tab.RUN))
		var name_str := str(entry.get("name", ""))
		var lbl: Label = _tab_labels.get(key_str, null)
		if lbl == null:
			continue
		if not _tab_active(tab_enum):
			lbl.text = "🔒 [%s] %s" % [key_str, name_str]
			lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_ITEM_EMPTY)
		elif tab_enum == _current_tab:
			lbl.text = "[%s] %s" % [key_str, name_str.to_upper()]
			lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_TAB_ACTIVE)
		else:
			lbl.text = "[%s] %s" % [key_str, name_str]
			lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_TAB_IDLE)

func _refresh_body() -> void:
	if not _body_box:
		return
	for child in _body_box.get_children():
		child.queue_free()
	if _pending_action != PendingAction.NONE:
		return
	match _current_tab:
		Tab.RUN:     _build_run_body()
		Tab.KEEP:    _build_keep_body()
		Tab.NEW:     _build_new_body()
		Tab.BALANCE: _build_balance_body()
		Tab.DEV:     _build_dev_body()

func _refresh_verb_chips() -> void:
	if _verb_chip_cells.is_empty():
		return
	var labels := _current_verb_labels()
	for key in ["Q", "E", "R", "F"]:
		var cell = _verb_chip_cells.get(key, null)
		if cell == null:
			continue
		var label_lbl: Label = cell.get("label")
		var key_lbl: Label = cell.get("key")
		var txt := str(labels.get(key, ""))
		if txt == "":
			label_lbl.text = "—"
			label_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_ITEM_EMPTY)
			key_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_ITEM_EMPTY)
		else:
			label_lbl.text = txt
			label_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_VERB_ACTIVE)
			key_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_KEY_CHIP)
	push_action_label_strings(labels)

func _current_verb_labels() -> Dictionary:
	if _pending_action != PendingAction.NONE:
		return _confirm_verb_labels()
	match _current_tab:
		Tab.RUN:
			var run_label := "inspect ▾" if not _run_peeking else "—"
			var loaded_game := _has_loaded_game()
			# F: when peek is open, F flattens it. Otherwise F = continue
			# without saving (force-equivalent of R's "save & resume").
			var run_f := "flatten" if _run_peeking else ("continue" if loaded_game else "play")
			return {"Q": "quit", "E": run_label, "R": "save & resume" if loaded_game else "", "F": run_f}
		Tab.KEEP:
			var peek_label := "inspect ▾" if not _keep_peeking else "—"
			var keep_r := "save slot" if _keep_slot < NUM_KEEP_SLOTS else ""
			return {"Q": "load slot", "E": peek_label, "R": keep_r, "F": "flatten" if _keep_peeking else ""}
		Tab.NEW:
			var new_peek_label := "inspect ▾" if not _new_peeking else "—"
			return {"Q": "start scenario", "E": new_peek_label, "R": "", "F": "flatten" if _new_peeking else ""}
		Tab.BALANCE:
			return {"Q": "− value", "E": "reset", "R": "+ value", "F": ""}
		Tab.DEV:
			if _beat_pick_level > 0:
				return {"Q": "close", "E": "refresh", "R": "start here" if _beat_pick_level == 3 else "open", "F": "back"}
			return {"Q": "", "E": "refresh", "R": "run action", "F": ""}
	return {}

# =============================================================================
# BODY BUILDERS
# =============================================================================

func _build_run_body() -> void:
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	var last_touched_slot := _get_last_touched_slot(gsm)
	var last_touched_info := _get_last_touched_info(gsm, last_touched_slot)

	var farm = InstrumentLocator.resolve_active_farm(self)
	var biome_count := "—"
	if farm and "grid" in farm and farm.grid and farm.grid.has_method("get_all_biomes"):
		biome_count = "%d" % farm.grid.get_all_biomes().size()

	var active_q := "—"
	var done_q := "—"
	var qm = InstrumentLocator.resolve_quest_manager(self, farm)
	if qm:
		if "active_quests" in qm and qm.active_quests is Dictionary:
			active_q = "%d" % qm.active_quests.size()
		if "completed_quests" in qm and qm.completed_quests is Array:
			done_q = "%d" % qm.completed_quests.size()

	_body_box.add_child(_make_section_header("run state"))
	# The build string is the first row: bug reports quote it, and BuildInfo is its one authority.
	_body_box.add_child(_make_kv_row("build", BuildInfo.display()))
	if last_touched_info.is_empty():
		_body_box.add_child(_make_kv_row("default run", "The Demos"))
		_body_box.add_child(_make_kv_row("scenario", DEFAULT_RUN_SCENARIO_ID))
	else:
		var slot_label := "slot %d" % (int(last_touched_slot) + 1)
		_body_box.add_child(_make_kv_row("last touched", slot_label))
		_body_box.add_child(_make_kv_row("save", str(last_touched_info.get("summary", last_touched_info.get("display_name", "saved")))))
		_body_box.add_child(_make_kv_row("save file", str(last_touched_info.get("save_file", "—")).get_file()))
		_body_box.add_child(_make_kv_row("scenario", str(last_touched_info.get("scenario", "—"))))
	_body_box.add_child(_make_spacer(4))
	_body_box.add_child(_make_section_header("this run"))
	_body_box.add_child(_make_kv_row("biomes discovered", biome_count))
	_body_box.add_child(_make_kv_row("quests active", active_q))
	_body_box.add_child(_make_kv_row("quests completed", done_q))

	# Session metadata — scenario, load-from-slot, session length.
	_body_box.add_child(_make_spacer(4))
	_body_box.add_child(_make_section_header("session"))
	var scenario_id := str(gsm.current_scenario_id) if gsm and "current_scenario_id" in gsm else "—"
	_body_box.add_child(_make_kv_row("scenario", scenario_id))
	if gsm and "session_load_slot" in gsm:
		var sls := int(gsm.session_load_slot)
		_body_box.add_child(_make_kv_row("loaded from", "slot %d" % (sls + 1) if sls >= 0 else "fresh start"))
	# Session length — millis since process start, formatted as h:mm:ss.
	var ms: int = Time.get_ticks_msec()
	var total_s: int = int(float(ms) / 1000.0)
	var hh: int = int(float(total_s) / 3600.0)
	var mm: int = int(float(total_s % 3600) / 60.0)
	var ss: int = total_s % 60
	_body_box.add_child(_make_kv_row("session length", "%d:%02d:%02d" % [hh, mm, ss]))

	if _run_peeking:
		_body_box.add_child(_make_spacer(6))
		_body_box.add_child(_make_run_inspect_panel())

func _build_keep_body() -> void:
	_body_box.add_child(_make_section_header("save slots"))
	for i in range(NUM_KEEP_SLOTS):
		_body_box.add_child(_make_keep_slot_row(i))
	_body_box.add_child(_make_spacer(4))
	_body_box.add_child(_make_section_header("autosaves"))
	for i in range(SaveStore.NUM_AUTO_SLOTS):
		_body_box.add_child(_make_auto_slot_row(i))
	_refresh_story_rows()
	_add_story_section()
	if _keep_peeking:
		_body_box.add_child(_make_spacer(6))
		if _keep_slot < NUM_KEEP_SLOTS:
			_body_box.add_child(_make_keep_peek_panel(_keep_slot))
		elif _keep_slot >= FIRST_STORY_ROW:
			_body_box.add_child(_make_story_peek_panel(_keep_slot - FIRST_STORY_ROW))
		else:
			_body_box.add_child(_make_auto_peek_panel(_keep_slot - NUM_KEEP_SLOTS))
	_body_box.add_child(_make_spacer(4))
	var hint := _make_muted_label("GHJ slots · KL; autosaves  ·  A/D every row  ·  Q load  ·  E inspect  ·  R save", 11)
	_body_box.add_child(hint)

## Read from disk when the tab draws or is asked about; a run with no live farm has none.
func _refresh_story_rows() -> void:
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	_story_rows = []
	if gsm and gsm.get("active_farm") != null and is_instance_valid(gsm.active_farm):
		_story_rows = SaveStore.list_story_shelf(str(gsm.current_scenario_id), str(gsm.active_farm.run_id))
	if _keep_slot >= _keep_row_count():
		_keep_slot = _keep_row_count() - 1

func _keep_row_count() -> int:
	return FIRST_STORY_ROW + _story_rows.size()

func _story_row_text(row: Dictionary) -> String:
	return "%s  ·  %s" % [str(row.title), _format_clock(float(row.clock_s))]

func _add_story_section() -> void:
	if _story_rows.is_empty():
		return
	_body_box.add_child(_make_spacer(4))
	_body_box.add_child(_make_section_header("story"))
	var page := maxi(0, _keep_slot - FIRST_STORY_ROW) / STORY_PAGE_ROWS
	var start := page * STORY_PAGE_ROWS
	for i in range(start, mini(start + STORY_PAGE_ROWS, _story_rows.size())):
		_body_box.add_child(_make_story_slot_row(i))
	var pages := (_story_rows.size() + STORY_PAGE_ROWS - 1) / STORY_PAGE_ROWS
	if pages > 1:
		_body_box.add_child(_make_nav_pager("page %d/%d · A/D" % [page + 1, pages]))

func _make_story_slot_row(story_idx: int) -> Control:
	var virtual_idx := FIRST_STORY_ROW + story_idx
	var row := HBoxContainer.new()
	row.name = "StoryRow_%d" % story_idx
	ClickWire.attach(row, _select_item_in_tab.bind(virtual_idx))
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_make_key_chip("·"))
	var name_lbl := Label.new()
	name_lbl.text = _story_row_text(_story_rows[story_idx])
	name_lbl.add_theme_font_size_override("font_size", 12)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var selected := virtual_idx == _keep_slot
	name_lbl.add_theme_color_override("font_color",
			UIStyleFactory.COLOR_TAB_ACTIVE if selected else UIStyleFactory.COLOR_ITEM_IDLE)
	if selected:
		name_lbl.text = "▸ " + name_lbl.text
	row.add_child(name_lbl)
	return row

func _make_story_peek_panel(story_idx: int) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	if story_idx < 0 or story_idx >= _story_rows.size():
		return box
	var entry: Dictionary = _story_rows[story_idx]
	box.add_child(_make_kv_row("story beat", str(entry.title)))
	box.add_child(_make_kv_row("session clock", _format_clock(float(entry.clock_s))))
	box.add_child(_make_kv_row("file", str(entry.path).get_file()))
	return box

func _toggle_keep_peek() -> void:
	_keep_peeking = not _keep_peeking
	_refresh_body()
	_refresh_verb_chips()

func _toggle_run_inspect() -> void:
	_run_peeking = not _run_peeking
	_refresh_body()
	_refresh_verb_chips()

func _make_run_inspect_panel() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)

	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.09, 0.13, 0.9)
	sb.border_color = Color(0.4, 0.55, 0.7, 0.5)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", sb)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(box)

	var farm = InstrumentLocator.resolve_active_farm(self)
	if farm:
		var phz := UIStyleFactory.get_physics_fps_from_farm(farm)
		var sr := UIStyleFactory.get_slice_rate_from_farm(farm)
		if phz > 0.0:
			box.add_child(_make_kv_row("tick rate", "%.1f PhHz" % phz))
		if sr.slices > 0.0:
			box.add_child(_make_kv_row("evol rate", "%.0f/s [%dB]" % [sr.slices, sr.biomes]))

	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if gsm and gsm.get("current_state") != null:
		var st = gsm.current_state
		if "seed" in st:
			box.add_child(_make_kv_row("world seed", str(st.seed)))

	if box.get_child_count() == 0:
		box.add_child(_make_muted_label("no physics data available", 12))

	return panel

func _make_keep_peek_panel(slot: int) -> Control:
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	var info: Dictionary = {}
	if gsm and "save_load" in gsm:
		info = gsm.save_load.peek_save_slot(slot)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)

	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.09, 0.13, 0.9)
	sb.border_color = Color(0.4, 0.55, 0.7, 0.5)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", sb)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(box)

	if not info.get("exists", false):
		box.add_child(_make_muted_label("slot %d  —  empty" % (slot + 1), 12))
		return panel

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 8)
	var marker := str(info.get("marker_emoji", "💾"))
	var title_lbl := Label.new()
	title_lbl.text = "%s  %s" % [marker, str(info.get("display_name", "slot %d" % (slot + 1)))]
	title_lbl.add_theme_font_size_override("font_size", 14)
	title_lbl.add_theme_color_override("font_color", Color(1.0, 0.9, 0.6, 1.0))
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title_lbl)
	box.add_child(title_row)

	var sep := HSeparator.new()
	sep.add_theme_color_override("color", Color(0.35, 0.45, 0.6, 0.4))
	box.add_child(sep)

	box.add_child(_make_kv_row("scenario", str(info.get("scenario", "—"))))
	var clock_raw = info.get("clock_s", -1.0)
	var clock_str := _format_clock(float(clock_raw)) if float(clock_raw) >= 0.0 else "—"
	box.add_child(_make_kv_row("session clock", clock_str))
	box.add_child(_make_kv_row("grid", str(info.get("grid_size", "—"))))
	var credits_val = info.get("credits", null)
	var credits_str := "💰 %d" % int(credits_val) if credits_val != null else "—"
	box.add_child(_make_kv_row("credits", credits_str))
	var save_file := str(info.get("save_file", ""))
	if save_file != "":
		box.add_child(_make_kv_row("file", save_file.get_file()))

	return panel

func _make_keep_slot_row(idx: int) -> Control:
	var row := HBoxContainer.new()
	ClickWire.attach(row, _select_item_in_tab.bind(idx))
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var key_str: String = ITEM_KEYS[idx] if idx < ITEM_KEYS.size() else str(idx + 1)
	row.add_child(_make_key_chip(key_str))

	var name_lbl := Label.new()
	name_lbl.text = "slot %d" % (idx + 1)
	name_lbl.add_theme_font_size_override("font_size", 13)
	name_lbl.custom_minimum_size = Vector2(90, 0)
	row.add_child(name_lbl)

	var detail := Label.new()
	detail.text = _slot_detail_text(idx)
	detail.add_theme_font_size_override("font_size", 12)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(detail)

	var selected := idx == _keep_slot
	var c := UIStyleFactory.COLOR_TAB_ACTIVE if selected else UIStyleFactory.COLOR_ITEM_IDLE
	if _slot_detail_text(idx) == "empty":
		c = UIStyleFactory.COLOR_ITEM_EMPTY if not selected else UIStyleFactory.COLOR_TAB_ACTIVE
	name_lbl.add_theme_color_override("font_color", c)
	detail.add_theme_color_override("font_color", c)
	if selected:
		name_lbl.text = "▸ " + name_lbl.text
	return row

func _make_auto_slot_row(auto_idx: int) -> Control:
	var virtual_idx := NUM_KEEP_SLOTS + auto_idx
	var row := HBoxContainer.new()
	ClickWire.attach(row, _select_item_in_tab.bind(virtual_idx))
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var key_str: String = ITEM_KEYS[virtual_idx] if virtual_idx < ITEM_KEYS.size() else str(virtual_idx + 1)
	row.add_child(_make_key_chip(key_str))

	var name_lbl := Label.new()
	name_lbl.text = "auto %d" % (auto_idx + 1)
	name_lbl.add_theme_font_size_override("font_size", 13)
	name_lbl.custom_minimum_size = Vector2(90, 0)
	row.add_child(name_lbl)

	var detail := Label.new()
	detail.text = _auto_slot_detail_text(auto_idx)
	detail.add_theme_font_size_override("font_size", 12)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(detail)

	var selected := virtual_idx == _keep_slot
	var c := UIStyleFactory.COLOR_TAB_ACTIVE if selected else UIStyleFactory.COLOR_ITEM_IDLE
	if detail.text == "empty":
		c = UIStyleFactory.COLOR_ITEM_EMPTY if not selected else UIStyleFactory.COLOR_TAB_ACTIVE
	name_lbl.add_theme_color_override("font_color", c)
	detail.add_theme_color_override("font_color", c)
	if selected:
		name_lbl.text = "▸ " + name_lbl.text
	return row


func _auto_slot_detail_text(auto_idx: int) -> String:
	if not SaveStore.auto_save_exists(auto_idx):
		return "empty"
	var mtime := FileAccess.get_modified_time(SaveStore.get_auto_save_path(auto_idx))
	var dt := Time.get_datetime_dict_from_unix_time(mtime)
	var stamp := "%02d/%02d %02d:%02d" % [dt.month, dt.day, dt.hour, dt.minute]
	var star := " ★" if SaveStore.newest_auto_slot() == auto_idx else ""
	return "%s%s" % [stamp, star]


func _make_auto_peek_panel(auto_idx: int) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.09, 0.13, 0.9)
	sb.border_color = Color(0.4, 0.55, 0.7, 0.5)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", sb)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(box)
	if not SaveStore.auto_save_exists(auto_idx):
		box.add_child(_make_muted_label("auto %d  —  empty" % (auto_idx + 1), 12))
		return panel
	var path := SaveStore.get_auto_save_path(auto_idx)
	box.add_child(_make_kv_row("written", _auto_slot_detail_text(auto_idx).trim_suffix(" ★")))
	box.add_child(_make_kv_row("file", path.get_file()))
	box.add_child(_make_muted_label("written automatically on story beats + every 5 min · Q loads it", 11))
	return panel


func _slot_detail_text(slot: int) -> String:
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	var last_touched := _get_last_touched_slot(gsm)
	var marker := " ★" if last_touched == slot else ""
	if gsm and "save_load" in gsm:
		var info = gsm.save_load.peek_save_slot(slot)
		if info and typeof(info) == TYPE_DICTIONARY and info.get("exists", false):
			return "%s%s" % [str(info.get("summary", "saved")), marker]
		return "empty"
	if last_touched == slot:
		return "last touched ★"
	return "—"

func _build_new_body() -> void:
	_body_box.add_child(_make_section_header("new game"))
	for i in range(SCENARIO_LIST.size()):
		_body_box.add_child(_make_scenario_row(i))
	if _new_peeking:
		_body_box.add_child(_make_spacer(6))
		_body_box.add_child(_make_scenario_peek_panel(_new_item))
	_body_box.add_child(_make_spacer(4))
	var hint := _make_muted_label("GH pick  ·  E inspect  ·  R start", 11)
	_body_box.add_child(hint)

func _make_scenario_row(idx: int) -> Control:
	var entry: Dictionary = SCENARIO_LIST[idx]
	var row := HBoxContainer.new()
	ClickWire.attach(row, _select_item_in_tab.bind(idx))
	row.add_theme_constant_override("separation", 10)
	var key_str: String = ITEM_KEYS[idx] if idx < ITEM_KEYS.size() else "?"
	row.add_child(_make_key_chip(key_str))
	var name_lbl := Label.new()
	name_lbl.text = str(entry.get("label", entry.get("id", "—")))
	name_lbl.add_theme_font_size_override("font_size", 13)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_lbl)
	var desc_lbl := Label.new()
	desc_lbl.text = str(entry.get("desc", ""))
	desc_lbl.add_theme_font_size_override("font_size", 11)
	desc_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	row.add_child(desc_lbl)
	var selected := idx == _new_item
	var c := UIStyleFactory.COLOR_TAB_ACTIVE if selected else UIStyleFactory.COLOR_ITEM_IDLE
	name_lbl.add_theme_color_override("font_color", c)
	if selected:
		name_lbl.text = "▸ " + name_lbl.text
	return row

func _make_scenario_peek_panel(idx: int) -> Control:
	var panel := VBoxContainer.new()
	panel.add_theme_constant_override("separation", 4)
	if idx < 0 or idx >= SCENARIO_LIST.size():
		return panel
	var entry: Dictionary = SCENARIO_LIST[idx]
	var scenario_id: String = str(entry.get("id", ""))
	panel.add_child(_make_section_header(str(entry.get("label", scenario_id))))
	var save_store_class = load("res://Core/GameState/SaveStore.gd")
	if not save_store_class:
		panel.add_child(_make_muted_label("(could not load scenario)", 11))
		return panel
	var state = save_store_class.load_scenario(scenario_id)
	if not state:
		panel.add_child(_make_muted_label("scenario file missing", 11))
		return panel
	# Show starting economy summary
	var credits_text := ""
	if state.all_emoji_credits:
		var top: Array = []
		for emoji in state.all_emoji_credits:
			var amt = int(state.all_emoji_credits[emoji])
			if amt > 0:
				top.append(GlyphLanguage.count(str(emoji), amt))
			if top.size() >= 6:
				break
		credits_text = "  ".join(top)
	panel.add_child(_make_kv_row("credits", credits_text if credits_text != "" else "—"))
	panel.add_child(_make_kv_row("grid", "%d×%d" % [state.grid_width, state.grid_height]))
	panel.add_child(_make_kv_row("biomes", "%d charted" % WorldTree.from_state(state).charted_names().size()))
	return panel

func _toggle_new_peek() -> void:
	_new_peeking = not _new_peeking
	_refresh_body()
	_refresh_verb_chips()

## Q on NEW — arm path. With a live run, arms NEW_DISCARD: a new scenario
## throws the run away, which deserves one deliberate F (same chord as
## LOAD_DISCARD). With nothing to lose (fresh boot), it starts straight away.
func _start_new_scenario() -> void:
	if _selected_scenario_id() == "":
		return
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if not gsm or not ("session_lifecycle" in gsm):
		return
	if _has_loaded_game():
		_request_confirm(PendingAction.NEW_DISCARD)
		return
	_do_start_new_scenario()

func _do_start_new_scenario() -> void:
	var scenario_id := _selected_scenario_id()
	if scenario_id == "":
		return
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if not gsm or not ("session_lifecycle" in gsm):
		return
	deactivate()
	gsm.session_lifecycle.request_fresh_restart(false, scenario_id)

func _selected_scenario_id() -> String:
	if _new_item < 0 or _new_item >= SCENARIO_LIST.size():
		return ""
	return str(SCENARIO_LIST[_new_item].get("id", ""))

func _selected_scenario_label() -> String:
	if _new_item < 0 or _new_item >= SCENARIO_LIST.size():
		return "a new scenario"
	return str(SCENARIO_LIST[_new_item].get("label", "a new scenario"))

func _build_dev_body() -> void:
	# ── Live system metrics ──────────────────────────────────────────────────
	_body_box.add_child(_make_section_header("system"))
	_body_box.add_child(_make_kv_row("version", "%s · %s" % [
		BuildInfo.display(),
		OS.get_name()
	]))
	var fps := int(Engine.get_frames_per_second())
	var proc_ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var phys_ms := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	var mem_mb := Performance.get_monitor(Performance.MEMORY_STATIC) / 1_000_000.0
	var obj_count := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var node_count := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	_body_box.add_child(_make_kv_row("fps", "%d" % fps))
	_body_box.add_child(_make_kv_row("process / physics", "%.2f ms  /  %.2f ms" % [proc_ms, phys_ms]))
	_body_box.add_child(_make_kv_row("memory", "%.1f MB" % mem_mb))
	_body_box.add_child(_make_kv_row("objects / nodes", "%d / %d" % [obj_count, node_count]))

	# ── Batcher metrics ──────────────────────────────────────────────────────
	var farm = InstrumentLocator.resolve_active_farm(self)
	if farm and "biome_evolution_batcher" in farm and farm.biome_evolution_batcher:
		var batcher = farm.biome_evolution_batcher
		if batcher.has_method("get_performance_metrics"):
			var m: Dictionary = batcher.get_performance_metrics()
			_body_box.add_child(_make_spacer(4))
			_body_box.add_child(_make_section_header("batcher"))
			var batch_avg := float(m.get("avg_batch_time_ms", 0.0))
			var frame_avg := float(m.get("avg_frame_time_ms", 0.0))
			_body_box.add_child(_make_kv_row("batch / frame avg", "%.2f ms  /  %.2f ms" % [batch_avg, frame_avg]))
			_body_box.add_child(_make_kv_row("buffer state", str(m.get("buffer_state", "—"))))
			_body_box.add_child(_make_kv_row("biomes", "%d active  %d paused" % [int(m.get("biomes_active", 0)), int(m.get("biomes_paused", 0))]))
			_body_box.add_child(_make_kv_row("packets pending", "%d" % int(m.get("packets_pending", 0))))
			var stall_warns := int(m.get("watchdog_stall_warnings", 0))
			if stall_warns > 0:
				_body_box.add_child(_make_kv_row("⚠ stall warnings", "%d" % stall_warns))

	# ── Dev actions ──────────────────────────────────────────────────────────
	_body_box.add_child(_make_spacer(4))
	if _beat_pick_level > 0:
		_build_beat_picker()
		return
	_body_box.add_child(_make_section_header("actions"))
	for i in range(DEV_ACTIONS.size()):
		_body_box.add_child(_make_dev_action_row(i))
	_body_box.add_child(_make_spacer(4))
	_body_box.add_child(_make_muted_label("GHJ pick  ·  W/S nav  ·  E refresh metrics  ·  R run", 11))

func _make_dev_action_row(idx: int) -> Control:
	var row := HBoxContainer.new()
	ClickWire.attach(row, _select_item_in_tab.bind(idx))
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var key_str: String = ITEM_KEYS[idx] if idx < ITEM_KEYS.size() else "?"
	row.add_child(_make_key_chip(key_str))

	var action: Dictionary = DEV_ACTIONS[idx]
	var name_lbl := Label.new()
	name_lbl.text = str(action.get("label", "—"))
	name_lbl.add_theme_font_size_override("font_size", 13)
	name_lbl.custom_minimum_size = Vector2(130, 0)
	row.add_child(name_lbl)

	var desc_lbl := Label.new()
	desc_lbl.text = str(action.get("desc", ""))
	desc_lbl.add_theme_font_size_override("font_size", 11)
	desc_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(desc_lbl)

	var selected := idx == _dev_action_idx
	var c := UIStyleFactory.COLOR_TAB_ACTIVE if selected else UIStyleFactory.COLOR_ITEM_IDLE
	name_lbl.add_theme_color_override("font_color", c)
	if selected:
		name_lbl.text = "▸ " + name_lbl.text
	return row

func _execute_dev_action(idx: int) -> void:
	if idx >= DEV_ACTIONS.size():
		return
	var action_id: String = str(DEV_ACTIONS[idx].get("id", ""))
	match action_id:
		"full_reset":
			_request_confirm(PendingAction.DEV_RESTART)
		"print_biome_registry":
			var reg := BiomeRegistry.get_shared()
			reg.debug_print_all()
			_refresh_body()
		"validate_biomes":
			var reg2 := BiomeRegistry.get_shared()
			var ok := reg2.validate_exportable()
			print("BiomeRegistry.validate_exportable() → %s" % ("OK" if ok else "FAIL"))
			_refresh_body()
		"print_batcher":
			var farm = InstrumentLocator.resolve_active_farm(self)
			if farm and "biome_evolution_batcher" in farm and farm.biome_evolution_batcher:
				var m: Dictionary = farm.biome_evolution_batcher.get_performance_metrics()
				print("=== BATCHER METRICS ===")
				var keys := m.keys()
				keys.sort()
				for k in keys:
					print("  %s: %s" % [k, str(m[k])])
			_refresh_body()
		"start_at_beat":
			_beat_pick_level = 1
			_beat_pick_idx = 0
			_beat_pick_page = 0
			_refresh_body()
			_refresh_verb_chips()
		"copy_logs":
			var report := _gather_log_report()
			DisplayServer.clipboard_set(report)
			print("📋 Log report copied to clipboard (%d chars) — paste it in your bug report" % report.length())
			_refresh_body()

# -----------------------------------------------------------------------------
# Dev → start at beat… (campaign → act → beat), read from the compiled spec:
# campaign_runtime.json for the campaign/act titles, story_flags.json for beats.
# -----------------------------------------------------------------------------

## Rows at the current picker level: [{id, label, desc}].
func _beat_pick_rows() -> Array:
	var rows: Array = []
	match _beat_pick_level:
		1:
			for c in CampaignRuntime.campaigns():
				if c is Dictionary:
					rows.append({"id": str(c.get("id", "")), "label": str(c.get("title", c.get("id", ""))),
							"desc": "%d acts" % (c.get("acts", []) as Array).size()})
		2:
			for a in CampaignRuntime.campaign(_beat_pick_campaign).get("acts", []):
				if a is Dictionary:
					rows.append({"id": int(a.get("act", 0)), "label": "Act %d — %s" % [int(a.get("act", 0)), str(a.get("title", ""))],
							"desc": "%d chapters" % (a.get("chapters", []) as Array).size()})
		3:
			for f in _beat_pick_flags():
				if str(f.get("campaign", "")) == _beat_pick_campaign \
						and int(f.get("campaign_act", -1)) == _beat_pick_act:
					var auto := not (f.get("arc_quest") is Dictionary)
					rows.append({"id": str(f.get("id", "")), "label": str(f.get("display_name", f.get("id", ""))),
							"desc": "%s%s" % [str(f.get("chapter_title", f.get("chapter", ""))), "  · auto" if auto else ""]})
	return rows


func _beat_pick_flags() -> Array:
	var qm = InstrumentLocator.resolve_quest_manager(self, InstrumentLocator.resolve_active_farm(self))
	if qm != null and qm.has_method("get_all_story_flags") and not (qm.get_all_story_flags() as Array).is_empty():
		return qm.get_all_story_flags()
	var res: Dictionary = preload("res://Core/Config/JsonFileLoader.gd").load_json(
		"res://Core/Quests/data/story_flags.json", {"context": "EscapeMenu", "required": false})
	return res.get("data", []) if res.get("ok", false) and res.get("data") is Array else []


func _build_beat_picker() -> void:
	var crumbs := "start at beat"
	if _beat_pick_level >= 2:
		crumbs += "  ›  " + str(CampaignRuntime.campaign(_beat_pick_campaign).get("title", _beat_pick_campaign))
	if _beat_pick_level >= 3:
		crumbs += "  ›  act %d" % _beat_pick_act
	_body_box.add_child(_make_section_header(crumbs))
	var rows := _beat_pick_rows()
	var page_size := ITEM_KEYS.size()
	var max_page: int = max(0, int(float(rows.size() - 1) / float(page_size)))
	_beat_pick_page = clampi(_beat_pick_page, 0, max_page)
	var start := _beat_pick_page * page_size
	for i in range(start, mini(start + page_size, rows.size())):
		var row := HBoxContainer.new()
		ClickWire.attach(row, _select_item_in_tab.bind(i - start))
		row.add_theme_constant_override("separation", 10)
		row.add_child(_make_key_chip(ITEM_KEYS[i - start]))
		var name_lbl := Label.new()
		name_lbl.text = str(rows[i].get("label", ""))
		name_lbl.add_theme_font_size_override("font_size", 13)
		name_lbl.custom_minimum_size = Vector2(160, 0)
		var selected := i == _beat_pick_idx
		name_lbl.add_theme_color_override("font_color",
				UIStyleFactory.COLOR_TAB_ACTIVE if selected else UIStyleFactory.COLOR_ITEM_IDLE)
		if selected:
			name_lbl.text = "▸ " + name_lbl.text
		row.add_child(name_lbl)
		var desc_lbl := Label.new()
		desc_lbl.text = str(rows[i].get("desc", ""))
		desc_lbl.add_theme_font_size_override("font_size", 11)
		desc_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
		desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(desc_lbl)
		_body_box.add_child(row)
	if max_page > 0:
		_body_box.add_child(_make_nav_pager("page %d/%d · A/D" % [_beat_pick_page + 1, max_page + 1]))
	_body_box.add_child(_make_spacer(4))
	var verb := "start here" if _beat_pick_level == 3 else "open"
	_body_box.add_child(_make_muted_label("GHJKL; pick  ·  R %s  ·  F back  ·  Q close" % verb, 11))


func _beat_pick_select(slot: int) -> void:
	var idx := _beat_pick_page * ITEM_KEYS.size() + slot
	if idx < _beat_pick_rows().size() and idx != _beat_pick_idx:
		_beat_pick_idx = idx
		_refresh_body()


func _beat_pick_page_step(step: int) -> void:
	var rows := _beat_pick_rows()
	var page_size := ITEM_KEYS.size()
	var max_page: int = max(0, int(float(rows.size() - 1) / float(page_size)))
	_beat_pick_page = clampi(_beat_pick_page + step, 0, max_page)
	_beat_pick_idx = clampi(_beat_pick_idx, _beat_pick_page * page_size,
			maxi(_beat_pick_page * page_size, mini((_beat_pick_page + 1) * page_size, rows.size()) - 1))
	_refresh_body()


## R: descend a level, or start the run at the picked beat.
func _beat_pick_advance() -> void:
	var rows := _beat_pick_rows()
	if _beat_pick_idx < 0 or _beat_pick_idx >= rows.size():
		return
	var picked = rows[_beat_pick_idx].get("id")
	match _beat_pick_level:
		1:
			_beat_pick_campaign = str(picked)
		2:
			_beat_pick_act = int(picked)
		3:
			var beat_id := str(picked)
			_beat_pick_level = 0
			deactivate()
			if not CampaignFixture.jump(beat_id):
				_toast_shell("could not start at %s — no session to restart" % beat_id)
			return
	_beat_pick_level += 1
	_beat_pick_idx = 0
	_beat_pick_page = 0
	_refresh_body()
	_refresh_verb_chips()


## F: back up one level (closing the picker from the top level).
func _beat_pick_back() -> void:
	_beat_pick_level = maxi(0, _beat_pick_level - 1)
	_beat_pick_idx = 0
	_beat_pick_page = 0
	_refresh_body()
	_refresh_verb_chips()


## Build the clipboard payload for a bug report: version + platform header,
## then the tail of the engine log (push_error/warnings land there via
## debug/file_logging). Read-only — never writes anything to disk.
func _gather_log_report() -> String:
	var lines: Array = []
	lines.append("SpaceWheat %s" % BuildInfo.display())
	lines.append("%s · Godot %s" % [OS.get_name(), str(Engine.get_version_info().get("string", "?"))])
	lines.append("")
	var log_path := "user://logs/godot.log"
	if FileAccess.file_exists(log_path):
		var f := FileAccess.open(log_path, FileAccess.READ)
		if f:
			var log_lines := f.get_as_text().split("\n")
			var start := maxi(0, log_lines.size() - 200)
			lines.append("--- godot.log (last %d of %d lines) ---" % [log_lines.size() - start, log_lines.size()])
			for i in range(start, log_lines.size()):
				lines.append(log_lines[i])
	else:
		lines.append("(no engine log at %s)" % log_path)
	return "\n".join(lines)

# =============================================================================
# SMALL RENDER HELPERS
# =============================================================================

func _make_section_header(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text.to_upper()
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", Color(0.55, 0.7, 0.85, 0.75))
	return lbl

func _make_kv_row(key: String, value: String) -> Control:
	# Historical quirk kept: no autowrap on the value column here.
	return OverlayChrome.kv_row(key, value, 140, false)

func _make_key_chip(key_text: String) -> Label:
	return OverlayChrome.key_chip(key_text)

func _make_muted_label(text: String, icon_size: int) -> Label:
	return OverlayChrome.muted_label(text, icon_size)

func _make_spacer(h: int) -> Control:
	return OverlayChrome.spacer(h)

## Mouse parity for A/D paging on the Balance settings list (mouse-only
## campaign wave 15 — same gap class ControlsOverlay's Arc tab had: a "page
## N/M · A/D" footer with zero click affordance). Two glyphs reuse the same
## _on_navigate() the A/D keys already call — one authority, no duplicated
## paging logic.
func _make_nav_pager(label_text: String) -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	var prev_lbl := _make_muted_label("◀", 11)
	prev_lbl.name = "NavPagerPrev"
	ClickWire.attach(prev_lbl, _on_navigate.bind(Vector2i(-1, 0)))
	row.add_child(prev_lbl)
	# AUTOWRAP_OFF: this label sits in a shrink-to-fit centered HBoxContainer
	# with no width budget — an autowrap label in that layout collapses to a
	# near-zero minimum width and wraps after nearly every character.
	var page_lbl := _make_muted_label(label_text, 10)
	page_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(page_lbl)
	var next_lbl := _make_muted_label("▶", 11)
	next_lbl.name = "NavPagerNext"
	ClickWire.attach(next_lbl, _on_navigate.bind(Vector2i(1, 0)))
	row.add_child(next_lbl)
	return row

# =============================================================================
# BODY: BALANCE — live economy/system tunables + read-only action cost inspector.
# =============================================================================

func _build_balance_body() -> void:
	_refresh_balance_snapshot()
	_ensure_balance_settings_loaded()

	# === SETTINGS LIST (Q − value · E reset · R + value · GHJKL; pick) ===
	_body_box.add_child(_make_section_header("settings"))
	var page_size: int = ITEM_KEYS.size()
	var page_start: int = _balance_setting_page * page_size
	var page_end: int = mini(page_start + page_size, _balance_settings.size())
	for i in range(page_start, page_end):
		_body_box.add_child(_make_balance_setting_row(i, i - page_start))
	var page_count: int = max(1, int(ceil(float(_balance_settings.size()) / float(page_size))))
	if page_count > 1:
		_body_box.add_child(_make_muted_label(
			"Q − value  ·  R + value  ·  E reset  ·  GHJKL; pick  ·  A/D page (%d/%d)" % [
				_balance_setting_page + 1, page_count], 11))
		_body_box.add_child(_make_nav_pager("page %d/%d" % [_balance_setting_page + 1, page_count]))
	else:
		_body_box.add_child(_make_muted_label(
			"Q − value  ·  R + value  ·  E reset  ·  GHJKL; pick", 11))
	_body_box.add_child(_make_spacer(6))

	# === BELOW: read-only action-cost inspector (kept for context) ===
	if _balance_snapshot.is_empty():
		_body_box.add_child(_make_muted_label("(action cost inspector unavailable — no active farm)", 11))
		return
	_body_box.add_child(_make_section_header("profile"))
	var profile_id := str(_balance_snapshot.get("profile_id", "default"))
	var profile_name := str(_balance_snapshot.get("profile_display_name", profile_id))
	_body_box.add_child(_make_kv_row("id", profile_id))
	_body_box.add_child(_make_kv_row("name", profile_name))

	_body_box.add_child(_make_spacer(4))
	_body_box.add_child(_make_section_header("actions"))

	if _balance_action_keys.is_empty():
		_body_box.add_child(_make_muted_label("no actions configured.", 12))
	else:
		var total := _balance_action_keys.size()
		var act_page_size := ITEM_KEYS.size()
		var act_page := int(float(_balance_action_idx) / float(act_page_size))
		var start := act_page * act_page_size
		var end: int = mini(start + act_page_size, total)
		for i in range(start, end):
			_body_box.add_child(_make_balance_action_row(i, i - start))
		var pages := int(ceil(float(total) / float(act_page_size)))
		_body_box.add_child(_make_muted_label(
			"action (%d/%d, p%d/%d) — read-only inspector" % [_balance_action_idx + 1, total, act_page + 1, pages],
			11,
		))

	_body_box.add_child(_make_spacer(4))
	_body_box.add_child(_make_section_header("selected action detail"))
	if _balance_action_idx < _balance_action_keys.size():
		var action: String = _balance_action_keys[_balance_action_idx]
		var costs: Dictionary = _balance_snapshot.get("action_costs", {})
		_body_box.add_child(_make_kv_row("cost", _format_cost(costs.get(action, {}))))
		var roi_notes: Dictionary = _balance_snapshot.get("roi_notes", {})
		_body_box.add_child(_make_kv_row("roi", str(roi_notes.get(action, "—"))))

	var quest: Dictionary = _balance_snapshot.get("quest_rewards", {})
	var quest_ratio = quest.get("resource_reward_base_ratio", null)
	if quest_ratio != null:
		_body_box.add_child(_make_kv_row("quest reward ratio", "%.2f" % float(quest_ratio)))

	if not _balance_biomes.is_empty():
		_body_box.add_child(_make_spacer(4))
		_body_box.add_child(_make_section_header("timescale"))
		var biome_name: String = _balance_biomes[_balance_biome_idx]
		_body_box.add_child(_make_kv_row(
			"biome",
			"%s  (%d/%d)" % [biome_name, _balance_biome_idx + 1, _balance_biomes.size()],
		))
		if bool(_balance_projection.get("ok", false)):
			var stride := int(_balance_projection.get("recommended_stride", -1))
			var dt := float(_balance_projection.get("recommended_dt", -1.0))
			var top := str(_balance_projection.get("top_emoji", ""))
			var top_p := float(_balance_projection.get("top_probability", 0.0))
			if stride >= 0 and dt > 0.0:
				_body_box.add_child(_make_kv_row("recommend", "stride %d  dt %.4f" % [stride, dt]))
			if top != "":
				_body_box.add_child(_make_kv_row("top target", "%s  p=%.3f" % [top, top_p]))
		else:
			_body_box.add_child(_make_muted_label("projection unavailable", 11))

func _make_balance_setting_row(idx: int, slot_idx: int) -> Control:
	var row := HBoxContainer.new()
	ClickWire.attach(row, _select_item_in_tab.bind(slot_idx))
	row.add_theme_constant_override("separation", 10)
	var key_str: String = ITEM_KEYS[slot_idx] if slot_idx < ITEM_KEYS.size() else "?"
	row.add_child(_make_key_chip(key_str))

	var setting: Dictionary = _balance_settings[idx]
	var cat_lbl := Label.new()
	cat_lbl.text = str(setting.get("category", ""))
	cat_lbl.add_theme_font_size_override("font_size", 11)
	cat_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	cat_lbl.custom_minimum_size = Vector2(70, 0)
	row.add_child(cat_lbl)

	var name_lbl := Label.new()
	name_lbl.text = str(setting.get("label", setting.get("id", "—")))
	name_lbl.add_theme_font_size_override("font_size", 13)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_lbl)

	var value_lbl := Label.new()
	value_lbl.text = _balance_setting_format(setting)
	value_lbl.add_theme_font_size_override("font_size", 13)
	value_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_VALUE)
	row.add_child(value_lbl)

	var selected := idx == _balance_setting_idx
	var c := UIStyleFactory.COLOR_TAB_ACTIVE if selected else UIStyleFactory.COLOR_ITEM_IDLE
	name_lbl.add_theme_color_override("font_color", c)
	if selected:
		name_lbl.text = "▸ " + name_lbl.text
	return row

func _make_balance_action_row(idx: int, slot_idx: int) -> Control:
	var row := HBoxContainer.new()
	ClickWire.attach(row, _select_item_in_tab.bind(slot_idx))
	row.add_theme_constant_override("separation", 10)
	var key_str: String = ITEM_KEYS[slot_idx] if slot_idx < ITEM_KEYS.size() else "?"
	row.add_child(_make_key_chip(key_str))

	var action_name: String = _balance_action_keys[idx]
	var name_lbl := Label.new()
	name_lbl.text = action_name
	name_lbl.add_theme_font_size_override("font_size", 13)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_lbl)

	var costs: Dictionary = _balance_snapshot.get("action_costs", {})
	var cost_lbl := Label.new()
	cost_lbl.text = _format_cost(costs.get(action_name, {}))
	# (No footnote any more: every action cost in this table is the flat price
	# the wallet actually loses. The footnote existed because measure secretly
	# scaled with pair affinity — a tester paid 3👥 against "measure: 👥1" —
	# and 2026-08-25 deleted the multiplier instead of annotating it.)
	cost_lbl.add_theme_font_size_override("font_size", 12)
	cost_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_VALUE)
	row.add_child(cost_lbl)

	var selected := idx == _balance_action_idx
	var c := UIStyleFactory.COLOR_TAB_ACTIVE if selected else UIStyleFactory.COLOR_ITEM_IDLE
	name_lbl.add_theme_color_override("font_color", c)
	if selected:
		name_lbl.text = "▸ " + name_lbl.text
	return row

# =============================================================================
# BALANCE — settings tunables (Q − value / R + value / E reset)
# =============================================================================

# Static catalog of tunables Balance exposes. value_path is read/written
# through GameState.balance_workbench_config (defaults from BalanceConfig).
# music_volume rides alongside as a non-config tunable handled directly via
# MusicManager. Every economy/physics knob is DERIVED from BalanceConfig.TUNABLES
# via board_specs() — the single source of truth. open_only rows (Lindbladian-only)
# are filtered out in the closed system.
const _MUSIC_ROW := {"id": "music_volume", "label": "Music volume", "category": "Audio", "value_path": [], "kind": "music_pct", "step": 5, "min": 0, "max": 100, "default": 45}
# Harvest-loop juice (#60): how loud the flourish is, and whether anything moves.
# Persisted by FeedbackTuning beside the audio volumes.
const _FEEDBACK_ROW := {"id": "feedback_intensity", "label": "Feedback", "category": "Audio", "value_path": [], "kind": "feedback_pct", "step": 25, "min": 0, "max": 100, "default": 100}
const _MOTION_ROW := {"id": "reduced_motion", "label": "Reduced motion", "category": "Audio", "value_path": [], "kind": "toggle_motion", "step": 1, "min": 0, "max": 1, "default": 0}

const _DISPLAY_ROW := {"id": "display_mode", "label": "Display (F11)", "category": "Display", "value_path": [], "kind": "display_mode", "step": 1, "min": 0, "max": 1, "default": 0}

func _display_settings() -> Node:
	return get_node_or_null("/root/DisplaySettings")

func _ensure_balance_settings_loaded() -> void:
	if _balance_settings.is_empty():
		_balance_settings = [_MUSIC_ROW.duplicate(true), _FEEDBACK_ROW.duplicate(true), _MOTION_ROW.duplicate(true), _DISPLAY_ROW.duplicate(true)]
		var closed: bool = not BalanceConfig.dissipative_enabled()
		for d in BalanceConfig.board_specs():
			if closed and bool(d.get("open_only", false)):
				continue  # dead knob in the closed system
			_balance_settings.append(d.duplicate(true))
	_balance_setting_idx = clampi(_balance_setting_idx, 0, max(0, _balance_settings.size() - 1))
	var page_size: int = ITEM_KEYS.size()
	var max_page: int = max(0, int(float(_balance_settings.size() - 1) / float(page_size)))
	_balance_setting_page = clampi(_balance_setting_page, 0, max_page)

func _balance_setting_value(setting: Dictionary) -> Variant:
	var kind: String = str(setting.get("kind", "float"))
	if kind == "music_pct":
		var music = get_node_or_null("/root/MusicManager")
		if music and music.has_method("get_volume"):
			return int(round(float(music.get_volume()) * 100.0))
		return int(setting.get("default", 70))
	if kind == "feedback_pct":
		return int(round(FeedbackTuning.intensity() * 100.0))
	if kind == "toggle_motion":
		return 1 if FeedbackTuning.reduced_motion() else 0
	if kind == "display_mode":
		var ds = _display_settings()
		return 1 if (ds and ds.is_fullscreen()) else 0
	var path: Array = setting.get("value_path", [])
	if path.is_empty():
		return setting.get("default", 0.0)
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if gsm and "balance_workbench_config" in gsm:
		var cfg = gsm.balance_workbench_config
		if typeof(cfg) == TYPE_DICTIONARY:
			var node = cfg
			for key in path:
				if typeof(node) != TYPE_DICTIONARY or not node.has(key):
					return setting.get("default", 0.0)
				node = node[key]
			return node
	return setting.get("default", 0.0)

func _balance_setting_set_value(setting: Dictionary, value: Variant) -> void:
	var kind: String = str(setting.get("kind", "float"))
	if kind == "music_pct":
		var music = get_node_or_null("/root/MusicManager")
		if music and music.has_method("set_volume"):
			music.set_volume(clampf(float(value) / 100.0, 0.0, 1.0))
		return
	if kind == "feedback_pct":
		FeedbackTuning.set_intensity(float(value) / 100.0)
		return
	if kind == "toggle_motion":
		FeedbackTuning.set_reduced_motion(int(value) != 0)
		return
	if kind == "display_mode":
		var ds = _display_settings()
		if ds:
			ds.set_fullscreen(int(value) != 0)
		return
	var path: Array = setting.get("value_path", [])
	if path.is_empty():
		return
	var gsm = get_node_or_null("/root/GameStateManager")
	if not gsm or not ("current_state" in gsm) or not gsm.current_state:
		return
	# Apply LIVE to the running economy too — not just the saved config — so board edits
	# take effect immediately. Builds the same nested patch the rig balance_patch uses; the
	# instrument input applies it, and refuses it in the past (then nothing is written).
	if InstrumentLocator.resolve_active_farm(self):
		var patch: Dictionary = {}
		var cursor: Dictionary = patch
		for i in range(path.size() - 1):
			cursor[str(path[i])] = {}
			cursor = cursor[str(path[i])]
		cursor[str(path[path.size() - 1])] = value
		var shell = InstrumentLocator.resolve_player_shell(self)
		if shell == null or shell.instrument_input == null \
				or not shell.instrument_input.apply_balance_patch(patch):
			return
	if gsm.current_state.has_method("set_balance_config_value"):
		gsm.current_state.set_balance_config_value(path, value)

func _balance_setting_format(setting: Dictionary) -> String:
	var kind: String = str(setting.get("kind", "float"))
	var v = _balance_setting_value(setting)
	match kind:
		"music_pct", "feedback_pct":
			return "%d%%" % int(v)
		"toggle_motion":
			return "On" if int(v) != 0 else "Off"
		"display_mode":
			return "Fullscreen" if int(v) != 0 else "Windowed"
		"int":
			return "%d" % int(v)
		"float":
			return "%.2f" % float(v)
		_:
			return str(v)

func _nudge_balance_setting(direction: int) -> void:
	_ensure_balance_settings_loaded()
	if _balance_settings.is_empty():
		return
	var setting: Dictionary = _balance_settings[_balance_setting_idx]
	var kind: String = str(setting.get("kind", "float"))
	var step: float = float(setting.get("step", 1.0))
	var lo = setting.get("min", 0.0)
	var hi = setting.get("max", 100.0)
	var current = _balance_setting_value(setting)
	var next
	match kind:
		"music_pct", "feedback_pct", "toggle_motion", "display_mode", "int":
			next = clampi(int(current) + direction * int(step), int(lo), int(hi))
		_:
			next = clampf(float(current) + direction * step, float(lo), float(hi))
	_balance_setting_set_value(setting, next)
	_refresh_body()

func _reset_balance_setting() -> void:
	_ensure_balance_settings_loaded()
	if _balance_settings.is_empty():
		return
	var setting: Dictionary = _balance_settings[_balance_setting_idx]
	_balance_setting_set_value(setting, setting.get("default", 0.0))
	_refresh_body()

func _refresh_balance_snapshot() -> void:
	var farm = InstrumentLocator.resolve_active_farm(self)
	if not farm:
		_balance_snapshot = {}
		_balance_action_keys = []
		_balance_biomes = []
		_balance_projection = {}
		return
	_balance_snapshot = BalanceService.get_snapshot(farm)
	var keys: Array[String] = []
	var costs: Dictionary = _balance_snapshot.get("action_costs", {})
	for k in costs.keys():
		keys.append(str(k))
	keys.sort()
	_balance_action_keys = keys
	if _balance_action_idx >= _balance_action_keys.size():
		_balance_action_idx = 0

	_balance_biomes = []
	if "grid" in farm and farm.grid and farm.grid.has_method("get_biome_names"):
		for n in farm.grid.get_biome_names():
			_balance_biomes.append(str(n))
		_balance_biomes.sort()
	if _balance_biome_idx >= _balance_biomes.size():
		_balance_biome_idx = 0
	_refresh_balance_projection()

func _refresh_balance_projection() -> void:
	_balance_projection = {}
	if _balance_biomes.is_empty():
		return
	var biome_name: String = _balance_biomes[_balance_biome_idx]
	var inst = InstrumentLocator.resolve_quantum_instrument(self)
	if not inst:
		return
	if inst.has_method("recommend_timescale"):
		_balance_projection = inst.recommend_timescale(biome_name, 8)
	if _balance_projection.is_empty() and inst.has_method("get_timescale_projection"):
		_balance_projection = inst.get_timescale_projection(biome_name, 8)

func _format_cost(cost: Dictionary) -> String:
	# "🍼−1" — the dev-inspector's "cost" row, same signed badge law as the
	# live bar (d1-03). Delegates to the one formatter authority (slop knot
	# #13) — this used to be a hand-synced copy of ChipResolverRegistry's.
	return preload("res://Core/UI/CostFormat.gd").format_cost(
		cost, {"sorted": true, "pair": "emoji_neg", "empty": "(none)"})

# =============================================================================
# TAB SWITCHING (mirrored into Surface.frame_id)
# =============================================================================

## TAB_ROW's own "name" field, lowercased, IS the id UIProgression's
## ESCAPE_TAB_LOCKED_UNTIL_ACT0_DONE table keys on — one source for the
## enum→string mapping, not a second parallel table.
func _tab_id(tab: int) -> String:
	for entry in TAB_ROW:
		if int(entry.get("tab", -1)) == tab:
			return str(entry.get("name", "")).to_lower()
	return ""


func _tab_active(tab: int) -> bool:
	return UIProgression.is_escape_tab_active(_tab_id(tab))


func _show_tab(tab: int) -> void:
	if not _tab_active(tab):
		UIProgression.redirect_locked()
		return
	if _current_tab == tab and frame_id == TAB_TO_FRAME.get(tab, frame_id):
		return
	_keep_peeking = false
	_run_peeking = false
	_beat_pick_level = 0
	_current_tab = tab
	var target_frame: String = TAB_TO_FRAME.get(tab, FRAME_RUN)
	if frame_id != target_frame:
		var prev := frame_id
		frame_id = target_frame
		frame_changed.emit(target_frame, prev)
		_emit_snapshot()
	_render_all()

func _on_frame_changed(new_frame_id: String, _prev_frame_id: String) -> void:
	var target_tab: int = FRAME_TO_TAB.get(new_frame_id, Tab.RUN)
	if _current_tab != target_tab:
		_current_tab = target_tab
		_render_all()

# =============================================================================
# QERF DISPATCH
# =============================================================================

func _on_action_q() -> void:
	if _pending_action != PendingAction.NONE:
		if _pending_action in [PendingAction.DEV_RESTART, PendingAction.SAVE_OVERWRITE, \
				PendingAction.LOAD_DISCARD, PendingAction.EMPTY_SAVE_REDIRECT, \
				PendingAction.NEW_DISCARD]:
			# Q is the game's most-mashed verb — it must never confirm a save
			# wipe, a slot overwrite, or a run discard. F is the one confirm
			# for those; Q backs out.
			_dismiss_confirm()
			return
		_confirm_save_and_act()
		return
	match _current_tab:
		Tab.RUN:     _request_confirm(PendingAction.QUIT)    # Q = screw out = quit
		Tab.KEEP:    _load_from_selected_slot()
		Tab.NEW:     _start_new_scenario()                    # Q = leave current run for a new one (arms NEW_DISCARD if live)
		Tab.BALANCE: _nudge_balance_setting(-1)              # Q = − value
		Tab.DEV:
			if _beat_pick_level > 0:
				_beat_pick_level = 0
				_refresh_body()
				_refresh_verb_chips()
			else:
				RefusalVoice.note("nothing on Q in Dev — G H J picks an action, R runs it")

func _on_action_e() -> void:
	if _pending_action != PendingAction.NONE:
		if _pending_action == PendingAction.RESTART:
			_confirm_act_only()  # RESTART's E = "restart anyway" (no save first)
		else:
			_dismiss_confirm()
		return
	match _current_tab:
		Tab.RUN:    _toggle_run_inspect()
		Tab.KEEP:
			if not _keep_peeking:    # E only opens; F flattens (grammar §E)
				_toggle_keep_peek()
		Tab.NEW:
			if not _new_peeking:
				_toggle_new_peek()
		Tab.BALANCE: _reset_balance_setting()  # E = reset selected tunable to default
		Tab.DEV:    _refresh_body()  # re-snapshot all live metrics

func _on_action_r() -> void:
	if _pending_action != PendingAction.NONE:
		# R = resume/retreat from confirm in all cases.
		# QQ = save&quit, QF = quit-without-saving; R is always "go back in".
		_dismiss_confirm()
		return
	match _current_tab:
		Tab.RUN:     _save_and_resume()                      # R = screw in = enter game
		Tab.KEEP:    _save_to_selected_slot()
		Tab.NEW:     RefusalVoice.note("nothing on R here — Q starts the selected scenario")
		Tab.BALANCE: _nudge_balance_setting(1)              # R = + value
		Tab.DEV:
			if _beat_pick_level > 0:
				_beat_pick_advance()
			else:
				_execute_dev_action(_dev_action_idx)

func _on_action_f() -> void:
	# QF chord: if we're in a quit-confirm, F = quit without saving.
	# DEV_RESTART / SAVE_OVERWRITE / LOAD_DISCARD / EMPTY_SAVE_REDIRECT /
	# NEW_DISCARD: F is the ONLY confirm (arm + deliberate F, same chord as
	# every other destructive-or-redirecting verb).
	if _pending_action in [PendingAction.QUIT, PendingAction.DEV_RESTART, \
			PendingAction.SAVE_OVERWRITE, PendingAction.LOAD_DISCARD, \
			PendingAction.EMPTY_SAVE_REDIRECT, PendingAction.NEW_DISCARD]:
		_confirm_act_only()
		return
	# Flatten: collapse whatever E opened. Only one panel can be open at a time.
	if _run_peeking:
		_toggle_run_inspect()
		return
	if _keep_peeking:
		_toggle_keep_peek()
		return
	if _new_peeking:
		_toggle_new_peek()
		return
	if _current_tab == Tab.DEV and _beat_pick_level > 0:
		_beat_pick_back()
		return
	# Run tab: F = universal continue. Resume if a game is live; otherwise
	# load the last-touched slot, or start the default scenario.
	if _current_tab == Tab.RUN:
		_continue_or_play()
		return
	# Otherwise: no-op. The chip shows "—". Sim is already paused; nothing to page.

# =============================================================================
# SELECTOR KEYS — TYUI (tabs) / GHJKL; (items)
# =============================================================================

func _on_unhandled_key(keycode: int, _event: InputEvent) -> bool:
	if _pending_action != PendingAction.NONE:
		return false

	# Tab jump — TYUI.
	if TAB_BY_KEYCODE.has(keycode):
		_show_tab(int(TAB_BY_KEYCODE[keycode]))
		return true

	# A/D = step INNER (pages within the active tab, e.g. Balance settings) —
	# _on_navigate already implements this per-tab but was never wired to a
	# keypress (same gap confirmed on ControlsOverlay's Arc tab, wave 3).
	if keycode == KEY_A:
		_on_navigate(Vector2i(-1, 0))
		return true
	if keycode == KEY_D:
		_on_navigate(Vector2i(1, 0))
		return true

	# Item selection within the active tab — GHJKL;.
	var slot := InputBindingRegistry.plot_index_for_keycode(keycode, ITEM_KEYS.size())
	if slot >= 0:
		_select_item_in_tab(slot)
		return true

	# Swallow any other homerow/top-row keys so gameplay doesn't leak under the modal.
	if _is_consumed_keyboard_row(keycode):
		return true
	return false

func _is_consumed_keyboard_row(keycode: int) -> bool:
	if InputBindingRegistry.plot_index_for_keycode(keycode, ITEM_KEYS.size()) >= 0:
		return true
	for kc in TAB_BY_KEYCODE.keys():
		if kc == keycode:
			return true
	return false

func _select_item_in_tab(slot: int) -> void:
	match _current_tab:
		Tab.KEEP:
			if slot < _keep_row_count() and _keep_slot != slot:
				_keep_slot = slot
				_refresh_body()
				_refresh_verb_chips()  # R blanks on read-only autosave rows
		Tab.NEW:
			if slot < SCENARIO_LIST.size() and _new_item != slot:
				_new_item = slot
				_refresh_body()
		Tab.BALANCE:
			_ensure_balance_settings_loaded()
			var page_size := ITEM_KEYS.size()
			var global_idx := _balance_setting_page * page_size + slot
			if global_idx < _balance_settings.size() and _balance_setting_idx != global_idx:
				_balance_setting_idx = global_idx
				_refresh_body()
		Tab.DEV:
			if _beat_pick_level > 0:
				_beat_pick_select(slot)
			elif slot < DEV_ACTIONS.size() and _dev_action_idx != slot:
				_dev_action_idx = slot
				_refresh_body()
		_:
			pass

func _on_navigate(direction: Vector2i) -> void:
	# Per KEYBOARD_GRAMMAR.md "Selection layer":
	#   W/S = step OUTER (tabs)
	#   A/D = step INNER (items within active tab)
	if _pending_action != PendingAction.NONE:
		return
	if direction.y != 0:
		# W/S cycles tabs, skipping any locked during Act 0 — a plain
		# wrapi() step would stall forever on the first locked tab (it keeps
		# recomputing the same target). Bounded by tab count so this always
		# terminates even if every tab were somehow locked.
		var n := TAB_ROW.size()
		var step := signi(direction.y)
		var candidate := _current_tab
		for _i in range(n):
			candidate = wrapi(candidate + step, 0, n)
			if _tab_active(candidate):
				_show_tab(candidate)
				return
		return
	if direction.x == 0:
		return
	var step: int = signi(direction.x)
	match _current_tab:
		Tab.KEEP:
			_keep_slot = wrapi(_keep_slot + step, 0, _keep_row_count())
			_refresh_body()
			_refresh_verb_chips()
		Tab.NEW:
			_new_item = wrapi(_new_item + step, 0, SCENARIO_LIST.size())
			_refresh_body()
		Tab.BALANCE:
			# A/D pages the settings list when there are more entries than
			# GHJKL; can show in one row.
			_ensure_balance_settings_loaded()
			var page_size: int = ITEM_KEYS.size()
			var max_page: int = max(0, int(float(_balance_settings.size() - 1) / float(page_size)))
			_balance_setting_page = clampi(_balance_setting_page + step, 0, max_page)
			_balance_setting_idx = clampi(_balance_setting_idx,
				_balance_setting_page * page_size,
				mini((_balance_setting_page + 1) * page_size, _balance_settings.size()) - 1)
			_refresh_body()
		Tab.DEV:
			if _beat_pick_level > 0:
				_beat_pick_page_step(step)
			else:
				_dev_action_idx = wrapi(_dev_action_idx + step, 0, DEV_ACTIONS.size())
				_refresh_body()
		_:
			pass

# =============================================================================
# CONFIRM MODAL
# =============================================================================

func _request_confirm(action: int) -> void:
	_pending_action = action
	if _confirm_title_label:
		_confirm_title_label.text = _confirm_title(action)
	_confirm_message.text = _confirm_body(action)
	_refresh_body()
	_confirm_group.visible = true
	_tab_row_box.visible = false
	_refresh_verb_chips()

func _confirm_title(action: int) -> String:
	match action:
		PendingAction.QUIT:            return "QUIT GAME?"
		PendingAction.RESTART:         return "RESTART?"
		PendingAction.DEV_RESTART:     return "FULL RESET?"
		PendingAction.SAVE_OVERWRITE:  return "OVERWRITE SAVE?"
		PendingAction.LOAD_DISCARD:    return "LOAD — DISCARD THIS RUN?"
		PendingAction.EMPTY_SAVE_REDIRECT: return "START THE DEMOS INSTEAD?"
		PendingAction.NEW_DISCARD:     return "NEW GAME — DISCARD THIS RUN?"
		_: return "CONFIRM?"

func _confirm_body(action: int) -> String:
	match action:
		PendingAction.QUIT:
			var summary := _session_summary_text()
			if summary == "":
				return "Unsaved progress will be lost."
			return summary + "\n\nUnsaved progress will be lost."
		PendingAction.RESTART:       return "Reloads the session checkpoint.\nProgress since then will be lost."
		PendingAction.DEV_RESTART:   return "Signature evolution will be cleared\nand a fresh game will begin."
		PendingAction.SAVE_OVERWRITE:
			var held := _selected_slot_summary()
			var stakes := "Slot %d holds: %s" % [_keep_slot + 1, held] if held != "" else "Slot %d is occupied." % (_keep_slot + 1)
			return stakes + "\nSaving replaces it."
		PendingAction.LOAD_DISCARD:
			var summary2 := _session_summary_text()
			var warn := "Loading replaces this run with the saved one."
			return warn if summary2 == "" else summary2 + "\n\n" + warn
		PendingAction.EMPTY_SAVE_REDIRECT:
			return "That save has nothing in it yet — probably a stray quit, " + \
				"not a run worth protecting.\n\nF starts The Demos fresh. Want that " + \
				"save back instead? Cancel, then Save tab (Y) loads any slot."
		PendingAction.NEW_DISCARD:
			var summary3 := _session_summary_text()
			var warn3 := "Starting %s replaces this run.\nUnsaved progress will be lost." % _selected_scenario_label()
			return warn3 if summary3 == "" else summary3 + "\n\n" + warn3
		_: return ""


## The peeked summary of the currently-selected KEEP slot ("" if empty/unpeekable).
func _selected_slot_summary() -> String:
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if gsm == null or not ("save_load" in gsm) or _keep_slot >= NUM_KEEP_SLOTS:
		return ""
	var peek: Dictionary = gsm.save_load.peek_save_slot(_keep_slot)
	if not bool(peek.get("exists", false)):
		return ""
	return str(peek.get("summary", peek.get("display_name", "a saved game")))


## One-line earned-this-session card shown in the quit confirm. Diffs live farm
## state against gsm.session_baseline (captured at session boot); returns ""
## when no baseline exists so the confirm falls back to the plain warning.
func _session_summary_text() -> String:
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if gsm == null or not (gsm.get("session_baseline") is Dictionary) or gsm.session_baseline.is_empty():
		return ""
	var farm = InstrumentLocator.resolve_active_farm(self)
	if farm == null:
		return ""
	var base: Dictionary = gsm.session_baseline
	var parts: Array = []

	var elapsed_min := int((Time.get_ticks_msec() - int(base.get("start_ms", 0))) / 60000.0)
	parts.append("⏱ <1 min" if elapsed_min < 1 else "⏱ %d min" % elapsed_min)

	var flags_before: Dictionary = base.get("flags", {})
	var beats := 0
	if "story_flags_fired" in farm and farm.story_flags_fired is Dictionary:
		for fid in farm.story_flags_fired.keys():
			if not flags_before.has(fid):
				beats += 1
	if beats > 0:
		parts.append("🚩 %d story beat%s" % [beats, "" if beats == 1 else "s"])

	var qm = InstrumentLocator.resolve_quest_manager(self, farm)
	if qm and "completed_quests" in qm and qm.completed_quests is Array:
		# The ledger persists across loads (save v6) — diff against the session
		# baseline so this line credits THIS session, not the whole save.
		var done: int = qm.completed_quests.size() - int(base.get("completed_quests", 0))
		if done > 0:
			parts.append("📜 %d contract%s" % [done, "" if done == 1 else "s"])

	var wallet_before: Dictionary = base.get("wallet", {})
	var economy = farm.get("economy")
	if economy != null and economy.get("emoji_credits") is Dictionary:
		var gains: Array = []
		for emoji in economy.emoji_credits.keys():
			var delta: float = float(economy.emoji_credits[emoji]) - float(wallet_before.get(emoji, 0))
			if delta >= 1.0:
				gains.append([delta, str(emoji)])
		gains.sort_custom(func(a, b): return a[0] > b[0])
		var top: Array = []
		for i in range(mini(3, gains.size())):
			top.append("%s+%d" % [gains[i][1], int(gains[i][0])])
		if not top.is_empty():
			parts.append(" ".join(top))

	return "This session: " + " · ".join(parts)

func _confirm_verb_labels() -> Dictionary:
	match _pending_action:
		PendingAction.QUIT:            return {"Q": "save & quit", "E": "cancel", "R": "resume", "F": "quit without saving"}
		PendingAction.RESTART:         return {"Q": "save & restart", "E": "restart anyway", "R": "cancel", "F": ""}
		PendingAction.DEV_RESTART:     return {"Q": "", "E": "", "R": "cancel", "F": "confirm reset"}
		PendingAction.SAVE_OVERWRITE:  return {"Q": "", "E": "cancel", "R": "cancel", "F": "overwrite slot"}
		PendingAction.LOAD_DISCARD:    return {"Q": "", "E": "cancel", "R": "cancel", "F": "load — discard run"}
		PendingAction.EMPTY_SAVE_REDIRECT: return {"Q": "cancel", "E": "cancel", "R": "cancel", "F": "start The Demos"}
		PendingAction.NEW_DISCARD:     return {"Q": "", "E": "cancel", "R": "cancel", "F": "new game — discard run"}
		_: return {"Q": "confirm", "E": "", "R": "cancel", "F": ""}

func _dismiss_confirm() -> void:
	_pending_action = PendingAction.NONE
	_confirm_group.visible = false
	_tab_row_box.visible = true
	_render_all()

func _confirm_save_and_act() -> void:
	var action := _pending_action
	match action:
		PendingAction.QUIT, PendingAction.RESTART:
			if not _autosave_before_action(action):
				return  # refusal already spoke; leave the confirm armed
			_execute_pending_action()
		PendingAction.DEV_RESTART:
			_execute_pending_action()
		_:
			_dismiss_confirm()

func _confirm_act_only() -> void:
	match _pending_action:
		PendingAction.QUIT, PendingAction.RESTART, PendingAction.DEV_RESTART, \
		PendingAction.SAVE_OVERWRITE, PendingAction.LOAD_DISCARD, \
		PendingAction.EMPTY_SAVE_REDIRECT, PendingAction.NEW_DISCARD:
			_execute_pending_action()
		_:
			_dismiss_confirm()

func _execute_pending_action() -> void:
	var action := _pending_action
	_pending_action = PendingAction.NONE
	match action:
		PendingAction.QUIT:
			deactivate()
			var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
			if gsm and "session_lifecycle" in gsm:
				gsm.session_lifecycle.request_application_quit()
		PendingAction.RESTART:
			deactivate()
			var gsm2 = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
			if gsm2 and "session_lifecycle" in gsm2:
				gsm2.session_lifecycle.request_restart()
		PendingAction.DEV_RESTART:
			deactivate()
			var gsm3 = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
			if gsm3 and "session_lifecycle" in gsm3:
				gsm3.session_lifecycle.request_fresh_restart(true)
		PendingAction.SAVE_OVERWRITE:
			_dismiss_confirm()
			_do_save_to_selected_slot()
		PendingAction.LOAD_DISCARD:
			_dismiss_confirm()
			_do_load_from_selected_slot()  # async; deactivates itself on success
		PendingAction.EMPTY_SAVE_REDIRECT:
			deactivate()
			var gsm4 = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
			if gsm4 and "session_lifecycle" in gsm4:
				gsm4.session_lifecycle.request_fresh_restart(false, DEFAULT_RUN_SCENARIO_ID)
		PendingAction.NEW_DISCARD:
			_dismiss_confirm()
			_do_start_new_scenario()

## Returns true when it is safe to go ahead with the quit/restart: either the
## run was written, or there was no run to write. Returns false ONLY when a real
## save was attempted and failed — quitting through a failed save would discard
## the session silently, which is the one outcome this button must never have.
func _autosave_before_action(action: int) -> bool:
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if not gsm or not ("save_load" in gsm) or not _has_loaded_game():
		return true
	var slot := _pick_auto_save_slot(gsm, action)
	if gsm.save_load.save_game(slot):
		return true
	RefusalVoice.refuse("Save", "slot %d could not be written — your run is still here" % (slot + 1))
	return false

## Both QUIT and RESTART autosave into the slot THIS RUN CAME FROM. One
## resolution, no per-action special case.
##
## The QUIT branch used to read `gsm.get("last_saved_slot")` — a property no
## GameStateManager has ever defined (it is `last_active_slot`). `get()` on a
## missing property returns null, so the guard fell through to -1 and QUIT
## always resolved to slot 0. A player who loaded slot 3, played, and chose
## "save & quit" had that run written over slot 1, destroying an unrelated save.
## `_action` is deliberately unused: QUIT and RESTART resolve identically now.
## The parameter stays so callers and the smoke test keep one call shape.
func _pick_auto_save_slot(gsm, _action: int) -> int:
	var touched := _get_last_touched_slot(gsm)
	if touched >= 0:
		return touched
	var checkpoint = gsm.get("session_load_slot") if gsm and gsm.get("session_load_slot") != null else -1
	if int(checkpoint) >= 0:
		return int(checkpoint)
	return 0

# =============================================================================
# ACTIONS PER TAB
# =============================================================================

func _on_resume_pressed() -> void:
	deactivate()
	resume_pressed.emit()

func _continue_or_play() -> void:
	# ZTF = continue. With a live game: close menu and resume.
	# Without one: load the T tab's "last touched" save, or start the default scenario.
	if _has_loaded_game():
		_on_resume_pressed()
		return
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if gsm == null:
		return
	var slot := _get_last_touched_slot(gsm)
	var info := _get_last_touched_info(gsm, slot) if slot >= 0 else {}
	if slot >= 0 and not info.is_empty() and "save_load" in gsm:
		if not _save_looks_meaningful(info):
			# The masher's own F must not silently drop them into a save with
			# ~nothing in it — offer the fresh Demos instead. A player who
			# specifically WANTS that slot back can still load it deliberately
			# from the Save tab (Y), which never runs this check.
			_request_confirm(PendingAction.EMPTY_SAVE_REDIRECT)
			return
		deactivate()
		await gsm.save_load.load_and_apply(slot)
		return
	if "session_lifecycle" in gsm:
		deactivate()
		gsm.session_lifecycle.request_fresh_restart(false, DEFAULT_RUN_SCENARIO_ID)

## A save with zero story flags fired (nothing has happened yet — Act 0's
## first_harvest fires within a minute of real play) or an incompatible format
## this version can't really read reads as a stray quit, not a run worth
## protecting. Not the session clock: it runs before anything has happened.
func _save_looks_meaningful(peek: Dictionary) -> bool:
	if not bool(peek.get("compatible", true)):
		return false
	return int(peek.get("flags_fired", 0)) > 0

func _save_and_resume() -> void:
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if gsm and _has_loaded_game() and "save_load" in gsm:
		var slot := _get_last_touched_slot(gsm)
		if slot < 0:
			slot = 0
		gsm.save_load.save_game(slot)
	_on_resume_pressed()

func _has_loaded_game() -> bool:
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	return bool(gsm and gsm.active_farm and gsm.current_state)

## R on KEEP — arm path. Empty slot saves immediately (no friction on the safe
## path); an occupied slot arms SAVE_OVERWRITE (overwriting destroys a save).
func _save_to_selected_slot() -> void:
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if not gsm or not ("save_load" in gsm):
		return
	if _keep_slot >= FIRST_STORY_ROW:
		RefusalVoice.note("story rows are written by the game — pick slot 1-%d to save" % NUM_KEEP_SLOTS)
		return
	if _keep_slot >= NUM_KEEP_SLOTS:
		RefusalVoice.note("autosave rows are written by the game — pick slot 1-%d to save" % NUM_KEEP_SLOTS)
		return
	var peek: Dictionary = gsm.save_load.peek_save_slot(_keep_slot)
	if bool(peek.get("exists", false)):
		_request_confirm(PendingAction.SAVE_OVERWRITE)
		return
	_do_save_to_selected_slot()

func _do_save_to_selected_slot() -> void:
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if not gsm or not ("save_load" in gsm):
		return
	# save_game() returns false on "no active game" and on a write failure.
	# Announcing "saved" regardless is the worst kind of lie a save button can
	# tell — the player closes the game believing the run is on disk.
	if not _has_loaded_game():
		RefusalVoice.refuse("Save", "there is no live run to save")
		return
	if not gsm.save_load.save_game(_keep_slot):
		RefusalVoice.refuse("Save", "slot %d could not be written" % (_keep_slot + 1))
		return
	_toast_shell("💾 saved to slot %d" % (_keep_slot + 1))
	_refresh_body()

## Q on KEEP — arm path. Validity refusals speak FIRST (empty row, incompatible
## save); a loadable slot arms LOAD_DISCARD — loading always discards the live
## run, which deserves one deliberate F.
func _load_from_selected_slot() -> void:
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if not gsm or not ("save_load" in gsm):
		return
	if _keep_slot >= FIRST_STORY_ROW:
		pass   # a story row is only there when its file is
	elif _keep_slot >= NUM_KEEP_SLOTS:
		if not SaveStore.auto_save_exists(_keep_slot - NUM_KEEP_SLOTS):
			RefusalVoice.note("this autosave slot is empty")
			return
	else:
		var peek: Dictionary = gsm.save_load.peek_save_slot(_keep_slot)
		if not bool(peek.get("exists", false)):
			RefusalVoice.note("slot %d is empty — R saves into it" % (_keep_slot + 1))
			return
		if not bool(peek.get("compatible", true)):
			RefusalVoice.refuse("Load", "slot %d holds a save from an incompatible version" % (_keep_slot + 1))
			return
	_request_confirm(PendingAction.LOAD_DISCARD)

func _do_load_from_selected_slot() -> void:
	# The menu closes only AFTER the load is known to succeed — a failed load
	# must leave the player where they were, with a spoken reason, not staring
	# at an unchanged game behind a closed menu.
	var gsm = (Engine.get_main_loop().root.get_node_or_null("/root/GameStateManager") if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	if not gsm or not ("save_load" in gsm):
		return
	var ok: bool
	if _keep_slot >= FIRST_STORY_ROW:
		var story_idx := _keep_slot - FIRST_STORY_ROW
		ok = story_idx < _story_rows.size() \
				and await gsm.save_load.load_and_apply_path(str(_story_rows[story_idx].path))
	elif _keep_slot >= NUM_KEEP_SLOTS:
		ok = await gsm.save_load.load_and_apply_path(SaveStore.get_auto_save_path(_keep_slot - NUM_KEEP_SLOTS))
	else:
		ok = await gsm.save_load.load_and_apply(_keep_slot)
	if ok:
		deactivate()
	else:
		RefusalVoice.refuse("Load", "the save could not be applied — this run is untouched")
		_refresh_body()

func _toast_shell(text: String) -> void:
	var ml = Engine.get_main_loop()
	if not (ml is SceneTree):
		return
	var shells: Array = (ml as SceneTree).get_nodes_in_group("player_shell")
	if not shells.is_empty() and shells[0].has_method("show_hint"):
		shells[0].show_hint(text, 2)

func _get_last_touched_slot(gsm) -> int:
	if not gsm:
		return -1
	if gsm.has_method("find_best_save_slot"):
		return int(gsm.find_best_save_slot())
	var last_active: int = int(gsm.get("last_active_slot")) if gsm.get("last_active_slot") != null else -1
	return int(last_active) if int(last_active) >= 0 else -1

func _get_last_touched_info(gsm, slot: int) -> Dictionary:
	if slot < 0 or not gsm or not ("save_load" in gsm):
		return {}
	var info = gsm.save_load.peek_save_slot(slot)
	if info and typeof(info) == TYPE_DICTIONARY and info.get("exists", false):
		return info
	return {}

func _format_clock(seconds: float) -> String:
	var total := int(max(0.0, seconds))
	var h := int(float(total) / 3600.0)
	var m := int(float(total % 3600) / 60.0)
	var s := total % 60
	if h > 0:
		return "%dh %02dm %02ds" % [h, m, s]
	return "%dm %02ds" % [m, s]

# =============================================================================
# ACTIVATION HOOKS
# =============================================================================

func _on_activated() -> void:
	super._on_activated()
	if _pending_action != PendingAction.NONE:
		_dismiss_confirm()
	_keep_peeking = false
	_run_peeking = false
	# Cursor stays where the user last left it; the last-saved slot is marked
	# with ★ in its detail line so the player can see it without us moving
	# focus under their hand.
	_current_tab = Tab.RUN
	frame_id = TAB_TO_FRAME.get(Tab.RUN, FRAME_RUN)
	_render_all()
	if is_inside_tree():
		call_deferred("_apply_pause", true)

func _on_deactivated() -> void:
	super._on_deactivated()
	if is_inside_tree():
		call_deferred("_apply_pause", false)

func _apply_pause(paused: bool) -> void:
	if not is_inside_tree():
		return
	if paused and get_tree().get_nodes_in_group("game_root").is_empty():
		return  # Don't freeze the scene tree at the title screen
	get_tree().paused = paused

func hide_menu() -> void:
	deactivate()

# =============================================================================
# SURFACE CONTRACT
# =============================================================================

func get_visible_data() -> Dictionary:
	var save_slots: Array = []
	for i in range(NUM_KEEP_SLOTS):
		save_slots.append({
			"slot_index": i,
			"selected": i == _keep_slot,
			"detail": _slot_detail_text(i),
		})
	var auto_slots: Array = []
	for i in range(SaveStore.NUM_AUTO_SLOTS):
		auto_slots.append({
			"auto_index": i,
			"selected": (NUM_KEEP_SLOTS + i) == _keep_slot,
			"detail": _auto_slot_detail_text(i),
		})
	_refresh_story_rows()
	var story_slots: Array = []
	for i in range(_story_rows.size()):
		story_slots.append({
			"story_index": i,
			"beat_id": str(_story_rows[i].beat_id),
			"selected": (FIRST_STORY_ROW + i) == _keep_slot,
			"detail": _story_row_text(_story_rows[i]),
		})
	return {
		"tab": _current_tab,
		"frame_label": frame_id,
		"save_slots": save_slots,
		"auto_slots": auto_slots,
		"story_slots": story_slots,
	}

func get_transitions() -> Array:
	return [
		{"surface_id": "farm", "reason": "resume to previous surface"},
	]
