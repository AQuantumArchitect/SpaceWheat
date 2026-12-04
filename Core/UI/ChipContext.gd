class_name ChipContext
extends RefCounted

## Lightweight context object passed to chip resolvers. Built once per
## UIContextController refresh by reading current state; resolvers project
## from it without pulling state themselves.

var quantum_computer = null   # QuantumComputer for the active biome (may be null)
var qubit_index: int = -1     # plot_idx ≡ register_id (per Plot-Register Invariant)
var register_bound: bool = false  # focused plot has a bound terminal (explored)
var farm = null               # economy/affinity source for cost annotation (may be null)
var register_lit: bool = true     # focused plot is attended; a struck plot is bound but dark

var cost_target: Dictionary = {}


func _init(qc = null, qid: int = -1, bound: bool = false, farm_ref = null, lit: bool = true) -> void:
	quantum_computer = qc
	qubit_index = qid
	register_bound = bound
	farm = farm_ref
	register_lit = lit


func has_focused_qubit() -> bool:
	if quantum_computer == null or qubit_index < 0:
		return false
	if quantum_computer.register_map == null:
		return false
	return qubit_index < quantum_computer.register_map.num_qubits


func get_berry_register():
	if quantum_computer == null:
		return null
	return quantum_computer.berry_register


## Emoji axis {north, south} of the focused register ({} when unfocused).
func focused_axis() -> Dictionary:
	if not has_focused_qubit():
		return {}
	return quantum_computer.register_map.axis(qubit_index)
