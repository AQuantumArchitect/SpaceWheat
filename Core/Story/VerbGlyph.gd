extends RefCounted

## VerbGlyph — each ToolConfig verb as a glyph-language form (docs/GLYPH_LANGUAGE.md §13).
##
## Pure and static: a table and a few string builders, no state, no scene tree, no
## cost table. A verb is an edge of the cube (an operator `|result⟩⟨ask|`) when it acts
## on the selected plot's register; every other verb (attend, pause, inspect, the
## ledgers, biome lifecycle, time) is shown as its icon and name and is marked
## non-operator here. The cost is NOT computed here: the caller hands in the cost the
## game charges (ActionCostRuntime, via the chip projection), so what is shown is what
## is charged.
##
## Spellings (N and S are the poles of the selected plot's register):
##
##   measure (Strike)   |N S⟩⟨N S|      the projector family: the outcome is Born-drawn,
##                                      so it is not known before the act. Both poles
##                                      stand on both sides: one of |N⟩⟨N| or |S⟩⟨S|.
##   pop (Gather)       |3🌾⟩⟨🌾|      the banked pole goes in, what the bank pays comes
##                                      out, count exact (the bank is credited as is).
##                                      Nothing banked: |?N ?S⟩⟨N S|, count dark.
##   hadamard           |N S⟩⟨N|        a pole goes in, a superposition of both comes out.
##                                      The grammar has no superposition form, so the
##                                      result lists both poles.
##   rotate_up/down     |N⟩⟨S| / |S⟩⟨N|  the edge it leans along (the bit flip d12). Any axis:
##                                      the axis is the hat's mode, and a Z turn moves
##                                      phase, not population; the edge is the family.
##   spark_north/south, pump/drain
##                      |N⟩⟨S| / |S⟩⟨N|  the Lindblad jump operators, literally. Dephase
##                                      export moves phase only; it keeps the drain edge.
##
## No plot selected (the NULL start, focus -1): the poles are unknown. An operator side
## cannot hold a bare `?` in the reference grammar, so the unknown pole is written ❓
## (a glyph of its own, nobody's pole): `|❓⟩⟨❓|`. The chip reads as unavailable.

const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")
const ToolConfig := preload("res://Core/GameState/ToolConfig.gd")

const UNKNOWN_POLE := "❓"
const OPERATOR := "operator"
const NON_OPERATOR := "non_operator"

## kind: operator | non_operator.
## plot: true when the verb acts on the SELECTED plot (so it reads unavailable with none).
## form: for an operator, which spelling _operator_text builds.
const TABLE := {
	# Ace
	"measure": {"kind": OPERATOR, "plot": true, "form": "projector"},
	"pop": {"kind": OPERATOR, "plot": true, "form": "gather"},
	"attend": {"kind": NON_OPERATOR, "plot": true},
	"regress": {"kind": NON_OPERATOR, "plot": false},
	"fast_forward": {"kind": NON_OPERATOR, "plot": false},
	"pause": {"kind": NON_OPERATOR, "plot": false},
	"reap": {"kind": NON_OPERATOR, "plot": false},
	# Druid
	"hadamard": {"kind": OPERATOR, "plot": true, "form": "superpose"},
	"rotate_up": {"kind": OPERATOR, "plot": true, "form": "edge_north"},
	"rotate_down": {"kind": OPERATOR, "plot": true, "form": "edge_south"},
	# Spark and Merchant (Lindblad)
	"spark_north": {"kind": OPERATOR, "plot": true, "form": "edge_north"},
	"spark_south": {"kind": OPERATOR, "plot": true, "form": "edge_south"},
	"pump": {"kind": OPERATOR, "plot": true, "form": "edge_north"},
	"drain": {"kind": OPERATOR, "plot": true, "form": "edge_south"},
	"read_price": {"kind": NON_OPERATOR, "plot": true},
	"settle": {"kind": NON_OPERATOR, "plot": true},
	"jolt_inspect": {"kind": NON_OPERATOR, "plot": true},
	# Spark bridges
	"bridge_fuse": {"kind": NON_OPERATOR, "plot": true},
	"bridge_inspect": {"kind": NON_OPERATOR, "plot": true},
	"bridge_anchor": {"kind": NON_OPERATOR, "plot": true},
	"bridge_braid": {"kind": NON_OPERATOR, "plot": true},
	# Icon
	"remove_icon": {"kind": NON_OPERATOR, "plot": true},
	"inspect_qubit": {"kind": NON_OPERATOR, "plot": false},
	"inject_icon": {"kind": NON_OPERATOR, "plot": true},
	"incorporate_icon": {"kind": NON_OPERATOR, "plot": true},
	"toggle_berry_track": {"kind": NON_OPERATOR, "plot": true},
	"unmark_reference": {"kind": NON_OPERATOR, "plot": false},
	"interfere": {"kind": NON_OPERATOR, "plot": false},
	"mark_reference": {"kind": NON_OPERATOR, "plot": true},
	"mirror_noop": {"kind": NON_OPERATOR, "plot": false},
	# Captain
	"remove_biome": {"kind": NON_OPERATOR, "plot": false},
	"forecast_biome_discovery": {"kind": NON_OPERATOR, "plot": false},
	"discover_biome": {"kind": NON_OPERATOR, "plot": false},
	# Operator hat
	"remove_gates": {"kind": NON_OPERATOR, "plot": true},
	"inspect": {"kind": NON_OPERATOR, "plot": true},
	"build_gate": {"kind": NON_OPERATOR, "plot": true},
	"gauge_fix": {"kind": NON_OPERATOR, "plot": false},
	"wilson_inspect": {"kind": NON_OPERATOR, "plot": false},
	"gauge_flip": {"kind": NON_OPERATOR, "plot": true},
	"gauge_scramble": {"kind": NON_OPERATOR, "plot": false},
	# A chip with no verb behind it (Ace's Pause, the locked Merchant R)
	"": {"kind": NON_OPERATOR, "plot": false},
}


static func entry(action: String) -> Dictionary:
	return TABLE.get(action, {"kind": NON_OPERATOR, "plot": false})


static func has_entry(action: String) -> bool:
	return TABLE.has(action)


static func is_operator(action: String) -> bool:
	return str(entry(action).get("kind", NON_OPERATOR)) == OPERATOR


## True when the verb needs a selected plot and none is selected (poles unknown).
static func is_unavailable(action: String, poles: Array) -> bool:
	return bool(entry(action).get("plot", false)) and not poles_known(poles)


static func poles_known(poles: Array) -> bool:
	return poles.size() >= 2 and str(poles[0]) != "" and str(poles[1]) != ""


## Every action id ToolConfig can put on a chip: the verb, the Shift verb, the Ctrl+Shift verb.
static func tool_config_verbs() -> Array:
	var seen := {}
	var out: Array = []
	var frames: Dictionary = ToolConfig.ARCHETYPE_FRAMES
	for frame_id in frames:
		for mode_id in frames[frame_id].get("actions", {}):
			var slots = frames[frame_id]["actions"][mode_id]
			if not (slots is Dictionary):
				continue
			# Modes hold {Q,E,R,F: info}; a frame may hold the slots directly.
			var infos: Array = []
			if slots.has("action"):
				infos.append(slots)
			else:
				for key in slots:
					infos.append(slots[key])
			for info in infos:
				if not (info is Dictionary):
					continue
				for field in ["action", "shift_action", "ctrl_shift_action"]:
					if info.has(field):
						var v := str(info[field])
						if not seen.has(v):
							seen[v] = true
							out.append(v)
	return out


# --- the strings ---------------------------------------------------------------

static func _pole_pair(poles: Array) -> Array:
	if poles_known(poles):
		return [GlyphLanguage.canonical(str(poles[0])), GlyphLanguage.canonical(str(poles[1]))]
	return [UNKNOWN_POLE, UNKNOWN_POLE]


## Distinct glyphs, in order: with no plot, both poles are ❓ and the list is one.
static func _glyphs(items: Array) -> Array:
	var out: Array = []
	for g in items:
		if not (g in out):
			out.append(g)
	return out


## The operator for a verb, "" for a non-operator one. bank is {emoji: n} of what the
## selected plot has banked ({} when nothing, or unknown).
static func operator_text(action: String, poles: Array = [], bank: Dictionary = {}) -> String:
	var e := entry(action)
	if str(e.get("kind", NON_OPERATOR)) != OPERATOR:
		return ""
	var p := _pole_pair(poles)
	var n: String = p[0]
	var s: String = p[1]
	var both := _glyphs([n, s])
	match str(e.get("form", "")):
		"projector":
			return GlyphLanguage.operator(both, both)
		"gather":
			var banked: Dictionary = {}
			if poles_known(poles):
				for g in bank:
					if int(bank[g]) > 0:
						banked[GlyphLanguage.canonical(str(g))] = int(bank[g])
			if not banked.is_empty():
				return GlyphLanguage.operator(banked, banked.keys())
			var dark: Dictionary = {}
			for g in both:
				dark[g] = null
			return GlyphLanguage.operator(dark, both)
		"superpose":
			return GlyphLanguage.operator(both, n)
		"edge_north":
			return GlyphLanguage.operator(n, s)
		"edge_south":
			return GlyphLanguage.operator(s, n)
	return ""


## A cost as counts, sorted by emoji, `last` (if charged) written last. Whole units only;
## a zero is not written.
static func cost_text(cost: Dictionary, last: String = "") -> String:
	var keys: Array = cost.keys()
	keys.sort()
	if last != "" and keys.has(last):
		keys.erase(last)
		keys.append(last)
	var parts: PackedStringArray = []
	for g in keys:
		var amount := float(cost[g])
		if amount == 0.0:
			continue
		parts.append(GlyphLanguage.count(str(g), int(round(amount))))
	return " ".join(parts)


## The chip's glyph string: the operator, then its cost two spaces away. A non-operator
## verb is just its cost (or "" when it is free). Parses with the reference parser.
static func chip_line(action: String, poles: Array = [], cost: Dictionary = {}, bank: Dictionary = {}, last: String = "") -> String:
	var op := operator_text(action, poles, bank)
	var counts := cost_text(cost, last)
	if op == "":
		return counts
	if counts == "":
		return op
	return op + GlyphLanguage.CLAUSE_SEP + counts
