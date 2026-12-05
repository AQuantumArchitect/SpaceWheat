extends RefCounted

## Quest planting uses the live register signature. The manual picker also
## offers duplicate axes, which remain legal outside campaign guidance.
static func is_gate(pred: Dictionary) -> bool:
	return str(pred.get("type", "")) == "gate_sequence_contains" \
			and str(pred.get("gate", "")).to_lower() in ["inject_icon", "plant"]


static func resolve(farm, pred: Dictionary, preferred: String = "", fresh: bool = false) -> Dictionary:
	if farm == null or farm.grid == null:
		return {}
	var pinned := str(pred.get("biome", ""))
	var names: Array
	if pinned != "":
		names = [pinned]
	elif str(pred.get("type", "")) == "home_biome_has_emoji":
		names = StapleRescue.home_biomes(farm)
	else:
		names = farm.grid.get_biome_names().duplicate()
	if names.has(preferred):
		names.erase(preferred)
		names.push_front(preferred)

	var atom := str(pred.get("atom", pred.get("emoji", "")))
	var north := str(pred.get("north", ""))
	var south := str(pred.get("south", ""))
	var words: Array = []
	for word in farm.get_known_icons():
		if not word is Dictionary:
			continue
		var n := str(word.get("north", ""))
		var s := str(word.get("south", ""))
		if n == "" or s == "" or n == s:
			continue
		if atom != "" and atom != n and atom != s:
			continue
		if north != "" and not ProbeActions.same_word(word, north, south):
			continue
		words.append(word)
	if words.is_empty():
		return {}

	var checked := 0
	for name in names:
		var biome = farm.grid.get_biome(str(name))
		if biome == null or biome.quantum_computer == null or biome.quantum_computer.register_map == null:
			continue
		checked += 1
		var register = biome.quantum_computer.register_map
		var missing: Array = []
		for word in words:
			var n := str(word["north"])
			var s := str(word["south"])
			var seated := false
			for col in range(int(register.num_qubits)):
				if ProbeActions.same_word(register.axis(col), n, s):
					seated = true
					break
			if not seated and (not fresh or not register.has(n) or not register.has(s)):
				missing.append(word)
		if not missing.is_empty():
			return {"biome": str(name), "words": missing}
	return {"complete": checked > 0 and checked == names.size() and not fresh}
