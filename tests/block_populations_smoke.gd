extends "res://tests/smoke_test_base.gd"

## block_populations_smoke.gd — QuantumComputer.get_block_populations (docs/GLYPH_LANGUAGE.md §12).
##
## A block is 1 to 3 qubits read together; the joint populations sum the full diagonal
## of rho into 2^k corners, the first listed qubit being the most significant bit and
## bit 0 the north pole. Two states: a hand-made pure state, and a real biome booted
## headless (the pattern of tests/test_closed_system.gd).
##
## Prints `BLOCK_CASE <json>` rows; tests/test_glyph_block.py recomputes the sums and
## every single-qubit marginal independently.

var rows: Array = []


func _init() -> void:
	print("\n=== Block populations smoke ===")
	await process_frame
	_hand_made()
	await _real_biome()
	_finish("Block populations smoke")


func _record(label: String, qc, qubits: Array) -> void:
	var joint: Array = qc.get_block_populations(qubits)
	var marg: Array = []
	for q in qubits:
		marg.append(qc.get_marginal(int(q), 0))
	rows.append({"label": label, "qubits": qubits, "joint": joint, "marginal_north": marg})
	print("BLOCK_CASE " + JSON.stringify(rows[-1]))
	_check(joint.size() == (1 << qubits.size()), "%s %s: 2^k corners" % [label, str(qubits)])
	var total := 0.0
	for v in joint:
		total += float(v)
	_check(absf(total - 1.0) < 1e-6, "%s %s: sums to 1" % [label, str(qubits)], "(%f)" % total)
	# single-qubit marginals derived from the joint equal get_marginal
	for j in range(qubits.size()):
		var north := 0.0
		for c in range(joint.size()):
			if ((c >> (qubits.size() - 1 - j)) & 1) == 0:
				north += float(joint[c])
		_check(absf(north - float(marg[j])) < 1e-6, "%s %s: marginal of %d from the joint" % [label, str(qubits), int(qubits[j])])


func _hand_made() -> void:
	var qc = QuantumComputer.new("blockprobe")
	var glyphs := [["🌾", "🍄"], ["☀", "🌙"], ["🐺", "🦌"]]
	for g in glyphs:
		qc.allocate_qubit(g[0], g[1])
	var dim: int = qc.register_map.dim()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261211
	var re: Array = []
	var im: Array = []
	var norm := 0.0
	for i in range(dim):
		re.append(rng.randf_range(-1, 1))
		im.append(rng.randf_range(-1, 1))
		norm += re[i] * re[i] + im[i] * im[i]
	var m = ComplexMatrix.new(dim)
	for i in range(dim):
		for j in range(dim):
			# rho = |psi><psi| / norm
			m.set_element(i, j, Complex.new((re[i] * re[j] + im[i] * im[j]) / norm, (im[i] * re[j] - re[i] * im[j]) / norm))
	qc.density_matrix = m
	for qubits in [[0], [1], [2], [0, 1], [2, 0], [1, 2], [0, 1, 2], [2, 1, 0], [1, 0, 2]]:
		_record("hand", qc, qubits)
	# a basis state: all the weight on one corner, in the documented order
	qc.initialize_basis(5)   # |101>: south, north, south
	var j := qc.get_block_populations([0, 1, 2])
	_check(is_equal_approx(float(j[5]), 1.0), "basis |101> puts everything on corner 5")
	var j2 := qc.get_block_populations([2, 0])   # qubit 2 is the high bit: (south, south) -> 3
	_check(is_equal_approx(float(j2[3]), 1.0), "listed order sets the bit weights: [2,0] of |101> is corner 3")
	# unavailable: no state, bad indices, too many qubits
	_check(qc.get_block_populations([]).is_empty(), "no qubits: empty")
	_check(qc.get_block_populations([0, 0]).is_empty(), "a repeated qubit: empty")
	_check(qc.get_block_populations([0, 5]).is_empty(), "an index out of range: empty")
	var nostate = QuantumComputer.new("nostate")
	_check(nostate.get_block_populations([0]).is_empty(), "no density matrix: empty, not zeros")
	var four = QuantumComputer.new("four")
	for g in [["🌾", "🍄"], ["☀", "🌙"], ["🐺", "🦌"], ["💧", "🔥"]]:
		four.allocate_qubit(g[0], g[1])
	_check(four.get_block_populations([0, 1, 2, 3]).is_empty(), "four qubits is not a block: empty")


func _real_biome() -> void:
	BalanceConfig.clear_physics_override()
	var BiomeBuilderScript = load("res://Core/Biomes/BiomeBuilder.gd")
	var result = BiomeBuilderScript.build_from_registry("StarterForest", root, {"skip_tree_add": true})
	_check(result.success, "a real biome builds headless")
	if not result.success:
		return
	var biome = result.biome_node
	biome.name = "BlockProbeBiome"
	root.add_child(biome)
	await process_frame
	var qc = biome.quantum_computer
	_check(qc != null and qc.density_matrix != null, "the biome has a density matrix")
	if qc == null or qc.density_matrix == null:
		return
	var n: int = qc.register_map.num_qubits
	_check(n >= 3, "the biome has at least three qubits (%d)" % n)
	for qubits in [[0], [n - 1], [0, 1], [1, 0], [0, 1, 2], [n - 1, 0, 1]]:
		_record("biome", qc, qubits)
