class_name InputBindingRegistry
extends RefCounted

## Shared source of truth for player-facing keyboard bindings.
## Keeps help surfaces and input routers aligned on the same row ontology.

const ACTION_KEYCODES := {
	"Q": KEY_Q,
	"E": KEY_E,
	"R": KEY_R,
	"F": KEY_F,
}

const HAT_KEY_TO_FRAME := {
	"4": "spark", "5": "icon", "6": "merchant", "7": "captain",
	"8": "ace", "9": "operator", "0": "druid",
}

const SUBMODE_KEYS := [KEY_1, KEY_2, KEY_3]

const SURFACE_KEYCODES := {
	"system": KEY_Z, "playthrough": KEY_X, "board": KEY_C, "atlas": KEY_V,
	"microscope": KEY_B, "inspector": KEY_N, "map": KEY_M, "neighborhood_graph": KEY_BRACKETLEFT,
}

const TAB_SLOTS := {
	"self": 0, "arc": 1, "charge": 2, "guide": 3, "story": 4,
	"manifold": 0, "market": 1, "commitments": 2,
	"system_now": 0, "system_save": 1, "system_new": 2, "system_balance": 3, "system_dev": 4,
	"eigenstate": 1,
}

const SPECIAL_KEYCODES := {
	"close": KEY_ESCAPE, "clear_marks": KEY_APOSTROPHE, "cycle_hat": KEY_TAB,
	"clock_slower": KEY_MINUS, "clock_faster": KEY_EQUAL,
	"ring_up": KEY_W, "ring_down": KEY_S, "ring_prev": KEY_A, "ring_next": KEY_D,
	"shift": KEY_SHIFT, "fullscreen": KEY_F11, "postcard": KEY_F12,
	"descend": KEY_BRACKETRIGHT, "reap": KEY_MASK_CTRL | KEY_MASK_SHIFT | KEY_SPACE,
}

const VERB_SLOTS := {
	"gather": "action_q", "refresh": "action_e", "pick_word": "action_e", "superpose": "action_e",
	"strike": "action_r", "incorporate": "action_r", "plant": "action_r", "chart": "action_r",
	"accept": "action_r", "claim": "action_r", "deliver": "action_r",
	"explore": "action_f", "track": "action_f",
	"page_prev": "ring_prev", "page_next": "ring_next", "faster": "clock_faster",
}

const SHIFTED_BINDINGS := {
	"mass_gather": "gather", "mass_strike": "strike", "mass_explore": "explore",
	"resolution_down": "clock_slower", "resolution_up": "clock_faster", "ascend": "descend",
}

static var _key_tokens := RegEx.create_from_string("\\{key:([a-z][a-z0-9_]*)\\}")


## Physical key for a named binding. Optional overrides supply a separate set
## of bindings to a caller without changing the game's defaults.
static func keycode(id: String, overrides: Dictionary = {}) -> int:
	if overrides.has(id):
		return int(overrides[id])
	if VERB_SLOTS.has(id):
		return keycode(VERB_SLOTS[id], overrides)
	if SHIFTED_BINDINGS.has(id):
		return KEY_MASK_SHIFT | keycode(SHIFTED_BINDINGS[id], overrides)
	if SURFACE_KEYCODES.has(id):
		return int(SURFACE_KEYCODES[id])
	if TAB_SLOTS.has(id):
		return keycode("biome_%d" % int(TAB_SLOTS[id]), overrides)
	if id.begins_with("action_"):
		return get_action_keycode(id.trim_prefix("action_").to_upper())
	if id.begins_with("hat_"):
		var label: String = str(HAT_KEY_TO_FRAME.find_key(id.trim_prefix("hat_")))
		return get_keycode_for_label(label)
	var parts := id.rsplit("_", true, 1)
	if parts.size() == 2 and parts[1].is_valid_int():
		var index := int(parts[1])
		match parts[0]:
			"biome":
				return BIOME_ROW_KEYCODES[index] if index in range(BIOME_ROW_KEYCODES.size()) else 0
			"plot":
				return PLOT_ROW_KEYCODES[index] if index in range(PLOT_ROW_KEYCODES.size()) else 0
			"submode":
				return SUBMODE_KEYS[index - 1] if index in range(1, SUBMODE_KEYS.size() + 1) else 0
	return int(SPECIAL_KEYCODES.get(id, 0))


static func key_label(id: String, overrides: Dictionary = {}) -> String:
	match id:
		"plot_row":
			return _row_label("plot", PLOT_ROW_KEYCODES.size() - 1, overrides)
		"biome_row":
			return _row_label("biome", BIOME_ROW_KEYCODES.size(), overrides)
		"ring_nav":
			return key_label("ring_up", overrides) + key_label("ring_prev", overrides) \
					+ key_label("ring_down", overrides) + key_label("ring_next", overrides)
	var code := keycode(id, overrides)
	var base := code & KEY_CODE_MASK
	if base == 0:
		return ""
	var physical_label = KEY_LABEL_TO_KEYCODE.find_key(base)
	var label := str(physical_label) if physical_label != null else OS.get_keycode_string(base as Key)
	if base == KEY_ESCAPE:
		label = "ESC"
	if code & KEY_MASK_SHIFT:
		label = "Shift+" + label
	if code & KEY_MASK_CTRL:
		label = "Ctrl+" + label
	return label


static func _row_label(row: String, size: int, overrides: Dictionary) -> String:
	var labels := PackedStringArray()
	for i in range(size):
		labels.append(key_label("%s_%d" % [row, i], overrides))
	return " ".join(labels)


## Render {key:binding_id} wherever player copy is presented. Templates own
## their punctuation, including any brackets around a key.
static func render(template: String, overrides: Dictionary = {}) -> String:
	if not template.contains("{key:"):
		return template
	var parts := PackedStringArray()
	var cursor := 0
	for token in _key_tokens.search_all(template):
		var label := key_label(token.get_string(1), overrides)
		parts.append(template.substr(cursor, token.get_start() - cursor))
		parts.append(label if not label.is_empty() else token.get_string())
		cursor = token.get_end()
	parts.append(template.substr(cursor))
	return "".join(parts)

const SUBSPACE_KEYS := ["M", ",", ".", "/"]
const QUEST_SLOT_KEYS := ["U", "I", "O", "P"]

const KEY_LABEL_TO_KEYCODE := {
	"T": KEY_T,
	"Y": KEY_Y,
	"U": KEY_U,
	"I": KEY_I,
	"O": KEY_O,
	"P": KEY_P,
	"J": KEY_J,
	"K": KEY_K,
	"L": KEY_L,
	";": KEY_SEMICOLON,
	"'": KEY_APOSTROPHE,
	"H": KEY_H,
	"G": KEY_G,
	"M": KEY_M,
	",": KEY_COMMA,
	".": KEY_PERIOD,
	"/": KEY_SLASH,
	"[": KEY_BRACKETLEFT,
	"]": KEY_BRACKETRIGHT,
	"Tab": KEY_TAB,
	"Space": KEY_SPACE,
	"-": KEY_MINUS,
	"=": KEY_EQUAL,
	# Digit row: sub-mode (1/2/3) + archetype hats (4-0).
	"0": KEY_0, "1": KEY_1, "2": KEY_2, "3": KEY_3, "4": KEY_4,
	"5": KEY_5, "6": KEY_6, "7": KEY_7, "8": KEY_8, "9": KEY_9,
}

const SUBSPACE_ROW := {
	"M": 0,
	",": 1,
	".": 2,
	"/": 3,
}

const BIOME_ACTIONS := ["biome_0", "biome_1", "biome_2", "biome_3", "biome_4", "biome_5"]
const HOMEROW_ACTIONS := ["plot_0", "plot_1", "plot_2", "plot_3", "plot_4", "plot_5"]

# ── Canonical ring keycodes (single source for overlays + Surface) ───────────
# The plot/item ring is G H J K L ; with an optional 7th slot ' (apostrophe) used
# by ControlsOverlay's wider tabs. The biome ring is T Y U I O P. Overlays used to
# each re-hardcode an ITEM_BY_KEYCODE map; they now read these.
const PLOT_ROW_KEYCODES: Array = [KEY_G, KEY_H, KEY_J, KEY_K, KEY_L, KEY_SEMICOLON, KEY_APOSTROPHE]
const BIOME_ROW_KEYCODES: Array = [KEY_T, KEY_Y, KEY_U, KEY_I, KEY_O, KEY_P]

## Index of a plot-ring keycode within the first `slots` positions, or -1.
## `slots` keeps callers honest about their item count (6 = G-; , 7 = + apostrophe),
## so a 6-item menu never treats ' as a phantom 7th selector.
static func plot_index_for_keycode(keycode: int, slots: int = 6) -> int:
	var i: int = PLOT_ROW_KEYCODES.find(keycode)
	return i if (i >= 0 and i < slots) else -1

## The plot-ring keycodes a caller responds to, sliced to its item count.
static func plot_keycodes(slots: int = 6) -> Array:
	return PLOT_ROW_KEYCODES.slice(0, slots)

## Index of a biome-ring keycode (T Y U I O P), or -1.
static func biome_index_for_keycode(keycode: int) -> int:
	return BIOME_ROW_KEYCODES.find(keycode)
const SUBSPACE_ACTIONS := ["subspace_0", "subspace_1", "subspace_2", "subspace_3"]
const TOOL_GROUP_KEYS := ["1", "2", "3", "4"]
const ACTION_KEYS := ["Q", "E", "R", "F"]
const MENU_CONFIRM_KEYCODES := [KEY_Q, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]
const MENU_CANCEL_KEYCODES := [KEY_ESCAPE, KEY_E]
const MENU_MOVE_PREV_KEYCODES := [KEY_UP, KEY_W]
const MENU_MOVE_NEXT_KEYCODES := [KEY_DOWN, KEY_S]
const MENU_PAGE_PREV_KEYCODES := [KEY_PAGEUP, KEY_LEFT, KEY_A, KEY_R]
const MENU_PAGE_NEXT_KEYCODES := [KEY_PAGEDOWN, KEY_RIGHT, KEY_D, KEY_F]
const GLOBAL_BINDINGS := [
	{"binding": "cycle_hat", "label": "Cycle Hat", "description": "Advance the archetype frame"},
	{"binding": "clock_slower", "label": "Time Down", "description": "Slow the active biome's clock"},
	{"binding": "clock_faster", "label": "Time Up", "description": "Speed up the active biome's clock"},
	{"binding": "resolution_down", "label": "Resolution Down", "description": "Use finer substeps with a 10x smaller dt"},
	{"binding": "resolution_up", "label": "Resolution Up", "description": "Use coarser substeps with a 10x larger dt"},
	{"binding": "mass_gather", "label": "Mass Gather", "description": "Gather every bound terminal in the checked set"},
	{"binding": "descend", "label": "Descend", "description": "Enter the focused register's icon world (costs; needs the incorporation gate)"},
	{"binding": "ascend", "label": "Ascend", "description": "Surface one fractal level back toward the world above (free)"},
	{"binding": "fullscreen", "label": "Fullscreen", "description": "Toggle fullscreen / windowed (saved; also System → Balance → Display)"},
	{"binding": "postcard", "label": "Postcard", "description": "Capture the view with the physics watermark + sidecar certificate (user://postcards/)"},
]

const OVERLAY_SHORTCUTS := {
	"escape_menu": [
		{"key": ",", "label": "Volume Down", "description": "Lower music volume while the system menu is open"},
		{"key": ".", "label": "Volume Up", "description": "Raise music volume while the system menu is open"},
		{"key": "/", "label": "Mute", "description": "Toggle music mute while the system menu is open"},
	],
	"balance_workbench": [
		{"key": "T", "label": "Quest Ratio +", "description": "Raise quest reward base ratio in advanced mode"},
		{"key": "Y", "label": "Quest Ratio -", "description": "Lower quest reward base ratio in advanced mode"},
	],
}


static func get_biome_keys() -> Array[String]:
	var keys: Array[String] = []
	for i in range(BIOME_ROW_KEYCODES.size()):
		keys.append(key_label("biome_%d" % i))
	return keys


static func get_plot_keys(slots: int = 6) -> Array[String]:
	var keys: Array[String] = []
	for i in range(clampi(slots, 0, PLOT_ROW_KEYCODES.size())):
		keys.append(key_label("plot_%d" % i))
	return keys


static func get_subspace_keys() -> Array[String]:
	var keys: Array[String] = []
	for key_label in SUBSPACE_KEYS:
		keys.append(key_label)
	return keys


static func get_quest_slot_keys() -> Array[String]:
	var keys: Array[String] = []
	for key_label in QUEST_SLOT_KEYS:
		keys.append(key_label)
	return keys


static func get_biome_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var keys := get_biome_keys()
	for i in range(keys.size()):
		entries.append({
			"key": keys[i],
			"slot": i,
			"label": "Biome Slot %d" % (i + 1),
			"description": "Switch active biome spindle slot"
		})
	return entries


static func get_plot_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var keys := get_plot_keys()
	for i in range(keys.size()):
		entries.append({
			"key": keys[i],
			"slot": i,
			"label": "Plot %d" % (i + 1),
			"description": "Highlight plot and toggle its batch checkbox on repeat press"
		})
	return entries


static func get_subspace_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for key_label in SUBSPACE_KEYS:
		entries.append({
			"key": key_label,
			"slot": int(SUBSPACE_ROW[key_label]),
			"label": "Subspace %d" % (int(SUBSPACE_ROW[key_label]) + 1),
			"description": "Reserved for future subspace navigation"
		})
	return entries


static func get_quest_slot_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for idx in range(QUEST_SLOT_KEYS.size()):
		entries.append({
			"key": QUEST_SLOT_KEYS[idx],
			"slot": idx,
			"label": "Quest Slot %d" % (idx + 1),
			"description": "Direct-select the quest slot in the 2x2 oracle grid"
		})
	return entries


static func get_keycode_for_label(key_label: String) -> int:
	return int(KEY_LABEL_TO_KEYCODE.get(key_label, 0))


## Single source for keycode → label decoding. Built once from KEY_LABEL_TO_KEYCODE
## (digit/punct/row keys) + ACTION_KEYCODES (Q/E/R/F). Replaces the duplicate
## QuantumInstrumentInput._keycode_to_string match table.
static var _keycode_to_label_cache: Dictionary = {}

static func get_label_for_keycode(keycode: int) -> String:
	if _keycode_to_label_cache.is_empty():
		for label in KEY_LABEL_TO_KEYCODE:
			_keycode_to_label_cache[int(KEY_LABEL_TO_KEYCODE[label])] = label
		for label in ACTION_KEYCODES:
			_keycode_to_label_cache[int(ACTION_KEYCODES[label])] = label
	return str(_keycode_to_label_cache.get(keycode, ""))


static func get_action_keycode(action_key: String) -> int:
	return int(ACTION_KEYCODES.get(action_key, 0))


static func is_menu_confirm_key(keycode: int) -> bool:
	return keycode in MENU_CONFIRM_KEYCODES


static func is_menu_cancel_key(keycode: int) -> bool:
	return keycode in MENU_CANCEL_KEYCODES


static func is_menu_move_prev_key(keycode: int) -> bool:
	return keycode in MENU_MOVE_PREV_KEYCODES


static func is_menu_move_next_key(keycode: int) -> bool:
	return keycode in MENU_MOVE_NEXT_KEYCODES


static func is_menu_page_prev_key(keycode: int) -> bool:
	return keycode in MENU_PAGE_PREV_KEYCODES


static func is_menu_page_next_key(keycode: int) -> bool:
	return keycode in MENU_PAGE_NEXT_KEYCODES


static func get_quest_slot_index_for_keycode(keycode: int) -> int:
	for idx in range(QUEST_SLOT_KEYS.size()):
		if get_keycode_for_label(QUEST_SLOT_KEYS[idx]) == keycode:
			return idx
	return -1


static func ensure_inputmap_actions() -> void:
	_ensure_key_actions(BIOME_ACTIONS, BIOME_ROW_KEYCODES)
	_ensure_key_actions(HOMEROW_ACTIONS, plot_keycodes())
	var subspace_codes: Array = []
	for label in SUBSPACE_KEYS:
		subspace_codes.append(get_keycode_for_label(label))
	_ensure_key_actions(SUBSPACE_ACTIONS, subspace_codes)


static func _ensure_key_actions(action_names: Array, keycodes: Array) -> void:
	for idx in range(min(action_names.size(), keycodes.size())):
		var action_name = str(action_names[idx])
		var keycode := int(keycodes[idx])
		if action_name == "" or keycode == 0:
			continue

		if not InputMap.has_action(action_name):
			InputMap.add_action(action_name)

		if _action_has_keycode(action_name, keycode):
			continue

		var event := InputEventKey.new()
		event.keycode = keycode as Key
		InputMap.action_add_event(action_name, event)


static func _action_has_keycode(action_name: String, keycode: int) -> bool:
	for event in InputMap.action_get_events(action_name):
		if event is InputEventKey and event.keycode == keycode:
			return true
	return false


static func get_global_bindings() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for entry in GLOBAL_BINDINGS:
		entries.append(entry.merged({"key": key_label(entry["binding"])}))
	return entries


static func get_overlay_shortcuts(overlay_name: String) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for entry in OVERLAY_SHORTCUTS.get(overlay_name, []):
		entries.append(entry.duplicate(true))
	return entries


static func overlay_has_shortcut(overlay_name: String, keycode: int) -> bool:
	for entry in OVERLAY_SHORTCUTS.get(overlay_name, []):
		if get_keycode_for_label(str(entry.get("key", ""))) == keycode:
			return true
	return false
