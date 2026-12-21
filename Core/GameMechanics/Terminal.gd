class_name Terminal
extends RefCounted


## Terminal - Generic probe into the quantum soup (v2 Architecture)
##
## Replaces coordinate-based FarmPlot with ID-based binding to Registers.
## Terminals are probes that bind to registers in a biome's quantum bath.
##
## One attention state: a plot is attended or it is not. Attended means a probe
## is bound to it (`is_bound`). The bank (`strikes`) is separate.
##
## Lifecycle:
##   1. UNATTENDED: Terminal exists but is not probing anything
##   2. ATTENDED: Terminal bound to a register via ATTEND (F)
##   3. STRIKE (R): collapses the register and banks the harvest; the plot stays
##      attended and can be struck again
##   4. GATHER (Q): pays the bank and releases the probe -> UNATTENDED
##
## Terminology:
##   Terminal = Player-facing "Plot" (generic hardware port)
##   Register = DualEmojiQubit within a biome's quantum bath

signal state_changed(terminal: Terminal)
signal bound(register_id: int, biome_name: String)
signal unbound()

## Unique identifier for this terminal (e.g., "T_01", "T_02")
var terminal_id: String = ""

## Bound register ID (-1 if unbound)
var bound_register_id: int = -1

## Name of the biome this terminal is probing (decoupled from object reference)
var bound_biome_name: String = ""

## Current emoji being displayed (from register or measurement outcome)
var current_emoji: String = ""

## North/South emoji pair from bound register
var north_emoji: String = ""
var south_emoji: String = ""

## Attended = bound. There is no third state.
var is_bound: bool = false

## True when the chart of an icon holds this probe on the register the icon
## hangs from, so the inside always has a reading from its parent. Derived by
## Farm.hold_chart_probe on every chart, never saved. Gather and Reap pay the
## bank and leave a held probe on; only Cull (a release) lets it go.
var held_by_chart: bool = false

## Grid position where this terminal's bubble is displayed
## Set when ATTEND places the bubble, cleared when the probe is released
var grid_position: Vector2i = GridSentinel.INVALID_POSITION

## The harvest banked by strikes on this plot, waiting for Q: one entry per
## strike, {resource, amount, probability}. A strike collapses the qubit and
## banks what it paid; the plot stays attended, so R can strike again (the
## Hamiltonian re-spreads the state while anything is attended; waiting pays
## more). Q pays the bank out without touching rho and releases the probe.
## When no plot anywhere is attended the world is dormant: the batcher stops
## stepping rho (BiomeEvolutionBatcher.is_attention_dormant).
var strikes: Array = []


func _init(id: String = ""):
	terminal_id = id if id else "T_%d" % randi()


## Bind this terminal to a register in a biome.
## biome_name is the canonical runtime key; terminals never hold biome node refs.
func bind_to_register(register_id: int, biome_name: String, emoji_pair: Dictionary = {}) -> void:
	if is_bound:
		push_warning("Terminal %s already bound to register %d" % [terminal_id, bound_register_id])
		return

	bound_register_id = register_id
	bound_biome_name = biome_name  # String, not Node
	is_bound = true
	strikes.clear()

	# Store emoji pair if provided
	if emoji_pair.has("north"):
		north_emoji = emoji_pair["north"]
	if emoji_pair.has("south"):
		south_emoji = emoji_pair["south"]

	# Set current emoji to north (default display before measurement)
	current_emoji = north_emoji if north_emoji else "?"

	bound.emit(register_id, biome_name)
	state_changed.emit(self)


## Unbind this terminal from its register
func unbind() -> void:
	if not is_bound:
		return

	var _old_register = bound_register_id

	bound_register_id = -1
	bound_biome_name = ""
	is_bound = false
	held_by_chart = false
	strikes.clear()
	current_emoji = ""
	north_emoji = ""
	south_emoji = ""
	grid_position = GridSentinel.INVALID_POSITION

	unbound.emit()
	state_changed.emit(self)


## Reset terminal to initial state (full cleanup)
func reset() -> void:
	unbind()


## Get current state as dictionary (for serialization/debugging)
func get_state() -> Dictionary:
	return {
		"terminal_id": terminal_id,
		"is_bound": is_bound,
		"bound_register_id": bound_register_id,
		"strikes": strikes.duplicate(true),
		"current_emoji": current_emoji,
		"north_emoji": north_emoji,
		"south_emoji": south_emoji,
		"biome_name": bound_biome_name
	}


## Get the emoji that should be displayed
func get_display_emoji() -> String:
	if is_bound:
		return current_emoji if current_emoji else "?"
	return ""


## Get the emoji pair for this terminal's bound register
func get_emoji_pair() -> Dictionary:
	return {"north": north_emoji, "south": south_emoji}


## Get complete binding information for queries
func get_binding_info() -> Dictionary:
	return {
		"is_bound": is_bound,
		"register_id": bound_register_id,
		"biome_name": bound_biome_name,
		"grid_position": grid_position,
		"emoji_pair": get_emoji_pair()
	}


## Check if this terminal can be used for ATTEND action
func can_attend() -> bool:
	return not is_bound


## Check if this terminal can be used for STRIKE (measure): any attended plot.
func can_measure() -> bool:
	return is_bound


## Bank one strike's harvest on this plot (see `strikes`).
func bank_strike(resource: String, amount: int, probability: float) -> void:
	strikes.append({"resource": resource, "amount": amount, "probability": probability})
	current_emoji = resource
	state_changed.emit(self)


func has_banked() -> bool:
	return not strikes.is_empty()


## {emoji: total} waiting for Q.
func banked_totals() -> Dictionary:
	var out := {}
	for s in strikes:
		out[str(s.get("resource", ""))] = int(out.get(str(s.get("resource", "")), 0)) + int(s.get("amount", 0))
	return out


## Q is available on any attended plot: with a bank it pays, without one it
## only lets the plot go.
func can_pop() -> bool:
	return is_bound


## Validate that terminal state is internally consistent
## Returns error message if invalid state detected, empty string if valid
func validate_state() -> String:
	if not is_bound:
		# Unattended: no register, no biome, no bank.
		if bound_register_id != -1:
			return "INVALID: unbound but has register_id"
		if bound_biome_name != "":
			return "INVALID: unbound but has biome name"
		return ""

	if bound_register_id < 0:
		return "INVALID: bound but register_id invalid"
	if bound_biome_name == "":
		return "INVALID: bound but no biome name"
	if north_emoji.is_empty() or south_emoji.is_empty():
		return "INVALID: bound but no emojis set"
	return ""


## String representation for debugging
func _to_string() -> String:
	if not is_bound:
		return "Terminal[%s]: UNATTENDED" % terminal_id
	return "Terminal[%s]: ATTENDED(reg=%d, %s/%s, bank=%d)" % [terminal_id, bound_register_id, north_emoji, south_emoji, strikes.size()]
