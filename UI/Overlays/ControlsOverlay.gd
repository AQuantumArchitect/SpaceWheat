class_name ControlsOverlay
extends "res://UI/Core/Surface.gd"

## X — playthrough surface (X key).
## This run's identity, narrative, economy, and how-to-play. Where Z holds
## save/system/identity ("which truth"), X holds the *current* truth: who you
## are in this playthrough, what's happened, what to do.
##
## Keyboard grammar matches the rest of the game (and Z):
##   TYIO   = tabs (Self / Arc / Guide / Story), top row. Arc is the one page of
##           charges grouped by arc: what is on offer and what you hold (the
##           old Charge room is gone; U is only Commitments, on C)
##   GHJKL; = items within the active tab, same row as plot slots
##   [ / ]  = cycle tabs (surface frame cycle)
##   , / .  = cycle top-level menus
##   Q ←   = screw-out / retreat / withdraw (depth axis, never list nav)
##   R →   = screw-in / commit / advance / assign  (depth axis, never list nav)
##   E ↓   = pause + inspect / refresh / observe (snapshot)
##   F ↑   = flatten: collapses whatever E opened. No open panel → no-op.
##            F is never "back" and never navigation — those belong to ESC / [ ].
##   W/S    = navigate items within the active tab (page / cycle action)
##   1/2/3/4/5/6 = identity qubit on Self (biome plots, cap 6); Story 1/2/3 still picks expression icons.
##   Z/ESC  = close
##
## frame_ids = [self, arc, guide, story] — one per tab.

const PredicateGloss = preload("res://Core/Quests/PredicateGloss.gd")
const ChargeGlyph     = preload("res://Core/Story/ChargeGlyph.gd")
const ArcPage         = preload("res://Core/Story/ArcPage.gd")
const GlyphLine       = preload("res://UI/Widgets/GlyphLine.gd")
const GlyphPage       = preload("res://UI/Widgets/GlyphPage.gd")
const GlyphLanguage   = preload("res://Core/Story/GlyphLanguage.gd")
const ToolConfig      = preload("res://Core/GameState/ToolConfig.gd")
const UIProgression   = preload("res://UI/Core/UIProgression.gd")
const IntroVoice      = preload("res://Core/Story/IntroVoice.gd")

# =============================================================================
# TABS / FRAMES
# =============================================================================

enum Tab { SELF, STORY, ARC, GUIDE }

## X shares C's grammar (UI/Core/SurfaceRooms.gd): T identity, Y the arcs (what
## is on offer and what you hold, one page), I information (Guide). Story — the
## world's chatter — keeps O. The keys are the campaign keymap's
## (guide.keymap.surfaces.X); tests/test_surface_graph.py holds them equal.
const TAB_ROW := [
	{"key": SurfaceRooms.KEY_IDENTITY, "tab": Tab.SELF,   "name": SurfaceRooms.NAME_SELF,   "frame": "self"},
	{"key": SurfaceRooms.KEY_OFFERS,   "tab": Tab.ARC,    "name": SurfaceRooms.NAME_ARC,    "frame": "arc"},
	{"key": SurfaceRooms.KEY_INFO,     "tab": Tab.GUIDE,  "name": SurfaceRooms.NAME_GUIDE,  "frame": "guide"},
	{"key": SurfaceRooms.KEY_STORY,    "tab": Tab.STORY,  "name": SurfaceRooms.NAME_STORY,  "frame": "story"},
]

const TAB_BY_KEYCODE := {
	KEY_T: Tab.SELF,
	KEY_Y: Tab.ARC,
	KEY_I: Tab.GUIDE,
	KEY_O: Tab.STORY,
}

# Left-to-right slot keys (same convention as X).
# 7-slot item labels (G-; plus '); keycode→slot via _item_index_for_keycode
# (the shared ring for G-;, plus this overlay's own ' row).
const ITEM_KEYS := ["G", "H", "J", "K", "L", ";", "'"]

const FRAME_SELF    := "self"
const FRAME_STORY   := "story"
const FRAME_ARC     := "arc"
const FRAME_GUIDE   := "guide"

const TAB_TO_FRAME := {
	Tab.SELF:    FRAME_SELF,
	Tab.STORY:   FRAME_STORY,
	Tab.ARC:     FRAME_ARC,
	Tab.GUIDE:   FRAME_GUIDE,
}
const FRAME_TO_TAB := {
	FRAME_SELF:    Tab.SELF,
	FRAME_STORY:   Tab.STORY,
	FRAME_ARC:     Tab.ARC,
	FRAME_GUIDE:   Tab.GUIDE,
}

# Arc tab (Y) — one page of glyph lines grouped by arc: offers and held charges.
const MAX_VISIBLE_ITEMS := 6
const COLOR_ARC_FIRED := Color(0.5, 0.75, 0.55, 0.85)
const COLOR_ARC_UNFIRED := Color(0.85, 0.7, 0.4, 0.95)
const COLOR_ARC_HEADER := Color(0.7, 0.6, 0.85, 0.95)
## Narrative-lane row tint (What Survives / What Connects / What Fades / What Turns).
const LANE_COLORS := {
	"survives": Color(0.55, 0.8, 0.55, 0.95),
	"connects": Color(0.55, 0.7, 0.9, 0.95),
	"fades": Color(0.75, 0.68, 0.6, 0.95),
	"turns": Color(0.85, 0.7, 0.5, 0.95),
}

# Guide tab: 7 sections, GHJKL;' selects which. The Verbs section absorbs
# what used to live on Z's I tab — the 7-hat × QERF reference.
# Glossary (') is the final section; projects Core/Documentation/glossary/*.md live.
const GUIDE_ITEMS := [
	{"id": "loop",     "title": "Core Loop"},
	{"id": "tools",    "title": "Four Tools"},
	{"id": "biomes",   "title": "Biomes, Neighborhoods & Economy"},
	{"id": "try",      "title": "Things to Try"},
	{"id": "ref",      "title": "Quick Reference"},
	{"id": "verbs",    "title": "Verbs (per hat)"},
	{"id": "glossary", "title": "Glossary"},
]

# Featured strip: world-canon first (the story the physics tells), structure after.
const GLOSSARY_CANONICAL_TERMS := ["enclave", "measurement", "berry", "invariant", "bath", "fading", "knot", "bridge", "soul", "webway", "resonance", "biome", "faction", "icon"]

# =============================================================================
# COLORS
# =============================================================================
const COLOR_HEADER      := Color(0.55, 0.7, 0.85, 0.9)

# =============================================================================
# STATE
# =============================================================================

var _current_tab: int = Tab.SELF
var _guide_item: int = 0    # index into GUIDE_ITEMS
var _glossary_reg: GlossaryRegistry = null

# Story graph state (the new Story page — quantum narrative substrate)
var _story_focus_node: String = ""    # current ui_focus; "" = use density.argmax
var _story_edge_idx: int = 0          # cursor into focused node's outgoing edges (read-only context)
var _story_chatter_idx: int = 0       # GHJKL; cursor into visible chatter feed (the QERF target)
var _story_icon_idx: int = 0          # identity-qubit index (0..5); selected via 1–6
var _story_chatter_connected: bool = false
var _story_attractor_cache: Dictionary = {}  # biome_name → {emojis, gap, phrame}
# Story-tab rebuild is DEBOUNCED: chatter/trajectory/activity signals only mark
# dirty; _process rebuilds at most once per heartbeat. StoryEngine can emit 6+
# chatter events per tick — a synchronous _refresh_body() per event was the
# 17k-objects / 1-2 FPS freeze (positive feedback: low FPS → more events/frame).
# Same heartbeat law as QuestBoard.BOARD_HEARTBEAT_S, slower cadence: a story
# rebuild reshapes ~35 autowrapped paragraphs (~300ms) — at chatter cadence
# (1/s) that alone halves FPS. 2s latency on ambient chatter is imperceptible.
const STORY_HEARTBEAT_S := 2.0
var _story_body_dirty: bool = false   # full rebuild (trajectory advance — rare)
var _story_live_dirty: bool = false   # live sections only (chatter/activity)
var _story_heartbeat_accum: float = 0.0
# Story-tab section boxes (children of _body_box while the story tab is built).
# Live boxes hold the feeds; the static box holds the expensive autowrapped
# prose that must NOT be re-shaped on ambient chatter.
var _story_live_top: VBoxContainer = null
var _story_static_mid: VBoxContainer = null
var _story_live_bot: VBoxContainer = null
# Cap the rendered story log; older beats collapse into a muted count line
# (same pattern as the board's "… N more not shown").
const STORY_LOG_VISIBLE := 40
var _story_inspect_open: bool = false        # E toggles a chatter detail panel; F flattens it
const ATTRACTOR_CACHE_TTL: int = 60          # ~1 second at 60Hz physics

# Self tab icon picker state.
var _self_picker_slot: int = 0     # which identity-biome qubit is being dressed
var _self_picker_icon: int = 0     # cursor into known_icons (GHJKL; navigates)
var _self_picker_page: int = 0     # page of known_icons (6 per page)

# Arc tab state.
var _arc_selected_idx: int = 0        # GHJKL; cursor — ABSOLUTE row of the page (-1: nothing selected, after an act)
var _arc_inspect_open: bool = false   # a row picked on purpose / E: its detail unfolded; F flattens
var _arc_signal_connected: bool = false
var _arc_model: Dictionary = {}       # ArcPage.build: sections and charges, in page order
var _arc_page_node = null             # the GlyphPage on screen
var _arc_detail_box: VBoxContainer = null

# UI refs.
var _status_line: Label = null
var _tab_row_box: HBoxContainer = null
var _tab_labels: Dictionary = {}  # key str → Label
var _body_box: VBoxContainer = null
var _close_hint: Label = null

func _init() -> void:
	name = "ControlsOverlay"
	overlay_name = "controls"
	overlay_icon = ""
	overlay_tier = 11
	panel_title = "Playthrough"
	panel_title_size = 22
	panel_size_mode = PanelSizeMode.LARGE
	panel_border_color = Color(0.5, 0.5, 0.3, 0.8)
	navigation_mode = NavigationMode.NONE
	use_scroll_container = true
	content_spacing = 8
	surface_id = "X"
	frame_ids = [FRAME_SELF, FRAME_ARC, FRAME_GUIDE, FRAME_STORY]
	frame_id = TAB_TO_FRAME.get(_current_tab, FRAME_SELF)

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

	_close_hint = Label.new()
	var tab_keys: PackedStringArray = []
	for entry in TAB_ROW:
		tab_keys.append(str(entry.get("key", "")))
	_close_hint.text = "tabs and rows are tappable   ·   ESC close   ·   %s tabs   ·   G H J K L ; ' items" % " ".join(tab_keys)
	_close_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_close_hint.add_theme_font_size_override("font_size", 11)
	_close_hint.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	container.add_child(_close_hint)

	_render_all()


# The overlay is BUILT once at boot, before the quest manager exists —
# the arc badge's locator walk finds nothing then. Refresh on every
# activation, or the badge is invisible exactly where it matters most:
# the first open.
func _on_activated() -> void:
	# Reopening a menu shows the state as it is NOW: a beat that turned ready
	# while the menu was shut must read ready, with its Claim chip live.
	_render_all()

## The Demos (Self tab) lists the biome's icons; the other tabs do not.
func _on_biome_icons_changed(_biome_name: String) -> void:
	if _current_tab == Tab.SELF:
		_refresh_body()


func _build_tab_row(container: Control) -> void:
	_tab_row_box = HBoxContainer.new()
	_tab_row_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_tab_row_box.add_theme_constant_override("separation", 18)
	container.add_child(_tab_row_box)
	_tab_labels.clear()
	for entry in TAB_ROW:
		var lbl := Label.new()
		lbl.name = "XTab_%s" % str(entry.get("key", ""))
		lbl.add_theme_font_size_override("font_size", 15)
		ClickWire.attach(lbl, _show_tab.bind(int(entry.get("tab", 0))))
		_tab_row_box.add_child(lbl)
		_tab_labels[str(entry.get("key", ""))] = lbl
		ObjectiveTargets.register(str(entry.get("key", "")), lbl)

# =============================================================================
# RENDER
# =============================================================================

func _render_all() -> void:
	_refresh_status_line()
	_refresh_tab_row()
	_refresh_body()
	_declare_tab_actions()


## Chip honesty (fleet playtest: "[R] - but R actually works"): declare the
## verbs each tab really handles so the action bar names them; keys with no
## declared label are gated to no-ops by OverlayBase.
func _declare_tab_actions() -> void:
	var infos: Dictionary = {}
	match _current_tab:
		Tab.STORY:
			infos = {
				"Q": {"label": "Harmonize"},
				"E": {"label": "Inspect"},
				"R": {"label": "Express"},
				"F": {"label": "▶ Play"},
			}
		Tab.ARC:
			# Row-kind honesty: Q (dismiss) and R (accept, claim) only act on the rows
			# they mean — a held charge took the keypress and silently refused while
			# the chips promised Accept/Dismiss for the whole tab.
			# Blank labels here make OverlayBase render "—" chips AND speak
			# ("nothing on R here") on both keyboard and chip-tap paths.
			# Re-declared on every selection/page change.
			var arc_kind := _selected_arc_kind()
			if arc_kind == "offered":
				infos = {
					"Q": {"label": "Dismiss"},
					"E": {"label": "Flatten" if _arc_inspect_open else "Inspect"},
					"R": {"label": "Accept"},
				}
			elif arc_kind == "ready":
				infos = {
					"E": {"label": "Flatten" if _arc_inspect_open else "Inspect"},
					"R": {"label": "Claim"},
				}
			else:
				infos = {
					"E": {"label": "Flatten" if _arc_inspect_open else "Inspect"},
				}
			if _arc_inspect_open:
				infos["F"] = {"label": "Flatten"}
		Tab.SELF:
			infos = {
				"R": {"label": "Assign"},
			}
		_:
			infos = {}
	push_action_infos(infos)

func _refresh_status_line() -> void:
	if not _status_line:
		return
	match _current_tab:
		Tab.SELF:
			_status_line.text = "this run · who you are"
		Tab.STORY:
			_status_line.text = "this run · what has been said"
		Tab.ARC:
			_status_line.text = "this run · open doors and what you hold"
		Tab.GUIDE:
			_status_line.text = "this run · how to play"
		_:
			_status_line.text = "this run"

func _refresh_tab_row() -> void:
	if _tab_labels.is_empty():
		return
	# Pending arc offers badge the Arc tab. The ACTIVITY line sends players
	# to X, but both blind round-2 testers stalled there — the last hop to
	# [I] needs its own glow (anti-gating: the door must LOOK like a door).
	var arc_waiting := 0
	var qm = _arc_quest_manager()
	if qm != null and "story_offers" in qm and qm.story_offers is Dictionary:
		arc_waiting = qm.story_offers.size()
	for entry in TAB_ROW:
		var key_str := str(entry.get("key", ""))
		var tab_enum = int(entry.get("tab", Tab.SELF))
		var name_str := str(entry.get("name", ""))
		if tab_enum == Tab.ARC and arc_waiting > 0:
			name_str = "%s 📜%d" % [name_str, arc_waiting]
		if tab_enum == Tab.ARC:
			var ready_n := _arc_ready_count()
			if ready_n > 0:
				name_str = "%s ✓%d" % [name_str, ready_n]
		var lbl: Label = _tab_labels.get(key_str, null)
		if lbl == null:
			continue
		if tab_enum == _current_tab:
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
	match _current_tab:
		Tab.SELF:    _build_self_body()
		Tab.STORY:   _build_story_body()
		Tab.ARC:     _build_arc_page()
		Tab.GUIDE:   _build_guide_body()

# =============================================================================
# BODY: SELF — the mirror. 12-axis alignment strip + faction standings.
# =============================================================================

## The Self tab is the book's default landing page — opening the 📖 icon
## always lands here, unlike the ambient ActFilament HUD portal (top-right,
## outside this panel) which taps straight to Arc. A player who opens the
## book directly instead of the portal got no cue Arc was even where the
## story lives (playtest 2026-08-17: "opens to a page about self, no
## indication to go to Arc"). Same UIProgression authority as the portal —
## one objective source, two doors, both now name the destination.
func _build_self_next_pointer() -> void:
	# Navigation cue only — do not reprint the live ask (that's the banner).
	var row := Label.new()
	row.text = "open doors, and what you hold, are on %s [%s]  ·  tap" % [
			SurfaceRooms.NAME_ARC, SurfaceRooms.KEY_OFFERS]
	row.add_theme_font_size_override("font_size", 13)
	row.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	ClickWire.attach(row, _show_tab.bind(Tab.ARC))
	_body_box.add_child(row)
	_body_box.add_child(_make_spacer(6))

func _build_self_body() -> void:
	var farm = InstrumentLocator.resolve_active_farm(self)

	_build_self_next_pointer()

	# The Demos - the player neighborhood rendered as icons + marginal bars.
	# This self view does not advance the neighborhood's live state here, so
	# these only move when quest rewards or consume_grants explicitly write to
	# them. Stillness is the point.
	_build_our_faction_view(farm)

	_body_box.add_child(_make_spacer(8))
	_build_felt_weather(farm)
	_body_box.add_child(_make_muted_label("E for the numbers", 13))
	_body_box.add_child(_make_spacer(8))
	_build_icon_picker(farm)
	_body_box.add_child(_make_spacer(8))
	_build_lexicon_section(farm)


## One felt line + nearest faction. Spreadsheet (12-axis, 6-channel, overlap)
## lives behind E — `_self_inspect_text`.
func _build_felt_weather(farm) -> void:
	_body_box.add_child(_make_section_header("standing"))
	if farm == null or not "faction_standings" in farm:
		_body_box.add_child(_make_muted_label("No one has taken your measure yet", 14))
		return
	var standings: Dictionary = farm.faction_standings
	var spot: String = _top_other_faction_by_magnitude(standings)
	if spot == "":
		_body_box.add_child(_make_muted_label("No one has taken your measure yet", 14))
		return
	var s = standings[spot]
	var sc: float = s.scalar() if (s != null and s.has_method("scalar")) else 0.0
	var channel := _dominant_standing_channel(s)
	var line := Label.new()
	line.text = IntroVoice.felt_standing_snapshot(spot, channel, sc)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_theme_font_size_override("font_size", 14)
	line.add_theme_color_override("font_color", UIStyleFactory.COLOR_VALUE)
	_body_box.add_child(line)
	var pinned: String = farm.get_pinned_faction_name() if farm.has_method("get_pinned_faction_name") else ""
	if pinned != "":
		_body_box.add_child(_make_muted_label("you are %s" % FactionRegistry.display_name(pinned), 13))
	_add_standing_ledger(farm, standings)


## Faction standings as ledger lines on the same page type as the Arc tab: one line per
## faction that has taken your measure, the strongest six.
func _add_standing_ledger(farm, standings: Dictionary) -> void:
	# sig = SIGNATURE progress: the faction's set of ICONS (2-emoji axes), NOT its cloud
	# (atoms): cloud-recognition diverged for 7/99 factions. Incorporation lives in
	# farm.known_icons; pair identity goes through IconRegistry's VS16-normalized keys.
	# The autoload is resolved by node path, not bare identifier (a bare IconRegistry
	# fails script compile under the `-s` headless harness).
	var known_icons: Array = farm.known_icons if farm != null and "known_icons" in farm else []
	var icon_registry = (Engine.get_main_loop().root.get_node_or_null("/root/IconRegistry")
		if Engine.get_main_loop() and Engine.get_main_loop().root else null)
	var incorporated: Dictionary = (icon_registry.discovered_set_from_icons(known_icons)
		if icon_registry != null else {})
	var rows: Array = []
	for fname in standings.keys():
		var s = standings[fname]
		if s == null or str(fname) == "The Demos":
			continue
		var mag := 0.0
		for ch in ["trust", "access", "legitimacy", "attention", "entanglement", "debt"]:
			if ch in s:
				mag += absf(float(s.get(ch)))
		if mag < 0.0001:
			continue
		var sig_icons: Array = (icon_registry.get_icons_for_faction(str(fname))
			if icon_registry != null else [])
		var sig_known := 0
		for rec in sig_icons:
			if rec is Dictionary and icon_registry.is_icon_discovered(
					str(rec.get("pole_0", "")), str(rec.get("pole_1", "")), incorporated):
				sig_known += 1
		rows.append({"name": str(fname), "mag": mag, "s": s, "sig_known": sig_known, "sig_total": sig_icons.size()})
	if rows.is_empty():
		return
	rows.sort_custom(func(a, b): return float(a["mag"]) > float(b["mag"]))
	var lines: Array = []
	for r in rows.slice(0, MAX_VISIBLE_ITEMS):
		lines.append(ChargeGlyph.standing_line(str(r["name"]), r["s"], int(r["sig_known"]), int(r["sig_total"])))
	var pg = GlyphPage.new()
	pg.name = "StandingLedger"
	pg.packed = true
	pg.set_sections([{"header": "", "note": "", "indent": 0, "lines": lines}])
	_body_box.add_child(pg)


func _dominant_standing_channel(s) -> String:
	if s == null:
		return ""
	var best_name := ""
	var best_mag := 0.0
	for ch in ["trust", "debt", "attention", "access", "legitimacy", "entanglement"]:
		if not ch in s:
			continue
		var mag := absf(float(s.get(ch)))
		if mag > best_mag:
			best_mag = mag
			best_name = ch
	return best_name


## Alignment panel — read-only. Renders the pinned faction (who you ARE, set
## by the scenario) and every other faction ranked by overlap with your
## alignment state. Attach/detach verbs are future work (tracked in
## docs/history/2026-07-05_DEADWOOD.md era notes); until they land this panel shows
## only what is true.
func _render_faction_attachment_panel(farm) -> void:
	_body_box.add_child(_make_section_header("alignment — who you stand nearest"))
	if farm == null or not "player_alignment" in farm or farm.player_alignment == null:
		_body_box.add_child(_make_muted_label("(no player alignment in this run)", 11))
		return
	var pinned_name: String = farm.get_pinned_faction_name() if farm.has_method("get_pinned_faction_name") else ""
	var registry = null
	if "faction_density" in farm and farm.faction_density != null \
			and farm.faction_density.has_method("get_registry"):
		registry = farm.faction_density.get_registry()
	if registry == null or not registry.has_method("get_all"):
		_body_box.add_child(_make_muted_label("(faction registry not loaded)", 11))
		return
	var player_ag = farm.player_alignment
	var rows: Array = []
	for f in registry.get_all():
		if f == null or not "name" in f or f.alignment == null:
			continue
		var fname: String = str(f.name)
		var ov: float = float(player_ag.overlap(f.alignment))
		rows.append({"name": fname, "overlap": ov, "is_pinned": fname == pinned_name})
	rows.sort_custom(func(a, b):
		if bool(a.is_pinned) != bool(b.is_pinned):
			return bool(a.is_pinned)
		return float(a.overlap) > float(b.overlap))
	for row in rows:
		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		var tag := Label.new()
		tag.text = "[pinned]" if bool(row.is_pinned) else "        "
		tag.add_theme_font_size_override("font_size", 10)
		tag.add_theme_color_override("font_color", UIStyleFactory.COLOR_VERB_ACTIVE if bool(row.is_pinned) else UIStyleFactory.COLOR_MUTED)
		tag.custom_minimum_size = Vector2(56, 0)
		hbox.add_child(tag)
		var name_lbl := Label.new()
		name_lbl.text = FactionRegistry.display_name(String(row.name))
		name_lbl.add_theme_font_size_override("font_size", 12)
		name_lbl.custom_minimum_size = Vector2(140, 0)
		hbox.add_child(name_lbl)
		var ov_lbl := Label.new()
		ov_lbl.text = "overlap %.2f" % float(row.overlap)
		ov_lbl.add_theme_font_size_override("font_size", 11)
		ov_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
		ov_lbl.custom_minimum_size = Vector2(80, 0)
		hbox.add_child(ov_lbl)
		_body_box.add_child(hbox)

## Returns the faction with the highest |scalar| standing, excluding "The Demos".
## Empty string when no eligible faction exists.
func _top_other_faction_by_magnitude(standings: Dictionary) -> String:
	var best_name: String = ""
	var best_mag: float = 0.0
	for fname in standings.keys():
		if str(fname) == "The Demos":
			continue
		var s = standings[fname]
		if s == null or not s.has_method("scalar"):
			continue
		var mag: float = absf(float(s.scalar()))
		if mag > best_mag:
			best_mag = mag
			best_name = str(fname)
	return best_name

func _build_lexicon_section(farm) -> void:
	_body_box.add_child(_make_section_header("lexicon"))
	if farm == null:
		_body_box.add_child(_make_muted_label("no named icons discovered yet — complete quests to learn faction vocabulary", 11))
		return

	var lex = null
	if farm.has_method("_ensure_icon_atlas"):
		lex = farm._ensure_icon_atlas()
	elif "icon_atlas" in farm and farm.icon_atlas != null:
		lex = farm.icon_atlas

	if lex == null:
		_body_box.add_child(_make_muted_label("(lexicon not available)", 11))
		return

	var known_icons: Array = farm.known_icons if "known_icons" in farm else []
	var discovered: Dictionary = load("res://Core/Factions/IconRegistry.gd").discovered_set_from_icons(known_icons)
	var known_records: Array = lex.filter_discovered_records(discovered)

	if known_records.is_empty():
		_body_box.add_child(_make_muted_label(
			"no named icons discovered yet — complete quests to learn faction vocabulary", 11,
		))
		return

	_body_box.add_child(_make_muted_label("%d named icons known" % known_records.size(), 11))

	for rec in known_records:
		var p0 := str(rec.get("pole_0", "?"))
		var p1 := str(rec.get("pole_1", "?"))
		var icon_name := str(rec.get("name", ""))
		var factions: Array = lex.get_factions_for_pair(p0, p1)
		var label_text := "%s↔%s  %s" % [p0, p1, icon_name]
		if not factions.is_empty():
			label_text += "  · %s" % ", ".join(factions.map(func(n): return FactionRegistry.display_name(str(n))))
		var row := Label.new()
		row.text = label_text
		row.add_theme_font_size_override("font_size", 11)
		row.add_theme_color_override("font_color", UIStyleFactory.COLOR_VALUE)
		_body_box.add_child(row)

## Self tab — known-icon pool. Identity qubits live in `_build_our_faction_view`
## (GHJKL; matching the home biome, up to 6). This list is the words you can
## assign onto a selected qubit. No leftover [1][2][3] clone row.
##
##   tap a demos qubit — pick which identity qubit to dress
##   GHJKL;             — cursor through visible known_icons (page of 6)
##   A/D                — page
##   R                  — assign cursor's icon onto the selected qubit
func _build_icon_picker(farm) -> void:
	_body_box.add_child(_make_section_header("icons · words you know"))
	if farm == null or not farm.has_method("get_known_icons"):
		_body_box.add_child(_make_muted_label("incorporate icons to grow the demos", 11))
		return
	var icons: Array = farm.get_known_icons()
	if icons.is_empty():
		_body_box.add_child(_make_muted_label("(no known icons yet — incorporate icons via the Icon hat)", 11))
		return

	var page_size := ITEM_KEYS.size()  # 6
	var max_page: int = max(0, int(float(icons.size() - 1) / float(page_size)))
	_self_picker_page = clampi(_self_picker_page, 0, max_page)
	var start := _self_picker_page * page_size
	var end := mini(start + page_size, icons.size())
	_self_picker_icon = clampi(_self_picker_icon, start, end - 1)

	var pair_row := HBoxContainer.new()
	pair_row.add_theme_constant_override("separation", 10)
	for i in range(start, end):
		var icon: Dictionary = icons[i]
		var key_str: String = ITEM_KEYS[i - start]
		var icon_str := "%s%s" % [str(icon.get("north", "·")), str(icon.get("south", "·"))]
		var sel := (i == _self_picker_icon)
		var lbl := Label.new()
		lbl.text = "[%s] %s" % [key_str, icon_str]
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color",
			UIStyleFactory.COLOR_TAB_ACTIVE if sel else UIStyleFactory.COLOR_ITEM_IDLE)
		lbl.mouse_filter = Control.MOUSE_FILTER_STOP
		lbl.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		ClickWire.attach(lbl, _pick_known_icon.bind(i))
		pair_row.add_child(lbl)
	_body_box.add_child(pair_row)

	var hint := Label.new()
	hint.text = "page %d/%d   ·   tap a demos qubit   ·   GHJKL; pick a word   ·   R assign" % [_self_picker_page + 1, max_page + 1]
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	_body_box.add_child(hint)
	if max_page > 0:
		_body_box.add_child(_make_nav_pager("page %d/%d" % [_self_picker_page + 1, max_page + 1]))


func _pick_known_icon(idx: int) -> void:
	_self_picker_icon = idx
	_refresh_body()

func _build_our_faction_view(farm) -> void:
	_body_box.add_child(_make_section_header("the demos"))
	var biome_name: String = farm.world_tree.root_name() if farm != null and farm.get("world_tree") != null else ""
	var biome = null
	if farm and farm.grid and farm.grid.has_method("get_biome"):
		biome = farm.grid.get_biome(biome_name)
	# QC may be null on first open (farm still settling); degrade gracefully.
	var qc = null
	if biome != null and biome.get("quantum_computer") != null:
		qc = biome.quantum_computer
	if farm != null and farm.has_method("normalize_active_icon_slots"):
		farm.normalize_active_icon_slots()
	var n: int = farm.identity_slot_count() if (farm != null and farm.has_method("identity_slot_count")) else 1
	n = mini(n, ITEM_KEYS.size())
	_self_picker_slot = clampi(_self_picker_slot, 0, maxi(n - 1, 0))
	var known: Array = farm.get_known_icons() if (farm != null and farm.has_method("get_known_icons")) else []
	var slots: Array = farm.active_icon_slots if (farm != null and "active_icon_slots" in farm) else []
	var emojis: Array = biome.emojis if (biome != null and "emojis" in biome and biome.emojis is Array) else []
	for q in range(n):
		var slot_idx: int = int(slots[q]) if q < slots.size() else -1
		var p0: String = str(emojis[q]) if q < emojis.size() else "·"
		var p1 := "—"
		var binding_name := "empty"
		if slot_idx >= 0 and slot_idx < known.size() and known[slot_idx] is Dictionary:
			var icon: Dictionary = known[slot_idx]
			p0 = str(icon.get("north", p0))
			p1 = str(icon.get("south", "·"))
			binding_name = str(icon.get("name", ""))
		var m0: float = 0.5
		if qc != null and qc.has_method("get_marginal") and qc.has_method("get_qubit_count"):
			if q < int(qc.get_qubit_count()):
				m0 = float(qc.get_marginal(q, 0))
		elif qc != null and qc.has_method("get_marginal"):
			m0 = float(qc.get_marginal(q, 0))
		var bias: float = clampf(1.0 - m0, 0.0, 1.0)
		var sel := (q == _self_picker_slot)
		var row := HBoxContainer.new()
		row.name = "IdentityQubit_%d" % q
		row.add_theme_constant_override("separation", 6)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		ClickWire.attach(row, _select_identity_qubit.bind(q))
		var name_lbl := Label.new()
		name_lbl.text = "%s %s" % [p0, binding_name]
		name_lbl.add_theme_font_size_override("font_size", 13)
		name_lbl.add_theme_color_override("font_color",
			UIStyleFactory.COLOR_TAB_ACTIVE if sel else UIStyleFactory.COLOR_MUTED)
		name_lbl.custom_minimum_size = Vector2(120, 0)
		row.add_child(name_lbl)
		var bar_lbl := Label.new()
		var filled := int(round(bias * 8.0))
		bar_lbl.text = "█".repeat(filled) + "░".repeat(8 - filled)
		bar_lbl.add_theme_font_size_override("font_size", 11)
		bar_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_VALUE)
		row.add_child(bar_lbl)
		var pole_lbl := Label.new()
		pole_lbl.text = p1
		pole_lbl.add_theme_font_size_override("font_size", 13)
		pole_lbl.add_theme_color_override("font_color",
			UIStyleFactory.COLOR_TAB_ACTIVE if sel else UIStyleFactory.COLOR_MUTED)
		row.add_child(pole_lbl)
		_body_box.add_child(row)

	_render_faction_card(farm, "The Demos")


func _select_identity_qubit(idx: int) -> void:
	_self_picker_slot = idx
	_refresh_body()

## Render a faction's nature card: signature, affinity, biomes-of-presence,
## alignment couplings, standing. Reusable for player or NPC inspection.
func _render_faction_card(farm, faction_name: String) -> void:
	var card: Dictionary = FactionCard.gather(faction_name, farm)
	if not bool(card.get("present", false)):
		return

	var cloud: Array = card.get("cloud", [])
	if not cloud.is_empty():
		_body_box.add_child(_make_spacer(4))
		var cloud_lbl := Label.new()
		cloud_lbl.text = "cloud  " + " ".join(cloud)
		cloud_lbl.add_theme_font_size_override("font_size", 11)
		cloud_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
		_body_box.add_child(cloud_lbl)

	var affinity: Array = card.get("affinity", [])
	if not affinity.is_empty():
		var parts: Array = []
		for entry in affinity:
			parts.append("%s %.2f" % [str(entry.get("emoji", "")), float(entry.get("value", 0.0))])
		var aff_lbl := Label.new()
		aff_lbl.text = "affinity  " + " · ".join(parts)
		aff_lbl.add_theme_font_size_override("font_size", 11)
		aff_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_VALUE)
		_body_box.add_child(aff_lbl)

	var biomes: Array = card.get("biomes_of_presence", [])
	if not biomes.is_empty():
		var bio_lbl := Label.new()
		bio_lbl.text = "expressed in  " + ", ".join(biomes)
		bio_lbl.add_theme_font_size_override("font_size", 11)
		bio_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
		_body_box.add_child(bio_lbl)

	var alignment: Array = card.get("alignment_top", [])
	if not alignment.is_empty():
		for entry in alignment:
			var w: float = float(entry.get("weight", 0.0))
			var sign_val := "+" if w >= 0.0 else "−"
			var ali_lbl := Label.new()
			ali_lbl.text = "  %s → %s   %s%.2f" % [
				str(entry.get("from", "")), str(entry.get("to", "")),
				sign_val, absf(w),
			]
			ali_lbl.add_theme_font_size_override("font_size", 11)
			ali_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
			_body_box.add_child(ali_lbl)

	var standing: float = float(card.get("standing", 0.0))
	if absf(standing) > 0.0001:
		var st_lbl := Label.new()
		st_lbl.text = "standing  %+.2f" % standing
		st_lbl.add_theme_font_size_override("font_size", 11)
		st_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_VALUE)
		_body_box.add_child(st_lbl)

# =============================================================================
# BODY: STORY — narrative log section.
# =============================================================================

## Render per-active-biome berry consumption (count + accumulated phase).
## Berry phase gates forest_evolving → forest_communion story flags.
func _render_berry_phase_section(farm, parent: Control) -> void:
	if farm == null or not "grid" in farm or farm.grid == null:
		return
	if not farm.grid.has_method("get_all_biomes"):
		return
	var biomes: Dictionary = farm.grid.get_all_biomes()
	var rows: Array = []
	for biome_name in biomes.keys():
		var biome = biomes[biome_name]
		if biome == null:
			continue
		var qc = biome.quantum_computer if "quantum_computer" in biome else null
		if qc == null:
			continue
		var berry = qc.berry_register if "berry_register" in qc else null
		if berry == null:
			continue
		var c: int = berry.get_consumed_count() if berry.has_method("get_consumed_count") else 0
		var p: float = berry.get_consumed_phase() if berry.has_method("get_consumed_phase") else 0.0
		if c == 0 and absf(p) < 0.01:
			continue
		rows.append({"biome": str(biome_name), "count": c, "phase": p})
	if rows.is_empty():
		return
	parent.add_child(_make_section_header("berry phase"))
	for row in rows:
		var lbl := Label.new()
		# Phase target reference: 4π ≈ 12.566 (full sphere). Show progress against that.
		var ratio: float = float(row.phase) / TAU / 2.0  # phase / (4π)
		lbl.text = "%s · %d consumed · phase %.2f rad (%.0f%% of 4π)" % [
			str(row.biome), int(row.count), float(row.phase), ratio * 100.0
		]
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_VALUE)
		parent.add_child(lbl)
	parent.add_child(_make_spacer(8))

func _build_story_body() -> void:
	_ensure_story_chatter_wired()
	var engine = _story_engine()
	if engine == null or engine.graph == null:
		_body_box.add_child(_make_muted_label("Story substrate not ready.", 12))
		return

	# Resolve focused node: explicit ui_focus override OR density argmax.
	var focus_id: String = _story_focus_node if _story_focus_node != "" else engine.default_ui_focus()
	if focus_id == "" or not engine.graph.nodes.has(focus_id):
		_body_box.add_child(_make_muted_label("No nodes in graph.", 12))
		return
	var focus_node = engine.graph.nodes[focus_id]
	var outgoing: Array = engine.graph.get_outgoing_edges(focus_id)
	if outgoing.size() > 0:
		_story_edge_idx = clampi(_story_edge_idx, 0, outgoing.size() - 1)
	else:
		_story_edge_idx = 0

	# Three section boxes, same visual order as before. The static middle
	# holds the expensive prose (autowrapped story-log/beat paragraphs shape
	# at ~15ms EACH on add_child); the live top/bottom hold the feeds ambient
	# chatter refreshes. The debounce refills ONLY the live boxes, so chatter
	# never re-shapes the whole tab — full rebuilds stay on tab switches,
	# keypresses, and trajectory advances (story-flag fires, rare).
	_story_live_top = VBoxContainer.new()
	_story_live_top.add_theme_constant_override("separation", 4)
	_body_box.add_child(_story_live_top)
	_story_static_mid = VBoxContainer.new()
	_story_static_mid.add_theme_constant_override("separation", 4)
	_body_box.add_child(_story_static_mid)
	_story_live_bot = VBoxContainer.new()
	_story_live_bot.add_theme_constant_override("separation", 4)
	_body_box.add_child(_story_live_bot)
	_fill_story_live_top()
	_fill_story_static_mid(engine, focus_id, focus_node, outgoing)
	_fill_story_live_bot(engine)

## Live top section: chapter + lens. Activity lives on the toast ring.
func _fill_story_live_top() -> void:
	var box := _story_live_top
	var chapter := Label.new()
	chapter.text = IntroVoice.chapter_line()
	chapter.add_theme_font_size_override("font_size", 13)
	chapter.add_theme_color_override("font_color", Color(0.78, 0.72, 0.45, 0.95))
	box.add_child(chapter)
	var lens: Dictionary = IntroVoice.lens_beat()
	var lens_title := str(lens.get("title", "")).strip_edges()
	if lens_title != "":
		box.add_child(_make_muted_label("leaning toward %s" % lens_title, 13))
	box.add_child(_make_spacer(8))

## Static middle section: berry phase, story log, focus, edges, icons, actions.
## The expensive paragraphs live here — rebuilt only on full _refresh_body().
func _fill_story_static_mid(engine, _focus_id: String, _focus_node, outgoing: Array) -> void:
	var box := _story_static_mid
	# Berry 4π, charge, density, trajectory: behind E (inspect panel).

	# === MEMOIR (remembered beats, newest first) ===
	var story_farm = InstrumentLocator.resolve_active_farm(self)
	var memories: Array = IntroVoice.memoir(12)
	if not memories.is_empty():
		box.add_child(_make_section_header("memoir"))
		for i in range(memories.size()):
			var mem: Dictionary = memories[i]
			var title := str(mem.get("title", "")).strip_edges()
			var prose := str(mem.get("prose", "")).strip_edges()
			if title == "" and prose == "":
				continue
			var title_lbl := Label.new()
			title_lbl.text = title
			title_lbl.add_theme_font_size_override("font_size", 13)
			title_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_VALUE if i == 0 else UIStyleFactory.COLOR_MUTED)
			box.add_child(title_lbl)
			if prose != "":
				var beat_lbl := Label.new()
				beat_lbl.text = prose
				beat_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				beat_lbl.add_theme_font_size_override("font_size", 13)
				beat_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_VALUE if i == 0 else UIStyleFactory.COLOR_MUTED)
				box.add_child(beat_lbl)
		var older: int = 0
		if story_farm != null and "story_log" in story_farm and story_farm.story_log is Array:
			older = story_farm.story_log.size() - memories.size()
		if older > 0:
			box.add_child(_make_muted_label("%d older" % older, 13))
		box.add_child(_make_spacer(8))

	box.add_child(_make_nav_pager("A crawl back · crawl forward D"))
	box.add_child(_make_muted_label("Q harmonize / R express — lean this voice. E for the physics.", 13))
	box.add_child(_make_spacer(8))

	# === EDGES ===
	box.add_child(_make_section_header("edges from here"))
	if outgoing.is_empty():
		box.add_child(_make_muted_label("(no outgoing edges)", 11))
	else:
		for i in range(outgoing.size()):
			var edge = outgoing[i]
			var key_str: String = ITEM_KEYS[i] if i < ITEM_KEYS.size() else " "
			var target = engine.graph.nodes.get(edge.to_node, null)
			var target_name: String = target.display_name if target != null else edge.to_node
			var is_selected := (i == _story_edge_idx)
			var marker := "▶ " if is_selected else "  "
			var fired_glyph := " ✓" if edge.fired else ""
			var line := "%s[%s] → %s%s" % [marker, key_str, target_name, fired_glyph]
			var lbl := Label.new()
			lbl.text = line
			lbl.add_theme_font_size_override("font_size", 12)
			lbl.add_theme_color_override("font_color",
				UIStyleFactory.COLOR_TAB_ACTIVE if is_selected else UIStyleFactory.COLOR_ITEM_IDLE)
			box.add_child(lbl)

	box.add_child(_make_spacer(8))

	# === ICON ROW ===
	box.add_child(_make_section_header("icon · expression"))
	var icons: Array = _story_icons()
	var icon_row := HBoxContainer.new()
	icon_row.add_theme_constant_override("separation", 18)
	if icons.is_empty():
		icon_row.add_child(_make_muted_label("(no words in the demos yet)", 12))
	else:
		_story_icon_idx = clampi(_story_icon_idx, 0, icons.size() - 1)
		for i in range(icons.size()):
			var icon: Dictionary = icons[i] if (icons[i] is Dictionary) else {}
			var sel := (i == _story_icon_idx)
			var icon_text := "%s%s" % [str(icon.get("north", "·")), str(icon.get("south", "·"))]
			var key_str: String = str(ITEM_KEYS[i]) if i < ITEM_KEYS.size() else str(i + 1)
			var ilbl := Label.new()
			ilbl.text = "[%s] %s" % [key_str, icon_text]
			ilbl.add_theme_font_size_override("font_size", 14)
			ilbl.add_theme_color_override("font_color",
				UIStyleFactory.COLOR_TAB_ACTIVE if sel else UIStyleFactory.COLOR_ITEM_IDLE)
			icon_row.add_child(ilbl)
	box.add_child(icon_row)
	box.add_child(_make_spacer(4))

	# === ACTION ROW (canonical Q E R F left-to-right) ===
	box.add_child(_make_action_row("Q", "Harmonize", "yield self toward target — alignment drifts toward this chatter's emoji palette"))
	var e_label := "flatten" if _story_inspect_open else "inspect ▾"
	var e_desc := "close detail panel" if _story_inspect_open else "open chatter detail"
	box.add_child(_make_action_row("E", e_label, e_desc))
	box.add_child(_make_action_row("R", "Express", "push self outward — strong commit: alignment + mass shift + phase rotation"))
	var f_label := "flatten" if _story_inspect_open else "—"
	var f_desc := "close detail panel" if _story_inspect_open else ""
	box.add_child(_make_action_row("F", f_label, f_desc))
	box.add_child(_make_spacer(8))

## The Story room's lines: factions speaking their own scope, drawn by standing
## (StoryEngine.story_chatter; docs/GLYPH_LANGUAGE.md §8).
func _story_lines(engine) -> Array:
	if engine == null:
		return []
	if engine.has_method("story_chatter"):
		return engine.story_chatter(6)
	return engine.recent_chatter(6)

## Live bottom section: chatter bubbles, inspect panel, trajectory, key hints.
## Refilled by the chatter debounce.
func _fill_story_live_bot(engine) -> void:
	var box := _story_live_bot
	# === CHATTER BUBBLES (cursor target for QERF) ===
	box.add_child(_make_section_header("murmur"))
	var chatter: Array = _story_lines(engine)
	if chatter.is_empty():
		box.add_child(_make_muted_label("(quiet so far — your people, and factions you stand well with, talk here)", 10))
		_story_chatter_idx = 0
	else:
		_story_chatter_idx = clampi(_story_chatter_idx, 0, chatter.size() - 1)
		for i in range(chatter.size()):
			var sel := (i == _story_chatter_idx)
			var key_str: String = ITEM_KEYS[i] if i < ITEM_KEYS.size() else " "
			box.add_child(_make_chatter_bubble(chatter[i], sel, key_str))
		# Attractor state for the selected chatter's biome — what it's "trying to become".
		var sel_ev: Dictionary = chatter[_story_chatter_idx] if _story_chatter_idx < chatter.size() else {}
		var sel_biome_name: String = str(sel_ev.get("biome", ""))
		if sel_biome_name != "":
			var farm = InstrumentLocator.resolve_active_farm(self)
			if farm and farm.grid and farm.grid.has_method("get_biome"):
				var sel_biome = farm.grid.get_biome(sel_biome_name)
				if sel_biome and sel_biome.has_method("get_attractor_state"):
					var cached: Dictionary = _story_attractor_cache.get(sel_biome_name, {})
					var att: Dictionary
					if cached.is_empty() or Engine.get_physics_frames() - int(cached.get("phrame", 0)) > ATTRACTOR_CACHE_TTL:
						att = sel_biome.get_attractor_state()
						if not att.is_empty():
							_story_attractor_cache[sel_biome_name] = att.duplicate()
							_story_attractor_cache[sel_biome_name]["phrame"] = Engine.get_physics_frames()
					else:
						att = cached
					var att_emojis: Array = att.get("emojis", [])
					if not att_emojis.is_empty():
						var gap: float = float(att.get("eigenvalue_gap", 0.0))
						var att_lbl := Label.new()
						att_lbl.text = "  → %s  (gap %.2f — %s)" % [
							" ".join(PackedStringArray(att_emojis.slice(0, 4))),
							gap,
							"sharp" if gap > 0.1 else "diffuse",
						]
						att_lbl.add_theme_font_size_override("font_size", 11)
						att_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
						box.add_child(att_lbl)

	# === INSPECT PANEL (E expands; F flattens) ===
	if _story_inspect_open:
		box.add_child(_make_spacer(6))
		box.add_child(_make_story_inspect_panel())
	box.add_child(_make_spacer(8))

	if _story_inspect_open:
		box.add_child(_make_section_header("trajectory (last 5)"))
		var traj: Array = engine.trajectory.last(5) if engine.trajectory != null else []
		if traj.is_empty():
			box.add_child(_make_muted_label("(no steps yet)", 13))
		else:
			for entry in traj:
				var verb := str(entry.get("verb", ""))
				var verb_chip := ("[%s] " % verb) if verb != "" else ""
				var spk := str(entry.get("speaker", ""))
				var t := Label.new()
				t.text = "  %s%s · %s → %s" % [verb_chip, spk, str(entry.get("from_node", "")), str(entry.get("to_node", ""))]
				t.add_theme_font_size_override("font_size", 11)
				t.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
				box.add_child(t)

	box.add_child(_make_spacer(8))
	box.add_child(_make_muted_label("GHJKL; pick murmur  ·  Q harmonize / R express / E inspect", 13))

func _make_story_inspect_panel() -> Control:
	# Detail panel for the selected chatter line. Surfaces the data Q/R will
	# move when fired: chatter emojis, target faction standing, topic node.
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)

	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.09, 0.13, 0.9)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", sb)
	panel.add_child(box)

	var engine = _story_engine()
	if engine == null:
		var lbl := Label.new()
		lbl.text = "(story engine unavailable)"
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
		box.add_child(lbl)
		return panel

	var chatter: Array = _story_lines(engine)
	if chatter.is_empty():
		var lbl2 := Label.new()
		lbl2.text = "(no chatter to inspect)"
		lbl2.add_theme_font_size_override("font_size", 11)
		lbl2.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
		box.add_child(lbl2)
		return panel

	var idx := clampi(_story_chatter_idx, 0, chatter.size() - 1)
	var ev: Dictionary = chatter[idx]

	box.add_child(_make_section_header("inspect ▾"))

	var emojis: Array = ev.get("emojis", [])
	if not emojis.is_empty():
		box.add_child(_make_kv_row("emojis", " ".join(PackedStringArray(emojis))))
	var glyph_ev = ev.get("glyph", {})
	var glyph_sentence := str(glyph_ev.get("sentence", "")) if glyph_ev is Dictionary else ""
	if glyph_sentence != "":
		box.add_child(_make_kv_row("glyph", glyph_sentence))

	var faction: String = str(ev.get("faction", ""))
	if faction != "":
		box.add_child(_make_kv_row("speaker", FactionRegistry.display_name(faction)))
		var farm = InstrumentLocator.resolve_active_farm(self)
		if farm and "faction_standings" in farm:
			var standings: Dictionary = farm.faction_standings
			if standings.has(faction):
				var s = standings[faction]
				if s != null and s.has_method("scalar"):
					box.add_child(_make_kv_row("standing", "%+.2f" % float(s.scalar())))

	var topic: String = str(ev.get("topic_node", ""))
	if topic != "":
		box.add_child(_make_kv_row("topic", topic))

	var biome: String = str(ev.get("biome", ""))
	if biome != "":
		box.add_child(_make_kv_row("biome", biome))

	var hint := Label.new()
	hint.text = "Q harmonize toward · R express outward · F to flatten"
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
	box.add_child(hint)

	return panel

func _story_engine() -> Node:
	if Engine.has_singleton("StoryEngine"):
		return Engine.get_singleton("StoryEngine")
	var root := get_tree().root if is_inside_tree() else null
	if root != null and root.has_node("StoryEngine"):
		return root.get_node("StoryEngine")
	return null

## Pick the player's assigned identity icons (no leftover 3-clone pad).
func _story_icons() -> Array:
	var farm = InstrumentLocator.resolve_active_farm(self)
	if farm == null or not farm.has_method("get_known_icons"):
		return []
	var icons: Array = farm.get_known_icons()
	if icons.is_empty():
		return []
	var slots: Array = farm.active_icon_slots if "active_icon_slots" in farm else []
	var out: Array = []
	var seen: Dictionary = {}
	for s in slots:
		var i := int(s)
		if i < 0 or i >= icons.size() or seen.has(i):
			continue
		seen[i] = true
		out.append(icons[i])
	if out.is_empty():
		out.append(icons[0])
	return out

func _ensure_story_chatter_wired() -> void:
	if _story_chatter_connected:
		return
	var engine = _story_engine()
	if engine == null:
		return
	if engine.has_signal("chatter_emitted") and not engine.chatter_emitted.is_connected(_on_story_chatter):
		engine.chatter_emitted.connect(_on_story_chatter)
	if engine.has_signal("trajectory_advanced") and not engine.trajectory_advanced.is_connected(_on_story_trajectory):
		engine.trajectory_advanced.connect(_on_story_trajectory)
	var player_event_log = get_node_or_null("/root/PlayerEventLog")
	if player_event_log != null and player_event_log.has_signal("event_added") and not player_event_log.event_added.is_connected(_on_player_event_added):
		player_event_log.event_added.connect(_on_player_event_added)
	_story_chatter_connected = true

func _on_player_event_added(_entry: Dictionary) -> void:
	if _current_tab == Tab.STORY and is_active:
		_story_live_dirty = true

func _on_story_chatter(_speaker: String, _faction: String, _line: String, _topic: String) -> void:
	if _current_tab == Tab.STORY and is_active:
		_story_live_dirty = true

## WASD on Story tab: W (step=-1) follows trajectory backward (parent — first incoming edge);
## S (step=+1) follows the *cursor* forward without measuring (peek at selected edge's target).
func _story_crawl(step: int) -> void:
	var engine = _story_engine()
	if engine == null:
		return
	var focus_id: String = _story_focus_node if _story_focus_node != "" else engine.default_ui_focus()
	if focus_id == "":
		return
	if step > 0:
		# S: peek at selected outgoing edge's to_node.
		var outgoing: Array = engine.graph.get_outgoing_edges(focus_id)
		if outgoing.is_empty():
			return
		var idx := clampi(_story_edge_idx, 0, outgoing.size() - 1)
		var target: String = outgoing[idx].to_node
		if target != "" and engine.graph.nodes.has(target):
			_story_focus_node = target
			_story_edge_idx = 0
			_refresh_body()
	else:
		# W: step back to first incoming edge's from_node.
		var incoming_ids: Array = engine.graph.incoming.get(focus_id, [])
		if incoming_ids.is_empty():
			return
		var first_in = engine.graph.edges.get(incoming_ids[0], null)
		if first_in == null:
			return
		var src: String = first_in.from_node
		if src != "" and engine.graph.nodes.has(src):
			_story_focus_node = src
			_story_edge_idx = 0
			_refresh_body()

func _on_story_trajectory(_from: String, to_node: String, _edge: String) -> void:
	# When trajectory advances (system or player E), auto-follow the focus.
	if _story_focus_node == "":
		# If user hasn't manually overridden focus, the argmax will track automatically.
		pass
	else:
		# User had manual focus; system advance moves it to the new target.
		_story_focus_node = to_node
		_story_edge_idx = 0
	if _current_tab == Tab.STORY and is_active:
		_story_body_dirty = true

## Debounced Story-tab refresh: at most one update per STORY_HEARTBEAT_S, no
## matter how many chatter/trajectory/activity events arrived in between.
## Chatter/activity refill only the live section boxes; a trajectory advance
## (story-flag fire, rare) rebuilds the whole body since focus/edges moved.
func _process(delta: float) -> void:
	_tick_charge_live(delta)
	_story_heartbeat_accum += delta
	if _story_heartbeat_accum < STORY_HEARTBEAT_S:
		return
	_story_heartbeat_accum = 0.0
	if not (_story_body_dirty or _story_live_dirty):
		return
	var full := _story_body_dirty
	_story_body_dirty = false
	_story_live_dirty = false
	if _current_tab == Tab.STORY and is_active and visible:
		if full:
			_refresh_body()
		else:
			_refresh_story_live()

## The page is live: a beat turns ready while the tab is open, a reading moves, an
## offer arrives. The lines, the light and the Claim chip must follow, or the banner
## says Claim while R is gated off as "nothing on R here".
var _charge_live_accum: float = 0.0
var _charge_live_sig: String = ""

func _tick_charge_live(delta: float) -> void:
	if _current_tab != Tab.ARC or not is_active or not visible:
		return
	_charge_live_accum += delta
	if _charge_live_accum < 0.5:
		return
	_charge_live_accum = 0.0
	var sig := ""
	var live := ArcPage.build(_arc_quest_manager(), InstrumentLocator.resolve_active_farm(self))
	for it in live["charges"]:
		sig += "%s:%s:%s," % [str(it["q"].get("id", "")), str(it["q"].get("status", "")), str(it["row_line"].get("sentence", ""))]
	sig += "|%d" % _arc_selected_idx
	if sig == _charge_live_sig:
		return
	_charge_live_sig = sig
	_render_all()


## Refill ONLY the live story sections (activity feed + chatter/trajectory).
## The static middle (berry, story log, focus, edges — the ~15ms-per-paragraph
## prose) is left untouched, so ambient chatter costs ~a tenth of a rebuild.
func _refresh_story_live() -> void:
	if not (is_instance_valid(_story_live_top) and is_instance_valid(_story_live_bot)):
		_refresh_body()
		return
	var engine = _story_engine()
	if engine == null or engine.graph == null:
		return
	for child in _story_live_top.get_children():
		child.queue_free()
	for child in _story_live_bot.get_children():
		child.queue_free()
	_fill_story_live_top()
	_fill_story_live_bot(engine)

# =============================================================================
# BODY: GUIDE — pick a section with GHJKL, see prose.
# =============================================================================

func _build_guide_body() -> void:
	_body_box.add_child(_make_section_header("pick a section"))
	var picker := HBoxContainer.new()
	picker.add_theme_constant_override("separation", 12)
	picker.alignment = BoxContainer.ALIGNMENT_CENTER
	_body_box.add_child(picker)
	for i in range(GUIDE_ITEMS.size()):
		var key_str := str(ITEM_KEYS[i]) if i < ITEM_KEYS.size() else ""
		var item := Label.new()
		item.add_theme_font_size_override("font_size", 13)
		item.text = "[%s] %s" % [key_str, str(GUIDE_ITEMS[i].get("title", ""))]
		if i == _guide_item:
			item.add_theme_color_override("font_color", UIStyleFactory.COLOR_TAB_ACTIVE)
		else:
			item.add_theme_color_override("font_color", UIStyleFactory.COLOR_ITEM_IDLE)
		picker.add_child(item)

	if GUIDE_ITEMS.size() > 1:
		_body_box.add_child(_make_nav_pager("section %d/%d" % [_guide_item + 1, GUIDE_ITEMS.size()]))
	_body_box.add_child(_make_spacer(6))

	var section_id := str(GUIDE_ITEMS[_guide_item].get("id", ""))
	match section_id:
		"loop":     _guide_core_loop()
		"tools":    _guide_four_tools()
		"biomes":   _guide_biomes_economy()
		"try":      _guide_things_to_try()
		"ref":      _guide_quick_reference()
		"verbs":    _guide_verbs_table()
		"glossary": _guide_glossary()

func _guide_core_loop() -> void:
	# Quantities are READ from the same cost authority the action-bar badges use
	# (ActionCostRuntime → FarmEconomy/EconomyConstants) — never hardcoded prose
	# numbers that can drift from the real price (d1-03 literalist finding).
	var farm = InstrumentLocator.resolve_active_farm(self)
	var economy = ActionCostRuntime.resolve_economy(farm)
	var attend_cost: Dictionary = ActionCostRuntime.get_action_cost(economy, "attend", {})
	var attend_bread := int(round(float(attend_cost.get("🍞", 1))))
	var strike_cost: Dictionary = ActionCostRuntime.get_action_cost(economy, "measure", {})
	var strike_people := int(round(float(strike_cost.get("👥", 1))))
	var gather_cost: Dictionary = ActionCostRuntime.get_action_cost(economy, "pop", {})
	var gather_baskets := int(round(float(gather_cost.get("🧺", 1))))

	# Which hat carries each verb, and its key, from the hat table (ToolConfig).
	var tend: String = ToolConfig.hat_for_action("attend")
	var tend_name: String = ToolConfig.get_frame_name_label(tend)
	var tend_hat: String = ToolConfig.hat_key(tend)
	var strike: String = ToolConfig.hat_for_action("measure")
	var strike_name: String = ToolConfig.get_frame_name_label(strike)
	var strike_hat: String = ToolConfig.hat_key(strike)
	var k_attend: String = ToolConfig.verb_key(tend, "attend")
	var k_gather: String = ToolConfig.verb_key(ToolConfig.hat_for_action("pop"), "pop")
	var k_strike: String = ToolConfig.verb_key(strike, "measure")
	var k_reap: String = ToolConfig.verb_phrase("reap")
	var k_ff: String = ToolConfig.verb_key(ToolConfig.hat_for_action("play_forward"), "play_forward")
	var k_pause: String = ToolConfig.verb_key(ToolConfig.hat_for_action("pause"), "pause")
	var k_back: String = ToolConfig.verb_key(ToolConfig.hat_for_action("play_back"), "play_back")

	_body_box.add_child(_make_section_header("the core loop: attend · strike · gather"))
	_body_box.add_child(_make_body("The %s is your starting hat (press %s, or tap its hat chip, to return to it any time). On the %s press %s to attend, wear the %s (%s) and press %s to strike, return to the %s and press %s to gather:" % [tend_name, tend_hat, tend_name, k_attend, strike_name, strike_hat, k_strike, tend_name, k_gather]))
	_body_box.add_child(_make_action_row(k_attend, "Attend (%s)" % tend_name, "Mount an expedition to an unattended plot — costs %d🍞 (breaking bread opens doors). Binds the register so it can be struck. A tap on an unattended plot does the same, on any hat." % attend_bread))
	_body_box.add_child(_make_action_row(k_strike, "Strike (%s)" % strike_name, "Collapse the qubit (Born rule) — the game's one irreversible act; a social encounter, flat %d👥. The answer is banked on the plot and the plot stays attended: strike again once the state has spread back out. When nothing is attended the world sleeps: no music, no evolution. Reward = surprisal −kT·log p: rare pays more, a certain outcome pays the floor. A tap on a live bubble does the same, on any hat." % strike_people))
	_body_box.add_child(_make_action_row(k_gather, "Gather (%s)" % tend_name, "Gather everything banked on the plot — one flat %d🧺 for the whole bank, however many strikes. Gather never disturbs the state: no measurement, and an empty bank charges nothing. Gather lets a probe you attended go (the plot goes back to fog, and you attend it again for the next strike); a probe the chart holds is paid and stays. Holding a banked bubble, or right-clicking it, does the same, on any hat." % gather_baskets))
	_body_box.add_child(_make_action_row(k_pause, "Pause (%s)" % strike_name, "Stop time and look — press again to play on. On the %s, %s plays a paused world on, and fast-forwards a running one (costs 🍞)." % [strike_name, k_ff]))
	_body_box.add_child(_make_action_row("%s / %s" % [k_back, k_ff], "Back / Play (%s)" % strike_name, "Move through what was recorded; the world holds while you look back. Free."))
	_body_box.add_child(_make_body(
		"Attend, strike, gather — that's the farming heartbeat. On the pointer it needs no hat: tap a plot to select it, tap it again to Attend, again to Strike; hold it or right-click to Gather. "
		+ "%s on the %s reaps the whole season: every plot settles and pays at once, the quantum state is spent, and the round ends. It costs 🍼, which only the loom (a Bell weave) leaves you. On a pointer, latch Multi (or hold Shift) and hold the %s chip." % [k_reap, tend_name, tend_name]))

func _guide_four_tools() -> void:
	_body_box.add_child(_make_section_header("the hats (4-0, `)"))
	_body_box.add_child(_make_action_row(ToolConfig.hat_key(ToolConfig.FRAME_ICON), "Icon", "Inject a dual-emoji qubit from the neighborhood's installed signature."))
	_body_box.add_child(_make_action_row(ToolConfig.hat_key(ToolConfig.FRAME_MERCHANT), "Merchant", "Channels with the country you stand in (wet ground only), issued by its native faction; held ones show on the C board. 1/2/3 picks the channel: thermal ~ (keeps the field warm) · dephase . (sells phase for heat; no buying it back) · damp | (pins and pays). Q=Export, E=order book, R=Import, F=Settle. Price = −kT·log p."))
	_body_box.add_child(_make_action_row(ToolConfig.hat_key(ToolConfig.FRAME_DRUID), "Druid", "Unitary rotations + Hadamard. 1/2/3 = X / Y / Z."))
	_body_box.add_child(_make_action_row(ToolConfig.hat_key(ToolConfig.FRAME_OPERATOR), "Operator", "Gate building: Q=break, E=inspect, R=gate."))
	_body_box.add_child(_make_action_row(ToolConfig.hat_key(ToolConfig.FRAME_SPARK), "Spark", "One-shot Lindblad jolt — fires only on open (wet) ground; on closed ground the chips grey (openness is a place). The dissipative kick that re-purifies. E reads the gauge. Mode 2 (🌉): Majorana bridges — R spans, F braids, Q fuses, E reads the card — never sealed, any regime."))
	var ace: String = ToolConfig.hat_for_action("measure")
	var k_strike: String = ToolConfig.verb_key(ace, "measure")
	_body_box.add_child(_make_action_row(ToolConfig.hat_key(ace), "Ace", "Time and strike: %s=back through the record, %s=pause (again to play on), %s=strike (collapse, banks), %s=play (with time running, Fast-Fwd); Shift+%s=strike all marked." % [
		ToolConfig.verb_key(ace, "play_back"), ToolConfig.verb_key(ace, "pause"), k_strike,
		ToolConfig.verb_key(ace, "play_forward"), k_strike]))
	var tend: String = ToolConfig.hat_for_action("attend")
	var k_gather: String = ToolConfig.verb_key(tend, "pop")
	_body_box.add_child(_make_action_row(ToolConfig.hat_key(tend), "Captain",   "The default hat. Mode 1 tends: %s=gather the bank (🧺), %s=up a graph, %s=chart the icon under the cursor, %s=attend a plot (🍞); Shift+%s=gather all marked, Shift+%s=attend every unattended plot, hold Shift+%s=reap the season. Mode 2 shapes: %s=cull the icon and what is inside it, %s=grow an icon." % [
		k_gather, ToolConfig.verb_key(tend, "ascend"), ToolConfig.verb_key(tend, "chart"), ToolConfig.verb_key(tend, "attend"),
		k_gather, ToolConfig.verb_key(tend, "attend"), k_gather,
		ToolConfig.verb_key(tend, "cull"), ToolConfig.verb_key(tend, "inject_icon")]))
	_body_box.add_child(_make_action_row(ToolConfig.hat_key(ToolConfig.FRAME_DEMOS), "The Demos", "No verbs: the hat that reads the world."))
	_body_box.add_child(_make_spacer(4))
	_body_box.add_child(_make_body(
		"Re-press (or re-tap) the active hat to toggle back to the Captain (default toolkit). "
		+ "Mouse, on any hat: click a plot to select it, click again to Attend, again to Strike. Hold the button (half a second) or right click = gather the bank. Middle click = pause. "
		+ _mass_chord_line()))

## The Shift line, read from the table for the hat worn right now: only the keys
## of this hat (and mode) that have a Shift form are named, with that form's label.
func _mass_chord_line() -> String:
	var worn: String = ToolConfig.get_current_frame()
	var forms: Array = []
	for key in ["Q", "E", "R", "F"]:
		var mass: Dictionary = ToolConfig.chord_verb(worn, key, ToolConfig.CHORD_SHIFT)
		if not mass.is_empty():
			forms.append("Shift+%s %s" % [key, mass["label"]])
	var hat_name: String = ToolConfig.get_frame_name_label(worn)
	if forms.is_empty():
		return "On the %s no key has a Shift form: wear another hat to see which keys do." % hat_name
	return "On the %s, %s — the same verb over the marked plots (or every plot a verb sweeps when none is marked). Other hats have their own Shift keys." % [hat_name, ", ".join(forms)]

func _guide_biomes_economy() -> void:
	_body_box.add_child(_make_section_header("biomes"))
	_body_box.add_child(_make_body(
		"Up to 6 biome slots on TYUIOP. Each biome carries its own physics — the coherent "
		+ "couplings run live; its webway (the authored food web) is sealed while the "
		+ "enclave holds. A neighborhood is an icon signature plus a biome. Plots live on GHJKL; "
		+ "(left → right). The ' key toggles select-all."))
	_body_box.add_child(_make_spacer(4))
	_body_box.add_child(_make_section_header("economy"))
	_body_box.add_child(_make_body(
		"Harvest pays more for rare outcomes (−kT·log p). A strike on a glowing known word "
		+ "pays ×4. A plot that only shares a vocabulary emoji has a faint highlight and pays ×2. "
		+ "Your payout vocabulary includes your home biome's words and the words you've incorporated."))

func _guide_things_to_try() -> void:
	_body_box.add_child(_make_section_header("a few experiments"))
	_body_box.add_child(_make_body("Make a Bell pair: Operator (%s) → pick two plots → R. Then Ace (%s) → measure one, watch the other collapse." % [ToolConfig.hat_key(ToolConfig.FRAME_OPERATOR), ToolConfig.hat_key(ToolConfig.hat_for_action("measure"))]))
	_body_box.add_child(_make_body("Hadamard everything: Druid (%s) → E → measure. Repeat — watch 50/50 emerge." % ToolConfig.hat_key(ToolConfig.FRAME_DRUID)))
	_body_box.add_child(_make_body("Open N: apply a Hadamard, watch off-diagonal terms appear; measure, watch them vanish."))
	_body_box.add_child(_make_body("Build a GHZ: entangle A↔B, then B↔C. Measure any one — all collapse."))
	_body_box.add_child(_make_body("Farm a Berry loop: track a qubit, steer it in a closed circle on its sphere, and when it ripens (Ω past 2π) incorporate the axis — a faction will mark the moment."))
	_body_box.add_child(_make_body("Read a faction's mood: quest board (C) → E on any offer. Resonance is how the biome's live state sits with their axioms — court them by steering it."))
	_body_box.add_child(_make_body("Watch yourself: M → Eigenstate shows You · Tr(ρ²). Idle five minutes and the fog reclaims you; act, and your identity resolves."))
	_body_box.add_child(_make_body("See the loom: M → Graph → drill into a biome. Gold edges are the entanglement you wove; dark orange channels are the webway — sealed where the country runs closed, live where it runs wet."))
	_body_box.add_child(_make_body("Read the compass: same drill-down — 🧭 shows the biome's deep state and its gap. Evolve all you like, the depths never move; measure, and they jump. That's the campaign's second invariant."))
	_body_box.add_child(_make_body("Spell a braid word: Hadamard then CNOT weaves a thread; CNOT then Hadamard weaves nothing. Same chores, opposite worlds — order is the point."))
	_body_box.add_child(_make_body("Visit the wet country (post-story): some biomes run OPEN — the Bath drinks phase there and the world goes gray while nothing moves. Superpose something bright and stand witness."))
	_body_box.add_child(_make_body("Keep a dying thing: in the wet country, measurement pins what it touches (Zeno). Watch the Lamplighters' horn — stop watching and the drain wins."))
	_body_box.add_child(_make_body("Bank a knot: track a forest qubit (Icon F) through TWO closed loops — the record keeps the walks, and the knot card reads their mutual winding. Nothing links on the sphere; the link lives one floor up."))
	_body_box.add_child(_make_body("Raise a span: Spark 🌉 mode, R on a qubit here, R on a qubit in another biome — one fermion split between two shores. Anchor an end at home and the Bath can never touch it. Braid (F), then fuse (Q) — reading it spends it."))
	_body_box.add_child(_make_body("Catch a sign flip: Icon 🪞 mode, R holds a qubit home, then walk another through a ripe loop and E compares their logs — the traveler reads −1: home on the sphere, flipped upstairs. Phase is only visible in company."))
	_body_box.add_child(_make_body("Turn the compass: Operator 🧭 mode, E reads the loop card (β₁ cycles, Wilson products), R turns a plot's convention — fences flip, colors swing, every closed loop holds. F scrambles everything; what survives has earned the word invariant."))

func _guide_quick_reference() -> void:
	_body_box.add_child(_make_section_header("verbs"))
	_body_box.add_child(_make_action_row("Q", "Screw out",        "Retreat / shallower / safe variant / quit"))
	_body_box.add_child(_make_action_row("E", "Inspect", "Read the state or open detail; on the Ace it pauses time"))
	_body_box.add_child(_make_action_row("R", "Screw in",        "Commit / deeper / advance / resume"))
	_body_box.add_child(_make_action_row("E ↓", "Drill in",     "Hadamard / Measure / open detail / open submenu"))
	_body_box.add_child(_make_action_row("F ↑", "Flatten",      "Collapses whatever E opened. No-op if nothing is open."))
	_body_box.add_child(_make_action_row("Tab", "Cycle hat",   "Advance the archetype frame (4-0, `)"))
	_body_box.add_child(_make_action_row("1/2/3", "Pick sub-mode", "Direct sub-mode select within current frame"))
	_body_box.add_child(_make_action_row("4-0, `", "Frame hat",    "Pick archetype frame; re-press toggles to the Captain"))
	_body_box.add_child(_make_action_row("WASD", "Spin cylinder", "W/S rotate between rings (frame/biome/plot/surface), A/D step around the active ring"))
	_body_box.add_child(_make_action_row("F12", "Postcard",    "Capture the view with the physics watermark in the pixels + a certificate. The toast names the folder."))
	_body_box.add_child(_make_spacer(4))
	_body_box.add_child(_make_section_header("rows"))
	_body_box.add_child(_make_action_row("4-0, `",      "Frames",  ""))
	_body_box.add_child(_make_action_row("T-Y-U-I-O-P", "Biomes",  ""))
	_body_box.add_child(_make_action_row("G-H-J-K-L-;", "Plots",   ""))
	_body_box.add_child(_make_action_row("Z-X-C-V-B-N-M", "Surfaces", "Top-level menus (system / self / quests / atlas / biome / network / map)"))
	_body_box.add_child(_make_action_row("'",            "Null",    "Let go: no plot focused, checks cleared, multi-select off. G or a tap brings the selection circle back"))
	_body_box.add_child(_make_action_row("Shift+'",      "Bulk plots","Toggle: check all plots in active biome, or clear if any are checked"))
	_body_box.add_child(_make_action_row("Shift+key",    "Bulk",    "the key's mass form, on keys that have one (the Guide page names them for the hat you wear) — Shift+click the chip does the same"))

# Verbs reference — moved here from EscapeMenu's old Verbs tab. Reads the
# 7-hat × QERF table out of ToolConfig so it stays in sync with whatever the
# active toolkit actually does.
const _CaptainChipResolvers = preload("res://Core/UI/CaptainChipResolvers.gd")

func _guide_verbs_table() -> void:
	_body_box.add_child(_make_section_header("hats and verbs"))
	_body_box.add_child(_make_body(
		"Q/E/R/F per hat. Reference only — the verbs execute on the gameplay "
		+ "surface, not here. 1/2/3 sub-modes (where shown) remap Q/R."))
	_body_box.add_child(_make_spacer(4))

	for frame_name in ToolConfig.FRAME_IDS:
		var hat_key: String = ToolConfig.hat_key(frame_name)
		var frame_def: Dictionary = ToolConfig.get_frame(frame_name)
		var label_name: String = str(frame_def.get("name", frame_name))
		_body_box.add_child(_make_section_header("[%s] %s" % [hat_key, label_name]))

		var mode_name: String = ToolConfig.get_frame_mode_name(frame_name)
		var mode_actions: Dictionary = frame_def.get("actions", {}).get(mode_name, {})
		for key in ["Q", "E", "R", "F"]:
			var info: Dictionary = mode_actions.get(key, {})
			var verb_label: String = str(info.get("label", ""))
			var hint: String = str(info.get("hint", ""))
			# Captain R charts the open story door's biome — say so here too.
			if str(info.get("chip_resolver", "")) == "captain.r_chart":
				var chart: Dictionary = _CaptainChipResolvers.chart_patch(
						InstrumentLocator.resolve_active_farm(self))
				if not chart.is_empty():
					verb_label = str(chart.get("label", verb_label))
					hint = str(chart.get("hint", hint))
			if verb_label == "" or verb_label == "-":
				continue
			_body_box.add_child(_make_action_row(key, verb_label, hint))

		var modes: Array = frame_def.get("modes", [])
		if modes.size() > 1:
			_body_box.add_child(_make_muted_label(
				"sub-modes: %s   ·   1-%d direct-pick" % [
					" / ".join(modes), modes.size()], 11))
		_body_box.add_child(_make_spacer(4))

func _guide_glossary() -> void:
	if _glossary_reg == null:
		_glossary_reg = GlossaryRegistry.new()
		_glossary_reg.load_all()
	_body_box.add_child(_make_section_header("glossary"))
	_body_box.add_child(_make_body("Locked vocabulary — one source of truth."))
	_body_box.add_child(_make_spacer(4))
	_body_box.add_child(_make_section_header("canonical terms"))
	_body_box.add_child(_make_body("The core nouns used across X."))
	if _glossary_reg.size() == 0:
		_body_box.add_child(_make_body("[no glossary terms loaded]"))
		return
	_render_glossary_terms(GLOSSARY_CANONICAL_TERMS, false)
	_body_box.add_child(_make_spacer(4))
	_body_box.add_child(_make_section_header("full glossary"))
	_body_box.add_child(_make_body("Alphabetical reference for the rest of the terms."))
	_body_box.add_child(_make_spacer(4))
	_render_glossary_terms(_glossary_reg.all_terms_sorted(), true)

func _render_glossary_terms(terms: Array, include_related: bool) -> void:
	for term_name in terms:
		var entry := _glossary_reg.get_term(str(term_name))
		if entry.is_empty():
			continue
		var short_def := str(entry.get("short_def", ""))
		_body_box.add_child(_make_kv_row(str(term_name), short_def))
		if include_related:
			var related: Array = entry.get("related", [])
			if not related.is_empty():
				_body_box.add_child(_make_muted_label(
					"→  " + "  ·  ".join(related), 11))
		_body_box.add_child(_make_spacer(2))

# =============================================================================
# HELPERS
# =============================================================================

func _make_section_header(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text.to_upper()
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", COLOR_HEADER)
	return lbl

func _make_kv_row(key: String, value: String) -> Control:
	return OverlayChrome.kv_row(key, value)

func _make_action_row(key_text: String, label: String, hint: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var k := Label.new()
	k.text = "[%s]" % key_text
	k.add_theme_font_size_override("font_size", 13)
	k.add_theme_color_override("font_color", UIStyleFactory.COLOR_KEY_CHIP)
	k.custom_minimum_size = Vector2(70, 0)
	row.add_child(k)
	var n := Label.new()
	n.text = label
	n.add_theme_font_size_override("font_size", 13)
	n.add_theme_color_override("font_color", UIStyleFactory.COLOR_VERB_ACTIVE)
	n.custom_minimum_size = Vector2(150, 0)
	row.add_child(n)
	if hint != "":
		var d := Label.new()
		d.text = hint
		d.add_theme_font_size_override("font_size", 12)
		d.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
		d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(d)
	return row

func _make_key_chip(key_text: String) -> Label:
	return OverlayChrome.key_chip(key_text)

func _make_muted_label(text: String, icon_size: int) -> Label:
	return OverlayChrome.muted_label(text, icon_size)

func _make_body(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.78, 0.84, 0.92))
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return lbl

func _make_spacer(h: int) -> Control:
	return OverlayChrome.spacer(h)

# =============================================================================
# CHATTER BUBBLE (Z Story page)
# =============================================================================

const CHATTER_EMOJI_SIZE_MIN := 14
const CHATTER_EMOJI_SIZE_MAX := 24
const CHATTER_EMOJI_ALPHA_MIN := 0.45
const CHATTER_EMOJI_ALPHA_MAX := 1.0
const CHATTER_MAX_CONNECTIONS := 6

## Render one chatter event as a PanelContainer "bubble".
##   header: speaker chip (left) + topic biome chip (right)
##   body: emojis sized + alpha-modulated by per-qubit measurement marginal
##   footer: connection chips (other live biomes the speaker is native to)
func _make_chatter_bubble(ev: Dictionary, selected: bool, key_str: String) -> PanelContainer:
	var bubble := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.12, 0.16, 0.88)
	sb.border_color = UIStyleFactory.COLOR_TAB_ACTIVE if selected else Color(0.25, 0.30, 0.38, 0.9)
	sb.set_border_width_all(2 if selected else 1)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	bubble.add_theme_stylebox_override("panel", sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	bubble.add_child(vbox)

	# === HEADER: [G] 🌿 Hearth Keepers              [🌳 StarterForest] ===
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	var key_label := Label.new()
	key_label.text = "[%s]" % key_str
	key_label.add_theme_font_size_override("font_size", 11)
	key_label.add_theme_color_override("font_color", UIStyleFactory.COLOR_KEY_CHIP)
	key_label.custom_minimum_size = Vector2(28, 0)
	header.add_child(key_label)

	var speaker_label := Label.new()
	speaker_label.text = "%s %s" % [str(ev.get("speaker", "")), FactionRegistry.display_name(str(ev.get("faction", "")))]
	speaker_label.add_theme_font_size_override("font_size", 13)
	speaker_label.add_theme_color_override("font_color",
		UIStyleFactory.COLOR_TAB_ACTIVE if selected else UIStyleFactory.COLOR_VALUE)
	header.add_child(speaker_label)

	var spacer_h := Control.new()
	spacer_h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer_h)

	var biome_name := str(ev.get("biome", ""))
	if biome_name != "":
		header.add_child(_make_story_chip("[%s]" % biome_name, COLOR_HEADER))
	vbox.add_child(header)

	# === BODY: emojis sized + tinted by marginal at the measured pole ===
	var body := HBoxContainer.new()
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	body.add_theme_constant_override("separation", 12)
	var emojis: Array = ev.get("emojis", [])
	var marginals: Array = ev.get("marginals", [])
	for j in range(emojis.size()):
		var emoji := str(emojis[j])
		var m: float = float(marginals[j]) if j < marginals.size() else 0.5
		var size_px: int = int(round(lerp(float(CHATTER_EMOJI_SIZE_MIN), float(CHATTER_EMOJI_SIZE_MAX), clampf(m, 0.0, 1.0))))
		var alpha: float = lerp(CHATTER_EMOJI_ALPHA_MIN, CHATTER_EMOJI_ALPHA_MAX, clampf(m, 0.0, 1.0))
		var atom := Label.new()
		atom.text = emoji
		atom.add_theme_font_size_override("font_size", size_px)
		atom.modulate = Color(1.0, 1.0, 1.0, alpha)
		body.add_child(atom)
	vbox.add_child(body)

	# === GLYPH: the same measurement as a sentence (docs/GLYPH_LANGUAGE.md) ===
	# |ket⟩ is what was drawn; ⟨bra| is the register the speaker is least sure of.
	var glyph_ev = ev.get("glyph", {})
	var glyph_short := str(glyph_ev.get("short", "")) if glyph_ev is Dictionary else ""
	if glyph_short != "":
		var glyph_label := Label.new()
		glyph_label.text = glyph_short
		glyph_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		glyph_label.add_theme_font_size_override("font_size", 11)
		glyph_label.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
		vbox.add_child(glyph_label)

	# === FOOTER: connection chips ===
	var connections: Array = ev.get("connections", [])
	if not connections.is_empty():
		var footer := HBoxContainer.new()
		footer.add_theme_constant_override("separation", 6)
		var also_label := Label.new()
		also_label.text = "also:"
		also_label.add_theme_font_size_override("font_size", 10)
		also_label.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
		footer.add_child(also_label)
		var visible_count := mini(connections.size(), CHATTER_MAX_CONNECTIONS)
		for ci in range(visible_count):
			footer.add_child(_make_story_chip(str(connections[ci]), UIStyleFactory.COLOR_MUTED))
		if connections.size() > visible_count:
			var more_label := Label.new()
			more_label.text = "+%d" % (connections.size() - visible_count)
			more_label.add_theme_font_size_override("font_size", 10)
			more_label.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
			footer.add_child(more_label)
		vbox.add_child(footer)

	return bubble

## Small chip helper — used for biome / connection labels in chatter bubbles.
func _make_story_chip(text: String, color: Color) -> PanelContainer:
	var chip := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.20, 0.26, 0.85)
	sb.border_color = Color(0.28, 0.32, 0.40, 0.7)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	chip.add_theme_stylebox_override("panel", sb)
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", color)
	chip.add_child(lbl)
	return chip

# =============================================================================
# QERF DISPATCH
# =============================================================================

# =============================================================================
# INSPECT TEXT — what E pops up as a toast (OverlayBase calls get_inspect_text).
# =============================================================================

func get_inspect_text() -> String:
	match _current_tab:
		Tab.STORY:
			return _story_inspect_text()
		Tab.SELF:
			return _self_inspect_text()
		Tab.ARC:
			# Unfolds under the page (_arc_inspect_open). A toast here
			# was a second copy of the same postcard — the menu is the room.
			return ""
		_:
			return ""

func _story_inspect_text() -> String:
	# Show the most recent event from PlayerEventLog at full message detail.
	var player_event_log = get_node_or_null("/root/PlayerEventLog")
	var recent: Array = player_event_log.get_recent(1, 1) if player_event_log and player_event_log.has_method("get_recent") else []
	if recent.is_empty():
		return ""
	var ev: Dictionary = recent[0]
	var msg: String = str(ev.get("message", ""))
	var path: String = str(ev.get("path", ""))
	if path != "":
		msg += "\n→ open via %s" % path
	return msg

func _self_inspect_text() -> String:
	# Spreadsheet: 6-channel, 12-axis, overlap, FactionCard. Face is felt weather.
	var farm = InstrumentLocator.resolve_active_farm(self)
	if farm == null:
		return ""
	var lines: Array[String] = []
	var standings: Dictionary = farm.faction_standings if "faction_standings" in farm else {}
	var spot: String = _top_other_faction_by_magnitude(standings)
	if spot != "":
		var s = standings[spot]
		var sc: float = s.scalar() if (s != null and s.has_method("scalar")) else 0.0
		lines.append("%s · standing %+.2f" % [FactionRegistry.display_name(spot), sc])
		if s != null:
			lines.append("trst %+.2f  dbt %+.2f  attn %+.2f  acc %+.2f  leg %+.2f  ent %+.2f" % [
				float(s.trust), float(s.debt), float(s.attention),
				float(s.access), float(s.legitimacy), float(s.entanglement),
			])
		var card: Dictionary = FactionCard.gather(spot, farm)
		if bool(card.get("present", false)):
			var cloud: Array = card.get("cloud", [])
			if not cloud.is_empty():
				lines.append("speaks: " + " ".join(cloud))
			var bio: Array = card.get("biomes_of_presence", [])
			if not bio.is_empty():
				lines.append("biomes: " + ", ".join(bio))
	var axis_bias: Array = _axis_bias_from_standings(farm)
	if not axis_bias.is_empty():
		lines.append("alignment")
		for i in range(mini(axis_bias.size(), FactionAxes.AXIS_COUNT)):
			var axis_def := FactionAxes.get_axis(i)
			var filled := int(round(float(axis_bias[i]) * 8.0))
			lines.append("%s %s %s%s %s %s" % [
				str(axis_def.get("pole_0", "")), str(axis_def.get("label_0", "?")),
				"█".repeat(filled), "░".repeat(8 - filled),
				str(axis_def.get("label_1", "?")), str(axis_def.get("pole_1", "")),
			])
	if farm.has_method("get_pinned_faction_name") and "player_alignment" in farm and farm.player_alignment != null:
		var pinned_name: String = farm.get_pinned_faction_name()
		var registry = null
		if "faction_density" in farm and farm.faction_density != null \
				and farm.faction_density.has_method("get_registry"):
			registry = farm.faction_density.get_registry()
		if registry != null and registry.has_method("get_all"):
			var player_ag = farm.player_alignment
			for f in registry.get_all():
				if f == null or not "name" in f or f.alignment == null:
					continue
				var ov: float = float(player_ag.overlap(f.alignment))
				var tag := "[pinned] " if str(f.name) == pinned_name else ""
				lines.append("%s%s overlap %.2f" % [tag, FactionRegistry.display_name(str(f.name)), ov])
	return "\n".join(lines)


func _axis_bias_from_standings(farm) -> Array:
	var axis_bias: Array = []
	axis_bias.resize(FactionAxes.AXIS_COUNT)
	for i in range(FactionAxes.AXIS_COUNT):
		axis_bias[i] = 0.5
	if farm == null or not "faction_standings" in farm:
		return axis_bias
	var standings: Dictionary = farm.faction_standings
	if standings.is_empty():
		return axis_bias
	var atom_axis: Dictionary = {}
	for i in range(FactionAxes.AXIS_COUNT):
		var ax := FactionAxes.get_axis(i)
		atom_axis[str(ax.get("pole_0", ""))] = [i, 0]
		atom_axis[str(ax.get("pole_1", ""))] = [i, 1]
	var weighted_bits: Array = []
	var weight_per_axis: Array = []
	weighted_bits.resize(FactionAxes.AXIS_COUNT)
	weight_per_axis.resize(FactionAxes.AXIS_COUNT)
	for i in range(FactionAxes.AXIS_COUNT):
		weighted_bits[i] = 0.0
		weight_per_axis[i] = 0.0
	var faction_reg := FactionRegistry.get_shared()
	for fname in standings.keys():
		var s = standings[fname]
		if s == null:
			continue
		var sc: float = s.scalar() if s.has_method("scalar") else 0.0
		if absf(sc) < 0.0001:
			continue
		var faction = faction_reg.get_by_name(fname)
		if faction == null:
			continue
		var w := absf(sc)
		for atom in faction.cloud:
			if atom in atom_axis:
				var info: Array = atom_axis[atom]
				weighted_bits[info[0]] += w * float(info[1])
				weight_per_axis[info[0]] += w
	for i in range(FactionAxes.AXIS_COUNT):
		if weight_per_axis[i] > 0.0:
			axis_bias[i] = clampf(weighted_bits[i] / weight_per_axis[i], 0.0, 1.0)
	return axis_bias

func _on_action_q() -> void:
	match _current_tab:
		Tab.STORY:   _story_apply_verb("R")  # Q label "Harmonize" → engine R (player aligns toward target)
		Tab.ARC:     _acknowledge_selected_arc()  # Q = dismiss the offer
		_: pass

func _on_action_e() -> void:
	match _current_tab:
		Tab.STORY:
			_story_inspect_open = not _story_inspect_open  # E = pause + inspect (toggle panel)
			_refresh_body()
		Tab.ARC:
			_arc_inspect_open = not _arc_inspect_open
			_fill_arc_detail()
			_declare_tab_actions()
		_:
			pass

func _on_action_r() -> void:
	match _current_tab:
		Tab.STORY:   _story_apply_verb("E")  # R label "Express" → engine E (strong commit / mass shift)
		Tab.ARC:     _act_selected_arc()  # R = accept the offer, or claim the ready charge
		Tab.SELF:
			# R = screw in = commit: assign cursor's icon to the selected icon slot.
			var farm = InstrumentLocator.resolve_active_farm(self)
			if farm == null:
				return
			var icons: Array = farm.get_known_icons()
			if icons.is_empty() or _self_picker_icon < 0 or _self_picker_icon >= icons.size():
				return
			var instr = InstrumentLocator.resolve_quantum_instrument(self)
			if instr and instr.has_method("action_set_active_icon_slot"):
				instr.action_set_active_icon_slot(_self_picker_slot, _self_picker_icon)
				_refresh_body()
		_: pass

func _on_action_f() -> void:
	match _current_tab:
		Tab.STORY:
			# F = play + flatten the inspect panel (PlayerShell handles global play).
			if _story_inspect_open:
				_story_inspect_open = false
				_refresh_body()
		Tab.ARC:
			if _arc_inspect_open:
				_arc_inspect_open = false
				_fill_arc_detail()
				_declare_tab_actions()
		_: pass

func _story_apply_verb(verb: String) -> void:
	var engine = _story_engine()
	if engine == null:
		return
	var chatter: Array = _story_lines(engine)
	if chatter.is_empty():
		return
	var idx := clampi(_story_chatter_idx, 0, chatter.size() - 1)
	var ev: Dictionary = chatter[idx]
	var emojis: Array = ev.get("emojis", [])
	var faction: String = str(ev.get("faction", ""))
	var topic_node: String = str(ev.get("topic_node", ""))
	engine.express_icon_on_chatter(_story_icon_idx, verb, emojis, faction, topic_node)
	_refresh_body()

# =============================================================================
# BODY: ARC — one page of glyph lines, grouped by arc (X → Y).
# Offers (what you may Accept) and held charges (what you carry, Claim when
# ready) used to be two rooms, Arc and Charge. They are one page now: each arc
# on offer or held is a section whose header is the arc's scope line; under it,
# its open step's charges, one line each (Core/Story/ArcPage.gd,
# Core/Story/ChargeGlyph.gd). Held lines are lit, offered ones are faded.
# The prose of the selected charge, from IntroVoice.quest_postcard, sits under
# the page; it is the same text offered or held (#195).
# =============================================================================

# Arc resolves its quest manager lazily (like the farm), matching how every
# other read on this surface goes through InstrumentLocator — no injected member.
func _arc_quest_manager():
	return InstrumentLocator.resolve_quest_manager(self, InstrumentLocator.resolve_active_farm(self))

func _ensure_arc_signal() -> void:
	if _arc_signal_connected:
		return
	var qm = _arc_quest_manager()
	if qm and qm.has_signal("story_flag_fired") and not qm.story_flag_fired.is_connected(_on_arc_flag_changed):
		qm.story_flag_fired.connect(_on_arc_flag_changed)
		_arc_signal_connected = true

func _on_arc_flag_changed(_flag_id: String, _flag: Dictionary) -> void:
	if _current_tab == Tab.ARC:
		_refresh_body()


## The key a verb is pressed with, from the campaign keymap (guide.keymap.verbs).
func _verb_key(verb: String) -> String:
	var km = CampaignRuntime.guide().get("keymap", {})
	var verbs = km.get("verbs", {}) if km is Dictionary else {}
	return str(verbs.get(verb, "")) if verbs is Dictionary else ""


## "[R] Accept" with R from the keymap; just the word when the keymap names no key.
func _verb_cue(verb: String, word: String) -> String:
	var k := _verb_key(verb)
	return "[%s] %s" % [k, word] if k != "" else word


func _arc_charges() -> Array:
	return _arc_model.get("charges", []) if _arc_model is Dictionary else []


## The selected charge's page entry ({q, held, lines, …}), or {} when nothing is picked.
func _selected_arc_charge() -> Dictionary:
	var charges: Array = _arc_charges()
	if _arc_selected_idx < 0 or _arc_selected_idx >= charges.size():
		return {}
	return charges[_arc_selected_idx]


## What R, Q and the footer mean for the selected row: "offered", "ready", "held" or "".
func _selected_arc_kind() -> String:
	var it := _selected_arc_charge()
	if it.is_empty():
		return ""
	if bool(it.get("dark", false)):
		return "ahead"   # a door not open yet: dark, nothing to accept
	if not bool(it.get("held", false)):
		return "offered"
	return "ready" if bool(it.get("ready", false)) else "held"


func _arc_ready_count() -> int:
	var n := 0
	var qm = _arc_quest_manager()
	if qm != null and qm.has_method("charge_quests"):
		for q in qm.charge_quests():
			if q is Dictionary and str(q.get("status", "")) == "ready":
				n += 1
	return n


func _build_arc_page() -> void:
	var qm = _arc_quest_manager()
	var farm = InstrumentLocator.resolve_active_farm(self)
	_arc_model = ArcPage.build(qm, farm)
	_arc_page_node = null
	_arc_detail_box = null
	var charges: Array = _arc_charges()
	var any_held := false
	for it in charges:
		any_held = any_held or bool(it.get("held", false))
	if any_held and qm != null and qm.has_method("note_charge_attended"):
		qm.note_charge_attended(farm)
	_body_box.add_child(_make_arc_chapter_header())
	if charges.is_empty():
		_body_box.add_child(_make_muted_label("the next door hasn't opened", 12))
		_body_box.add_child(_make_spacer(6))
		_body_box.add_child(_make_arc_footer())
		return
	_arc_selected_idx = mini(_arc_selected_idx, charges.size() - 1)
	var sections: Array = []
	for sec in _arc_model["sections"]:
		var lines: Array = []
		var dim: Array = []
		var caps: Array = []
		for it in sec["charges"]:
			lines.append(_arc_row_tokens(it))
			dim.append(not bool(it.get("held", false)))
			caps.append(str(it.get("title", "")))
		sections.append({"header": sec["header"], "note": sec["note"], "indent": sec["indent"],
				"lines": lines, "dim": dim, "captions": caps})
	var pg = GlyphPage.new()
	pg.name = "ArcPage"
	pg.packed = true
	pg.set_row_keys(ITEM_KEYS.slice(0, MAX_VISIBLE_ITEMS))
	pg.set_sections(sections)
	pg.select_row(maxi(_arc_selected_idx, 0))
	pg.set_cursor_visible(_arc_selected_idx >= 0)
	pg.selection_changed.connect(_on_arc_row_selected)
	pg.row_activated.connect(_on_arc_row_clicked)
	_arc_page_node = pg
	pg.set_footer_visible(false)   # the pager below says it, with a tap for each way
	pg.page_changed.connect(func(p: int) -> void:
		_register_arc_rows()
		var tl = _body_box.find_child("NavPagerText", true, false)
		if tl != null:
			tl.text = "page %d/%d" % [p + 1, pg.page_count()]
	)
	_body_box.add_child(pg)
	_register_arc_rows()
	if pg.page_count() > 1:
		_body_box.add_child(_make_nav_pager("page %d/%d" % [pg.page() + 1, pg.page_count()]))
	_arc_detail_box = VBoxContainer.new()
	_arc_detail_box.name = "ArcDetail"
	_arc_detail_box.add_theme_constant_override("separation", 3)
	_body_box.add_child(_make_spacer(6))
	_body_box.add_child(_arc_detail_box)
	_fill_arc_detail()
	_body_box.add_child(_make_spacer(6))
	_body_box.add_child(_make_arc_footer())


## Each row of the visible page is the target of its select key (the objective spotlight).
func _register_arc_rows() -> void:
	if _arc_page_node == null or not is_instance_valid(_arc_page_node):
		return
	for slot in range(_arc_page_node.rows_on_page()):
		var node = _arc_page_node.visible_line(slot)
		if node != null:
			ObjectiveTargets.register(ObjectiveTargets.row_id(ITEM_KEYS[slot]), node)


## One row's tokens: its line as the glyph language wrote it, with its light made a
## target. A click on the light does what the row's key does (accept, claim, or go to
## the work); a click elsewhere on the row only selects it.
func _arc_row_tokens(it: Dictionary) -> Array:
	var toks: Array = GlyphLine.tokens_from_text(str(it["row_line"].get("sentence", "")))
	var row := int(it.get("row", -1))
	for i in range(toks.size() - 1, -1, -1):
		if str(toks[i].get("kind", "")) == GlyphLine.KIND_LIGHT:
			toks[i]["activate"] = _act_on_row.bind(row)
			break
	return toks


func _on_arc_row_selected(row: int) -> void:
	_arc_selected_idx = row
	_arc_inspect_open = true   # a row picked on purpose: its detail is unfolded
	if _arc_page_node != null:
		_arc_page_node.set_cursor_visible(true)
	_fill_arc_detail()
	_declare_tab_actions()


## A click anywhere on a row picks it (the light is the one place that acts).
func _on_arc_row_clicked(row: int) -> void:
	_on_arc_row_selected(row)


## The light of a row was clicked: R's work for that row.
func _act_on_row(row: int) -> void:
	if _arc_page_node != null:
		_arc_page_node.select_row(row)
	_arc_selected_idx = row
	match _selected_arc_kind():
		"offered":
			_accept_selected_arc()
		"ready":
			_claim_selected_charge()
		"held":
			_go_to_the_work()


func _fill_arc_detail() -> void:
	if _arc_detail_box == null or not is_instance_valid(_arc_detail_box):
		return
	for c in _arc_detail_box.get_children():
		_arc_detail_box.remove_child(c)
		c.queue_free()
	var it := _selected_arc_charge()
	if it.is_empty():
		_arc_detail_box.add_child(_make_muted_label("G H J K L ; pick a row  ·  A D turn the page", 11))
		return
	var q: Dictionary = it["q"]
	var card: Dictionary = IntroVoice.quest_postcard(q)
	var kind := _selected_arc_kind()
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	var badge := Label.new()
	badge.name = "ArcBadge"
	badge.text = {"offered": "OPEN", "ahead": "AHEAD", "ready": "READY", "held": "%d%%" % int(round(_charge_progress(q) * 100.0))}.get(kind, "")
	badge.add_theme_font_size_override("font_size", 11)
	badge.add_theme_color_override("font_color", UIStyleFactory.COLOR_ACCENT_GOLD if kind == "ready" else Color(0.5, 0.9, 0.55, 0.95))
	badge.custom_minimum_size = Vector2(52, 0)
	head.add_child(badge)
	var title := Label.new()
	title.name = "ArcTitle"
	title.text = str(card.get("title", "a door"))
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", UIStyleFactory.COLOR_TAB_ACTIVE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_arc_detail_box.add_child(head)
	# The prose: one source for an offer and for a held charge.
	var beat := str(card.get("beat", "")).strip_edges()
	if beat != "":
		var beat_lbl := Label.new()
		beat_lbl.name = "ArcBody"
		beat_lbl.text = beat
		beat_lbl.add_theme_font_size_override("font_size", 12)
		beat_lbl.add_theme_color_override("font_color", Color(0.88, 0.92, 0.84, 0.95))
		beat_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_arc_detail_box.add_child(beat_lbl)
	for ask in card.get("asks", []):
		var ask_str := str(ask).strip_edges()
		if ask_str == "":
			continue
		var ask_lbl := Label.new()
		ask_lbl.name = "ArcAsk"
		ask_lbl.text = ask_str
		ask_lbl.add_theme_font_size_override("font_size", 11)
		ask_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
		ask_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_arc_detail_box.add_child(ask_lbl)
	# Everything the charge asks, each predicate as its own line; a predicate with no
	# honest glyph form is its prose gloss.
	for ln in it.get("lines", []):
		if str(ln.get("form", "")) == ChargeGlyph.FORM_GLYPH:
			var gl = GlyphLine.new()
			gl.name = "ArcAskLine"
			gl.set_meta("ask_line", true)
			gl.set_line(str(ln.get("sentence", "")))
			_arc_detail_box.add_child(gl)
		else:
			var pl := Label.new()
			pl.name = "ArcAskProse"
			pl.text = str(ln.get("sentence", ""))
			pl.add_theme_font_size_override("font_size", 11)
			pl.add_theme_color_override("font_color", Color(0.78, 0.82, 0.70, 0.95))
			pl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_arc_detail_box.add_child(pl)
	if _arc_inspect_open:
		var extra := _arc_inspect_text(it)
		if extra != "":
			var panel := PanelContainer.new()
			panel.name = "ArcInspect"
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.06, 0.09, 0.08, 0.92)
			sb.border_color = UIStyleFactory.COLOR_ACCENT_GOLD
			sb.set_border_width_all(1)
			sb.set_corner_radius_all(3)
			sb.content_margin_left = 8
			sb.content_margin_right = 8
			sb.content_margin_top = 6
			sb.content_margin_bottom = 6
			panel.add_theme_stylebox_override("panel", sb)
			var body := Label.new()
			body.text = extra
			body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			body.add_theme_font_size_override("font_size", 12)
			body.add_theme_color_override("font_color", Color(0.88, 0.90, 0.82, 0.95))
			panel.add_child(body)
			_arc_detail_box.add_child(panel)


## The unfolded detail (E, or a row picked on purpose): the hint and, for each end
## condition, its gloss, its formula and where it stands now. Player prose only;
## math_note is the designer's note and never shown (lost-lamb, wave 4).
func _arc_inspect_text(it: Dictionary) -> String:
	var q: Dictionary = it.get("q", {})
	var qm = _arc_quest_manager()
	var lines: Array[String] = []
	var hint := str(q.get("tutorial_hint", q.get("hint", ""))).strip_edges()
	if hint != "":
		lines.append(hint)
	for p in q.get("state_predicates", []):
		if not (p is Dictionary):
			continue
		lines.append("· %s" % PredicateGloss.summary(p, qm))
		lines.append("    %s" % PredicateGloss.formula(p, qm))
		if not bool(it.get("ready", false)):
			var now_str := PredicateGloss.live(p, qm)
			if now_str != "":
				lines.append("    • " + now_str)
	return "\n".join(lines)


## The footer: the verbs the selected row has, labelled with the keymap's keys, each a
## target; with nothing selected, where the rest of the story is.
func _make_arc_footer() -> Control:
	var box := HBoxContainer.new()
	box.name = "ArcFooter"
	box.add_theme_constant_override("separation", 12)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	var kind := _selected_arc_kind()
	if kind == "offered":
		var accept_lbl := Label.new()
		accept_lbl.name = "ArcFooterAccept"
		accept_lbl.text = _verb_cue("accept", "Accept")
		accept_lbl.add_theme_font_size_override("font_size", 13)
		accept_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_ACCENT_GOLD)
		ClickWire.attach(accept_lbl, func() -> void: handle_action(_verb_key("accept")))
		box.add_child(accept_lbl)
		call_deferred("_start_hint_pulse", accept_lbl)
		var dismiss_lbl := Label.new()
		dismiss_lbl.name = "ArcFooterDismiss"
		dismiss_lbl.text = _verb_cue("dismiss", "Dismiss")
		dismiss_lbl.add_theme_font_size_override("font_size", 11)
		dismiss_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_MUTED)
		ClickWire.attach(dismiss_lbl, func() -> void: handle_action(_verb_key("dismiss")))
		box.add_child(dismiss_lbl)
	elif kind == "ready":
		var claim_lbl := Label.new()
		claim_lbl.name = "ArcFooterClaim"
		claim_lbl.text = _verb_cue("claim", "Claim")
		claim_lbl.add_theme_font_size_override("font_size", 13)
		claim_lbl.add_theme_color_override("font_color", UIStyleFactory.COLOR_ACCENT_GOLD)
		ClickWire.attach(claim_lbl, func() -> void: handle_action(_verb_key("claim")))
		box.add_child(claim_lbl)
		call_deferred("_start_hint_pulse", claim_lbl)
	elif kind == "held":
		box.add_child(_make_muted_label("the work is on the field  ·  tap the light to go there", 11))
	elif kind == "ahead":
		box.add_child(_make_muted_label("a door ahead  ·  dark until it opens", 11))
	else:
		var n := IntroVoice.remembered_count()
		var remembered := ("%d beats remembered — %s [%s]" % [n, SurfaceRooms.NAME_STORY, SurfaceRooms.KEY_STORY]) if n > 0 else "pick a row"
		box.add_child(_make_muted_label(remembered, 13))
	return box


func _make_arc_chapter_header() -> Control:
	var lbl := _make_muted_label(_current_chapter_label(), 12)
	lbl.add_theme_color_override("font_color", Color(0.78, 0.72, 0.45, 0.95))
	return lbl

## Current chapter — StoryAtlas's contiguous-prefix current act, NOT max act
## fired: act-5's second_loop needs only an act-1 flag, so a player who closed
## a second loop in act 2 used to read "Chapter IV" here (act inflation).
func _current_chapter_label() -> String:
	return IntroVoice.chapter_line()


func _arc_overlay_manager():
	var shell = InstrumentLocator.resolve_player_shell(self)
	if shell != null and "overlay_manager" in shell:
		return shell.overlay_manager
	return null


## A held charge that is not ready: the work is elsewhere. A market-shaped ask goes to
## Commitments, anything else to the biome it names.
func _go_to_the_work() -> void:
	var it := _selected_arc_charge()
	if it.is_empty():
		return
	var q: Dictionary = it["q"]
	var om = _arc_overlay_manager()
	var home := UIProgression.puzzle_home(q)
	if home == "commitments" and om != null and om.has_method("open_board_on_commitments"):
		om.open_board_on_commitments(int(q.get("id", -1)))
	elif om != null and om.has_method("scoot_toward"):
		om.scoot_toward(_charge_biome(q))


func _charge_biome(q: Dictionary) -> String:
	var b := str(q.get("biome", ""))
	if b != "":
		return b
	for p in q.get("state_predicates", []):
		if p is Dictionary and str(p.get("biome", "")) != "":
			return str(p.get("biome", ""))
	return ""


func _start_hint_pulse(node: Control) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node.size != Vector2.ZERO:
		node.pivot_offset = node.size / 2.0
	var tw := node.create_tween()
	tw.set_loops()
	tw.tween_property(node, "scale", Vector2(1.18, 1.18), 0.35) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(node, "scale", Vector2.ONE, 0.45) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## R on the selected row: Accept an offer, Claim a ready charge. A held charge that is
## not ready has no R; the chip says so and a direct call speaks.
func _act_selected_arc() -> void:
	match _selected_arc_kind():
		"offered":
			_accept_selected_arc()
		"ready", "held":
			_claim_selected_charge()
		_:
			RefusalVoice.note("pick a charge first — G H J K L ; selects a row, then %s" % _verb_cue("accept", "Accept"))


## Accept the selected offer into the held charges (R). Without this, arc offers could
## only be dismissed, never worked on — they would dead-end.
func _accept_selected_arc() -> void:
	var qm = _arc_quest_manager()
	if qm == null:
		return
	var it := _selected_arc_charge()
	if it.is_empty():
		RefusalVoice.note("pick a door first — G H J K L ; selects a row, then Accept [R]")
		return
	if bool(it.get("dark", false)):
		RefusalVoice.note("not open yet — a door ahead has nothing to accept")
		return
	if bool(it.get("held", false)):
		RefusalVoice.note("already yours — nothing to accept; Claim [R] works on a ready charge")
		return
	var data: Dictionary = it["q"]
	if qm.has_method("accept_quest") and qm.accept_quest(data):
		# The accepted offer may reshuffle the rows, and the next door can slide under
		# the cursor so that a second R signs it (masher wave 22, keeper sitting 7).
		# Nothing is selected after an accept.
		_arc_selected_idx = -1
		_arc_inspect_open = false
		_refresh_body()
		_declare_tab_actions()


func _acknowledge_selected_arc() -> void:
	var qm = _arc_quest_manager()
	if qm == null:
		return
	var it := _selected_arc_charge()
	if it.is_empty():
		return
	if bool(it.get("dark", false)):
		return
	if bool(it.get("held", false)):
		# Normally unreachable (blank verb chips gate Q off held rows) — speak anyway.
		RefusalVoice.note("held charge — nothing to dismiss; Dismiss works on an offer")
		return
	var qid: int = int(it["q"].get("id", -1))
	if qid >= 0 and qm.has_method("dismiss_story_offer"):
		qm.dismiss_story_offer(qid)
	_arc_selected_idx = -1
	_arc_inspect_open = false
	_refresh_body()
	_declare_tab_actions()


func _claim_selected_charge() -> void:
	var it := _selected_arc_charge()
	if it.is_empty():
		return
	var q: Dictionary = it["q"]
	var qm = _arc_quest_manager()
	if qm == null:
		return
	if str(q.get("status", "")) != "ready":
		RefusalVoice.note("not ready yet — %s" % str(IntroVoice.quest_postcard(q).get("title", "this beat")))
		return
	var ok := false
	if qm.has_method("complete_or_claim"):
		ok = bool(qm.complete_or_claim(int(q.get("id", -1))))
	elif qm.has_method("claim_quest"):
		ok = bool(qm.claim_quest(int(q.get("id", -1))))
	if ok:
		_arc_selected_idx = -1
		_arc_inspect_open = false
	_render_all()


## Mean predicate score of a signed beat (0..1); 1.0 once ready.
func _charge_progress(q: Dictionary) -> float:
	if str(q.get("status", "")) == "ready":
		return 1.0
	var qm = _arc_quest_manager()
	var preds = q.get("state_predicates", [])
	if qm == null or not qm.has_method("evaluate_predicate_score") or not (preds is Array) or preds.is_empty():
		return float(q.get("progress", 0.0))
	var total := 0.0
	for p in preds:
		if p is Dictionary:
			total += clampf(float(qm.evaluate_predicate_score(p)), 0.0, 1.0)
	return total / float(preds.size())


## Mouse parity for A/D paging (wave-3 sensor wall, reconfirmed wave-4: the
## "page N/M · A/D" footer was inert text). Two small clickable glyphs reuse
## the same _on_navigate() the A/D keys already call — one authority, no
## duplicated paging logic. Shared across every tab that pages via A/D (Arc,
## Self, Story, Guide — mouse-only campaign wave 15: Arc alone had this, the
## other three tabs' own _on_navigate() cases were still mouse-unreachable).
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
	page_lbl.name = "NavPagerText"
	page_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(page_lbl)
	var next_lbl := _make_muted_label("▶", 11)
	next_lbl.name = "NavPagerNext"
	ClickWire.attach(next_lbl, _on_navigate.bind(Vector2i(1, 0)))
	row.add_child(next_lbl)
	return row

func _tab_label(tab: int) -> String:
	for entry in TAB_ROW:
		if int(entry.get("tab", -1)) == tab:
			return str(entry.get("name", ""))
	return ""


# =============================================================================
# SURFACE WIRING
# =============================================================================

## Public door for the objective portal (ActFilament tap): land this surface
## on the Arc tab — X → I in one touch. Kept name-stable for has_method checks.
func show_tab_arc() -> void:
	show_tab_named("arc")


## Notification / portal door: land this surface on a named tab
## (self / story / arc / guide). Unknown names keep the current tab.
func show_tab_named(tab_name: String) -> void:
	var t := _tab_for_name(tab_name)
	if t >= 0:
		_show_tab(t)


## "arc" / "charge" / … or the tab's key letter ("Y", "U", …) → Tab, or -1.
func _tab_for_name(tab_name: String) -> int:
	var n := str(tab_name).strip_edges().to_lower()
	for entry in TAB_ROW:
		if n == str(entry.get("frame", "")) or n == str(entry.get("key", "")).to_lower():
			return int(entry.get("tab", -1))
	return -1


func is_on_tab(tab_name: String) -> bool:
	var t := _tab_for_name(tab_name)
	return t >= 0 and _current_tab == t


func _show_tab(tab: int) -> void:
	if _current_tab == tab and frame_id == TAB_TO_FRAME.get(tab, frame_id):
		_render_all()   # re-pressing the open tab re-reads it
		return
	_arc_inspect_open = false
	# Every tab opens on its first page with the first row picked, so a path
	# computed before it opened (SurfaceGraph) still lands on the same row.
	_arc_selected_idx = 0
	_current_tab = tab
	var target_frame: String = TAB_TO_FRAME.get(tab, FRAME_SELF)
	if frame_id != target_frame:
		var prev := frame_id
		frame_id = target_frame
		frame_changed.emit(target_frame, prev)
		_emit_snapshot()
		if tab == Tab.STORY:
			# Reset edge cursor when entering Story; ui_focus stays as last override (or argmax).
			_story_edge_idx = 0
		if tab == Tab.ARC:
			_ensure_arc_signal()  # live-refresh the timeline when a beat fires while open
	if tab == Tab.ARC:
		var shell = InstrumentLocator.resolve_player_shell(self)
		if shell != null and shell.has_method("flatten_toasts_for_home"):
			shell.flatten_toasts_for_home("arc")
	_render_all()


## The page the active tab shows (Guide.gd pages rows from here).
func current_page() -> int:
	if _current_tab == Tab.ARC and _arc_page_node != null and is_instance_valid(_arc_page_node):
		return int(_arc_page_node.page())
	return 0

func _on_frame_changed(new_frame_id: String, _prev_frame_id: String) -> void:
	var target_tab: int = FRAME_TO_TAB.get(new_frame_id, Tab.SELF)
	if _current_tab != target_tab:
		_current_tab = target_tab
		_render_all()

# =============================================================================
# INPUT
# =============================================================================

func _identity_digit_slot(keycode: int) -> int:
	match keycode:
		KEY_1: return 0
		KEY_2: return 1
		KEY_3: return 2
		KEY_4: return 3
		KEY_5: return 4
		KEY_6: return 5
		_: return -1


func _on_unhandled_key(keycode: int, _event: InputEvent) -> bool:
	if TAB_BY_KEYCODE.has(keycode):
		_show_tab(int(TAB_BY_KEYCODE[keycode]))
		return true
	# A/D = step INNER (items/pages within the active tab) — _on_navigate has
	# always implemented this per-tab (Arc paging, Self icon paging, Story
	# crawl, Guide paging) but was never wired to a keypress (wave-3 sensor
	# wall: the Arc tab's own "page 1/11 · A/D" footer did nothing on D).
	if keycode == KEY_A:
		_on_navigate(Vector2i(-1, 0))
		return true
	if keycode == KEY_D:
		_on_navigate(Vector2i(1, 0))
		return true
	var ctrl_item := _item_index_for_keycode(keycode)
	if ctrl_item >= 0:
		_select_item_in_tab(ctrl_item)
		return true
	# Identity-qubit digits (1–6): Story picks which assigned word to
	# express; Self picks which biome qubit to dress. Same map, not the
	# leftover 3-slot [1][2][3] chrome. GHJKL; stay the face labels.
	var digit_slot := _identity_digit_slot(keycode)
	if digit_slot >= 0:
		if _current_tab == Tab.STORY:
			var story_icons: Array = _story_icons()
			if digit_slot < story_icons.size():
				_story_icon_idx = digit_slot
				_refresh_body()
			return true
		if _current_tab == Tab.SELF:
			var farm_self = InstrumentLocator.resolve_active_farm(self)
			var n: int = farm_self.identity_slot_count() if (farm_self != null and farm_self.has_method("identity_slot_count")) else 1
			if digit_slot < n:
				_self_picker_slot = digit_slot
				_refresh_body()
			return true
	if _item_index_for_keycode(keycode) >= 0:
		return true
	for kc in TAB_BY_KEYCODE.keys():
		if kc == keycode:
			return true
	return false

## G H J K L ; pick rows 0-5 (the shared plot ring). This modal surface keeps its
## own 7th row on ' — the gameplay ring no longer owns that key.
func _item_index_for_keycode(keycode: int) -> int:
	if keycode == KEY_APOSTROPHE:
		return ITEM_KEYS.size() - 1
	return InputBindingRegistry.plot_index_for_keycode(keycode, ITEM_KEYS.size())


func _select_item_in_tab(slot: int) -> void:
	match _current_tab:
		Tab.ARC:
			# GHJKL; picks a row of the CURRENT page (A/D pages). Picking shows its
			# detail; only R accepts or claims.
			if _arc_page_node != null and is_instance_valid(_arc_page_node) and slot < MAX_VISIBLE_ITEMS \
					and slot < int(_arc_page_node.rows_on_page()):
				_arc_page_node.select_row(int(_arc_page_node.first_row_of_page()) + slot)
				# The key was pressed on purpose, even when the cursor already sat there.
				_arc_selected_idx = int(_arc_page_node.first_row_of_page()) + slot
				_arc_inspect_open = true
				_arc_page_node.set_cursor_visible(true)
				_fill_arc_detail()
				_declare_tab_actions()
		Tab.GUIDE:
			if slot < GUIDE_ITEMS.size() and _guide_item != slot:
				_guide_item = slot
				_refresh_body()
		Tab.STORY:
			# GHJKL; selects a chatter line — the QERF target.
			var engine = _story_engine()
			if engine == null:
				return
			var chatter: Array = _story_lines(engine)
			if slot < chatter.size() and _story_chatter_idx != slot:
				_story_chatter_idx = slot
				_refresh_body()
		Tab.SELF:
			# GHJKL; moves the picker cursor over visible known_icons.
			var farm = InstrumentLocator.resolve_active_farm(self)
			if farm == null:
				return
			var icons: Array = farm.get_known_icons()
			if icons.is_empty():
				return
			var page_size := ITEM_KEYS.size()
			var target := _self_picker_page * page_size + slot
			if target < icons.size() and _self_picker_icon != target:
				_self_picker_icon = target
				_refresh_body()
		_:
			pass

func _on_navigate(direction: Vector2i) -> void:
	# Per KEYBOARD_GRAMMAR.md "Selection layer":
	#   W/S = step OUTER (tabs)
	#   A/D = step INNER (items / pages within active tab)
	if direction.y != 0:
		var order: Array = []
		for entry in TAB_ROW:
			order.append(int(entry.get("tab", 0)))
		var at := maxi(0, order.find(_current_tab))
		_show_tab(int(order[wrapi(at + signi(direction.y), 0, order.size())]))
		return
	if direction.x == 0:
		return
	var step: int = signi(direction.x)
	match _current_tab:
		Tab.STORY:
			# Story crawl walks parent/child along graph topology.
			_story_crawl(step)
		Tab.SELF:
			# Page through known_icons (6 per page).
			var farm = InstrumentLocator.resolve_active_farm(self)
			if farm == null:
				return
			var icons: Array = farm.get_known_icons()
			if icons.is_empty():
				return
			var page_size := ITEM_KEYS.size()
			var max_page: int = max(0, int(float(icons.size() - 1) / float(page_size)))
			_self_picker_page = clampi(_self_picker_page + step, 0, max_page)
			_self_picker_icon = clampi(_self_picker_icon, _self_picker_page * page_size, mini((_self_picker_page + 1) * page_size, icons.size()) - 1)
			_refresh_body()
		Tab.GUIDE:
			_guide_item = wrapi(_guide_item + step, 0, GUIDE_ITEMS.size())
			_refresh_body()
		Tab.ARC:
			# Page the six-row window; the selection follows onto the new page so
			# GHJKL; and QER always act on something visible.
			if _arc_page_node != null and is_instance_valid(_arc_page_node):
				_arc_page_node.step_page(step)
		_:
			pass

# =============================================================================
# SURFACE CONTRACT
# =============================================================================

func get_visible_data() -> Dictionary:
	var payload: Dictionary = {
		"tab": _current_tab,
		"frame_label": _tab_label(_current_tab),
		"guide_section": str(GUIDE_ITEMS[_guide_item].get("id", "")) if _current_tab == Tab.GUIDE else "",
	}
	return payload

func get_transitions() -> Array:
	return [
		{"surface_id": "farm", "reason": "return to invoking surface"},
	]
