class_name ActionCostRuntime
extends RefCounted

## ActionCostRuntime - shared runtime cost surface resolver.
##
## Centralizes economy lookup and action/cost preflight+commit logic so
## UI, instrument, and headless action call sites use one path.


const LindbladHandler = preload("res://Core/Instrumentation/Handlers/LindbladHandler.gd")


static func resolve_economy(source):
	if not source:
		return null
	if source is Object:
		# Already an economy-like object.
		if source.has_method("get_action_cost") or source.has_method("get_overridden_action_cost"):
			return source
		# Farm-like object with `.economy`.
		if source.has_method("get"):
			var object_economy = source.get("economy")
			if object_economy:
				return object_economy
	elif source is Dictionary:
		var dict_economy = source.get("economy", null)
		if dict_economy:
			return dict_economy
	return null


static func get_action_cost(source, action_name: String, context: Dictionary = {}) -> Dictionary:
	var economy = resolve_economy(source)
	if economy:
		if economy.has_method("get_action_cost"):
			return economy.get_action_cost(action_name, context)
		if economy.has_method("get_overridden_action_cost"):
			return economy.get_overridden_action_cost(action_name, context)
	return EconomyConstants.get_action_cost(action_name, context)


# Targeted quotes use the same register binding and live price inputs as dispatch.
# Calls without a target still expose the economy's action schedule.
static func get_target_action_cost(farm, action_name: String, target: Dictionary) -> Dictionary:
	if target.is_empty():
		return get_action_cost(farm, action_name)
	action_name = EconomyConstants.normalize_action_id(action_name)
	var pos: Vector2i = target["target_position"]
	match action_name:
		"attend":
			var name := str(target.get("target_biome", ""))
			var biome = farm.grid.get_biome(name) if farm.grid else null
			var pool = farm.terminal_pool
			if not biome or not pool or pos == GridSentinel.INVALID_POSITION:
				return {}
			if not pool.get_unbound_terminal() or pool.is_register_bound(pos.x, name):
				return {}
			if biome.quantum_computer and biome.quantum_computer.register_map \
					and pos.x >= biome.quantum_computer.register_map.num_qubits:
				return {}
		"pop", "measure":
			var plot = farm.grid.get_plot(target.get("cursor_position", pos)) if farm.grid else null
			var terminal = plot.terminal if plot else null
			if not terminal:
				return {}
			if action_name == "pop" and not terminal.has_banked():
				return {}
			if action_name == "measure" and not terminal.can_measure():
				return {}
		"plant", ActionIds.SPARK_NORTH, ActionIds.SPARK_SOUTH, ActionIds.LINDBLAD_PUMP, ActionIds.LINDBLAD_DRAIN:
			var biome = farm.grid.get_biome_for_plot(pos) if farm.grid else null
			if not biome or not biome.quantum_computer:
				return {}
			if action_name != "plant" and not biome.quantum_computer.is_open_here():
				return {}
			if action_name == ActionIds.LINDBLAD_PUMP or action_name == ActionIds.LINDBLAD_DRAIN:
				return LindbladHandler.channel_cost(farm, biome, pos, action_name, str(target.get("channel_kind", "damp")))
			return get_action_cost(farm, action_name,
				LindbladHandler.spark_context(farm, pos, 1 if action_name == ActionIds.SPARK_SOUTH else 0))
	return get_action_cost(farm, action_name)


## Full price at this instant, before any target spends or pays out. Never move
## the cursor to quote a plot. A batch can have more targets than free probes.
static func quote_batch(farm, action_name: String, positions: Array, channel_kind: String = "damp") -> Dictionary:
	var total := {}
	var quote := {"cost": total, "available": false}
	if not farm or not farm.grid or positions.is_empty() or action_name == "":
		return quote
	var attending := action_name == "attend"
	var free := int(farm.terminal_pool.get_unbound_count()) if attending and farm.terminal_pool else 0
	var eligible := false
	for pos in positions:
		if attending and free == 0:
			break
		if not ActionValidator.can_execute_action_name(action_name, farm, [pos], pos):
			continue
		var target := {"target_position": pos, "cursor_position": pos, "channel_kind": channel_kind}
		if attending:
			var binding := PlotRegisterResolver.resolve(farm, pos)
			if binding.register_id < 0:
				continue
			if farm.terminal_pool.is_register_bound(binding.register_id, binding.biome_name):
				# A held plot in fog can be re-seated without buying another probe.
				eligible = eligible or not farm.is_plot_revealed(pos)
				continue
			target["target_biome"] = binding.biome_name
			free -= 1
		eligible = true
		var cost := get_target_action_cost(farm, action_name, target)
		for emoji in cost:
			var units := int(round(float(cost[emoji])))
			if units > 0:
				total[emoji] = int(total.get(emoji, 0)) + units
	quote.available = eligible and bool(preflight_cost(farm, total).get("ok", false))
	return quote


static func preflight_action(source, action_name: String, context: Dictionary = {}, allow_missing_economy: bool = false) -> Dictionary:
	var economy = resolve_economy(source)
	if not economy:
		return {"ok": true, "cost": {}} if allow_missing_economy else {"ok": false, "error": "no_economy"}
	if economy.has_method("preflight_action"):
		return economy.preflight_action(action_name, context)
	return EconomyConstants.preflight_action(action_name, economy, context)


static func preflight_cost(source, cost: Dictionary, allow_missing_economy: bool = false) -> Dictionary:
	var economy = resolve_economy(source)
	if not economy:
		return {"ok": true, "cost": {}} if allow_missing_economy else {"ok": false, "error": "no_economy"}
	if economy.has_method("preflight_cost"):
		return economy.preflight_cost(cost)
	return EconomyConstants.preflight_cost(cost, economy)


static func commit_cost(source, cost: Dictionary, reason: String = "", allow_missing_economy: bool = false) -> bool:
	var economy = resolve_economy(source)
	if not economy:
		return allow_missing_economy
	if economy.has_method("commit_cost"):
		return bool(economy.commit_cost(cost, reason))
	return EconomyConstants.commit_cost(cost, economy, reason)


static func commit_action(source, action_name: String, context: Dictionary = {}, reason: String = "", allow_missing_economy: bool = false) -> bool:
	var economy = resolve_economy(source)
	if not economy:
		return allow_missing_economy
	if economy.has_method("commit_action"):
		return bool(economy.commit_action(action_name, context, reason))
	return EconomyConstants.commit_action(action_name, economy, context, reason)


static func get_max_biome_qubits(source) -> int:
	var economy = resolve_economy(source)
	if economy and economy.has_method("get_max_biome_qubits"):
		return int(economy.get_max_biome_qubits())
	return EconomyConstants.get_max_biome_qubits(economy)
