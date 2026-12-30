class_name MacroActions
extends RefCounted

## MacroActions - Façade for world-level structural actions.
##
## Extracts the four structural operations into a single dispatch point so any
## caller (farm input, M overlay, headless runner, tests) can invoke them the
## same way:
##
##   - chart              (open the inside of the icon under the cursor)
##   - cull               (remove the icon under the cursor and close what is inside it)
##   - inject_icon        (grow: add an icon to the graph you stand in)
##
## Thin wrapper around QuantumInstrument.action_* methods — no policy, only
## routing.

const KIND_CHART := "chart"
const KIND_CULL := "cull"
const KIND_INJECT_ICON := "inject_icon"
const KIND_INJECT_ICON_PAIR := "inject_icon_pair"

const KINDS := [
	KIND_CHART,
	KIND_CULL,
	KIND_INJECT_ICON,
	KIND_INJECT_ICON_PAIR,
]


## Is `action_name` a macro/meta action that must route through this module?
static func is_macro_action(action_name: String) -> bool:
	return action_name in KINDS


## Dispatch a macro action against a QuantumInstrument.
##
## args keys (by kind):
##   chart:             biome_name, register_id
##   cull:              biome_name, grid_pos (Vector2i)
##   inject_icon:       biome_name
##   inject_icon_pair:  biome_name, icon {north, south}
##
## Returns the raw instrument result Dictionary (success flag, cost, message).
static func dispatch(instrument, kind: String, args: Dictionary = {}) -> Dictionary:
	if instrument == null:
		return {"success": false, "error": "no_instrument", "message": "No QuantumInstrument provided"}
	match kind:
		KIND_CHART:
			return instrument.action_chart(str(args.get("biome_name", "")), int(args.get("register_id", -1)))
		KIND_CULL:
			var cull_biome: String = args.get("biome_name", "")
			var cull_pos: Vector2i = args.get("grid_pos", Vector2i.ZERO)
			return instrument.action_cull(cull_biome, cull_pos)
		KIND_INJECT_ICON:
			var biome_name: String = args.get("biome_name", "")
			return instrument.action_inject_icon(biome_name)
		KIND_INJECT_ICON_PAIR:
			var biome_name: String = args.get("biome_name", "")
			var icon: Dictionary = args.get("icon", {})
			return instrument.action_inject_icon_pair(biome_name, icon)
		_:
			return {"success": false, "error": "unknown_macro_action", "message": "Unknown macro action: %s" % kind}
