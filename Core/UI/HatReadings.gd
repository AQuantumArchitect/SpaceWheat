class_name HatReadings
extends Object

## The bottom strip reading: one line of the glyph language saying what the worn hat cares
## about. ToolConfig names a reading id on every hat ("reading"); this file resolves the id,
## never the hat. Every line is composed by Core/Story/GlyphLanguage.gd. Only looks: nothing
## here creates, spends or measures. What is not measured is dark. In the past a register
## reads what the record held at the playhead, and is dark where the record holds no row.
##
##   focus   the graph you stand in, then the focused register
##   marks   the graph, then each marked register, at most MARK_LIMIT
##   words   how many words you know
##   deals   how many deals and channels you hold
##   story   how many story beats are remembered

const GlyphLanguage = preload("res://Core/Story/GlyphLanguage.gd")

const MARK_LIMIT := 6


static func line(reading: String, ctx) -> String:
	if ctx == null:
		return ""
	match reading:
		"focus":
			return _graph_line(ctx, [ctx.qubit_index] if ctx.has_focused_qubit() else [],
					[ctx.qubit_index] if ctx.register_bound else [])
		"marks":
			var ids: Array = []
			var attended: Array = []
			for mark in ctx.marked.slice(0, MARK_LIMIT):
				ids.append(int(mark.register_id))
				if bool(mark.attended):
					attended.append(int(mark.register_id))
			return _graph_line(ctx, ids, attended)
		"words":
			return _ledger_line("words", "🔤",
					ctx.farm.known_icons.size() if ctx.farm != null else null)
		"deals":
			return _ledger_line("deals", "🤝", _held_deals(ctx))
		"story":
			return _ledger_line("story", "🗞",
					ctx.farm.story_flags_fired.size() if ctx.farm != null else null)
	return ""


## The scope of the graph stood in, then `register_ids`: an attended one with its north
## population, any other as the dark pole pair. No register: the scope alone.
static func _graph_line(ctx, register_ids: Array, attended: Array) -> String:
	var qc = ctx.quantum_computer
	if qc == null or qc.register_map == null:
		return ""
	var pairs: Array = []
	for q in range(int(qc.register_map.num_qubits)):
		var axis: Dictionary = qc.register_map.axis(q)
		pairs.append([str(axis.get("north", "")), str(axis.get("south", ""))])
	var scope := GlyphLanguage.biome_scope(str(ctx.cost_target.get("target_biome", "")), pairs)
	var past: bool = ctx.farm != null and ctx.farm.is_past()
	var recorded := _recorded_p0(ctx) if past else {}
	var lit: Array = []
	var darks: Array = []
	for q in register_ids:
		if q < 0 or q >= pairs.size():
			continue
		var p = null
		if past:
			p = recorded.get(pairs[q])
		elif q in attended and qc.density_matrix != null:
			p = qc.get_marginal(q, 0)
		if p == null:
			darks.append(pairs[q][0] + pairs[q][1])
		else:
			lit.append({"glyph": pairs[q][0], "p": p})
	if lit.is_empty() and darks.is_empty():
		return scope
	return str(GlyphLanguage.compose(scope, lit, darks, []).sentence)


## [north, south] -> the north population the record holds for that pair at the playhead,
## in the graph stood in. A row is its pair of poles, as the field's past face reads it.
static func _recorded_p0(ctx) -> Dictionary:
	var history = ctx.farm.time_history
	var rows: Dictionary = history.rows_at(
			str(ctx.cost_target.get("target_biome", "")), history.playhead_s)
	var out := {}
	for row in rows.values():
		out[[str(row.north), str(row.south)]] = float(row.p0)
	return out


## `ledger/<name>@tag  <n><unit>`; a count nobody can take is written `?<unit>`.
static func _ledger_line(ledger_name: String, unit: String, n) -> String:
	return GlyphLanguage.CLAUSE_SEP.join(PackedStringArray([
			GlyphLanguage.ledger_scope(ledger_name, [unit]), GlyphLanguage.count(unit, n)]))


## The held rows of the Deals page: market holds and the merchant channels that flow.
## Null (dark) when there is no quest manager to ask.
static func _held_deals(ctx):
	if ctx.quest_manager == null:
		return null
	var n: int = ctx.quest_manager.commitment_quests().size()
	if ctx.farm != null and ctx.farm.market_lattice != null:
		n += ctx.farm.market_lattice.get_channels().size()
	return n
