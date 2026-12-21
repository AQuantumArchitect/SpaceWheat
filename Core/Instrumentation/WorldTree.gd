class_name WorldTree
extends RefCounted
## WorldTree: the world as one tree of graphs (world_tree/v1).
##
## Every icon in a graph is a door to the graph inside it. The authored rows
## come from the campaign (CampaignRuntime.tree_rows(): the root, the places
## that hang from registers the campaign seats, price and door per row). The
## generated insides are minted once, from the live axis of a register, and
## stored: the hash only mints, it is never recomputed to find a node.
##
## Saved whole in GameState.world_tree. Owned by Farm as farm.world_tree.

const SCHEMA := "world_tree/v1"
const DEFAULT_DEPTH_CAP := 3

## One voice for every refusal this tree makes.
const REFUSALS := {
	"unknown_world": "No world node for %s",
	"parent_uncharted": "The place that holds this icon is not charted yet.",
	"uncharted": "Chart it from the place above first: Up, then Chart.",
	"door_closed": "No door opens into this place yet.",
	"depth_cap": "Depth %d exceeds depth_cap %d",
	"not_incorporated": "This world only opens to icons you've truly incorporated — track it (Icon-hat F), then incorporate it (R) once ripe.",
	"cull_root": "The root cannot be culled.",
	"cull_on_path": "You stand in it or under it. Go up first.",
	"cull_kept": "A place hangs from this icon, so it stays.",
}

## node_id -> {parent: node_id|"", register: int, pair: "N/S", name: String,
## authored: bool, depth: int, charted: bool, seed: Dictionary}.
## An authored node's register is -1 (the pair names it in its parent) and its
## charted flag is read from the one store of authored places (see
## _authored_charted); only generated nodes keep their own flag.
var nodes: Dictionary = {}
var root: String = ""
var path: Array = []
var writer: String = "spacewheat"
var farm: Node = null

var _rows: Dictionary = {}  # authored name -> campaign row


static func _sha16(text: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode().substr(0, 16)


static func child_id(parent_id: String, register_id: int, pole_0: String, pole_1: String) -> String:
	var payload := "%s|%d|%s|%s" % [parent_id, register_id, pole_0, pole_1]
	return "icon:%s" % _sha16(payload)


static func authored_world_id(biome_name: String) -> String:
	return "world:campaign:%s" % biome_name


static func synthetic_biome_name(world_id: String) -> String:
	return "FX_%s" % _sha16(world_id)


static func pair_of(north: String, south: String) -> String:
	return "%s/%s" % [north, south]


static func from_campaign(rows: Array) -> WorldTree:
	var t := WorldTree.new()
	for row in rows:
		if not (row is Dictionary):
			continue
		var name := str(row.get("name", ""))
		var parent_name := str(row.get("parent", ""))
		var pairs: Array = row.get("path", [])
		t._rows[name] = row
		t.nodes[authored_world_id(name)] = {
			"parent": authored_world_id(parent_name) if parent_name != "" else "",
			"register": -1,
			"pair": str(pairs.back()) if not pairs.is_empty() else "",
			"name": name,
			"authored": true,
			"depth": 0,
			"charted": false,
			"seed": {},
		}
		if parent_name == "" and t.root == "":
			t.root = authored_world_id(name)
	if t.root != "":
		t.path = [t.root]
	return t


func bind_farm(f: Node) -> void:
	farm = f


# ── Reads ───────────────────────────────────────────────────────────────────

func depth(node_id: String) -> int:
	return int(nodes.get(node_id, {}).get("depth", 0))


func parent(node_id: String) -> String:
	return str(nodes.get(node_id, {}).get("parent", ""))


func current() -> String:
	return str(path.back()) if not path.is_empty() else root


## Root to node, [] for an id the tree does not hold.
func path_to(node_id: String) -> Array:
	var out: Array = []
	var at := node_id
	while at != "":
		if not nodes.has(at) or out.size() > nodes.size():
			return []
		out.push_front(at)
		at = parent(at)
	return out


func root_name() -> String:
	return str(nodes.get(root, {}).get("name", ""))


func node_for_biome(biome_name: String) -> String:
	for id in nodes:
		if str(nodes[id].get("name", "")) == biome_name:
			return str(id)
	return ""


## The beats any one of which opens an authored place's first Chart ("boot" =
## open from the start). A generated inside has none.
func door_beats(node_id: String) -> Array:
	var n: Dictionary = nodes.get(node_id, {})
	if not bool(n.get("authored", false)):
		return []
	var out: Array = []
	for beat in _rows.get(str(n.get("name", "")), {}).get("door", []):
		out.append(str(beat))
	return out


func is_authored(node_id: String) -> bool:
	return bool(nodes.get(node_id, {}).get("authored", false))


func is_charted(node_id: String) -> bool:
	var n: Dictionary = nodes.get(node_id, {})
	if n.is_empty():
		return false
	if bool(n.get("authored", false)):
		return _authored_charted(str(n.get("name", "")))
	return bool(n.get("charted", false))


## The one store of authored charted places until the tree owns it: the root
## is always charted, every other authored place is charted while the
## observation frame lists it as unlocked.
func _authored_charted(biome_name: String) -> bool:
	if biome_name == root_name():
		return true
	var loop = Engine.get_main_loop()
	var frame = loop.root.get_node_or_null("/root/ObservationFrame") if loop and loop.root else null
	if frame == null or not frame.has_method("get_unlocked_biomes"):
		return false
	return biome_name in frame.get_unlocked_biomes()


func _generated_rules() -> Dictionary:
	return CampaignRuntime.world_tree().get("generated", {})


## The price of the first Chart of a node: the row's own price when authored,
## else the depth-scaled entry formula (the one price source).
func price(node_id: String) -> Dictionary:
	var n: Dictionary = nodes.get(node_id, {})
	if n.is_empty():
		return {}
	if bool(n.get("authored", false)):
		var out := {}
		var row_price = _rows.get(str(n.get("name", "")), {}).get("price", {})
		if row_price is Dictionary:
			for k in row_price:
				out[str(k)] = int(row_price[k])
		return out
	var south := str(n.get("seed", {}).get("pole_1", ""))
	return EconomyConstants.get_icon_entry_cost(south, int(n.get("depth", 0)))


# ── Registers of a graph ────────────────────────────────────────────────────

func _axes(graph_id: String) -> Dictionary:
	if farm == null or farm.grid == null:
		return {}
	var biome = farm.grid.get_biome(str(nodes.get(graph_id, {}).get("name", "")))
	if biome == null or biome.quantum_computer == null or biome.quantum_computer.register_map == null:
		return {}
	return biome.quantum_computer.register_map.axes


func _register_count(graph_id: String) -> int:
	var count := 0
	for q in _axes(graph_id):
		count = maxi(count, int(q) + 1)
	return count


func _pair_at(graph_id: String, register: int) -> String:
	var axis: Dictionary = _axes(graph_id).get(register, {})
	if axis.is_empty():
		return ""
	return pair_of(str(axis.get("north", "")), str(axis.get("south", "")))


## The register of its parent graph a node hangs from. An authored node's is
## whichever register carries its pair now (-1 when none does); a generated
## node's is the one it was minted on.
func register_of(node_id: String) -> int:
	var n: Dictionary = nodes.get(node_id, {})
	if not bool(n.get("authored", false)):
		return int(n.get("register", -1))
	var graph := str(n.get("parent", ""))
	for q in _axes(graph):
		if _pair_at(graph, int(q)) == str(n.get("pair", "")):
			return int(q)
	return -1


func _child_at(graph_id: String, register: int) -> String:
	var pair := _pair_at(graph_id, register)
	for id in nodes:
		var n: Dictionary = nodes[id]
		if str(n.get("parent", "")) != graph_id:
			continue
		if bool(n.get("authored", false)):
			if pair != "" and str(n.get("pair", "")) == pair:
				return str(id)
		elif int(n.get("register", -1)) == register:
			return str(id)
	return ""


## Mint a generated node once and store it. The id is the hash of its parent,
## register and poles; a node already stored under that id is returned as it is.
func mint_generated(graph_id: String, register: int, pole_0: String, pole_1: String, seed: Dictionary = {}) -> String:
	if not nodes.has(graph_id):
		return ""
	var cid := child_id(graph_id, register, pole_0, pole_1)
	if nodes.has(cid):
		return cid
	var pair := pair_of(pole_0, pole_1)
	nodes[cid] = {
		"parent": graph_id,
		"register": register,
		"pair": pair,
		"name": synthetic_biome_name(cid),
		"authored": false,
		"depth": depth(graph_id) + 1,
		"charted": false,
		"seed": seed.duplicate(true) if not seed.is_empty() else {
			"from_icon": pair,
			"pole_0": pole_0,
			"pole_1": pole_1,
			"closed": true,
		},
	}
	return cid


## The node behind a register of a graph: the authored place hanging from that
## register's pair, else the stored generated node at that register, else a
## latent generated node minted from the register's live axis. "" when the
## graph has no such register. A stored node is bound to the register, not to
## the pair: a relabel announces itself through on_register_written.
func node_at(graph_id: String, register: int) -> String:
	if not nodes.has(graph_id):
		return ""
	var found := _child_at(graph_id, register)
	if found != "":
		return found
	var axis: Dictionary = _axes(graph_id).get(register, {})
	if axis.is_empty():
		return ""
	return mint_generated(graph_id, register, str(axis.get("north", "")), str(axis.get("south", "")))


## One entry per register of a graph. The G ring is ring(current()), the T ring
## is ring(parent(current())).
func ring(graph_id: String) -> Array:
	var out: Array = []
	for register in range(_register_count(graph_id)):
		if _pair_at(graph_id, register) == "":
			continue
		var id := node_at(graph_id, register)
		var authored := is_authored(id)
		out.append({
			"register": register,
			"pair": _pair_at(graph_id, register),
			"node_id": id,
			"inside": str(nodes[id].get("name", "")) if authored else "",
			"charted": is_charted(id),
			"kept": is_kept(graph_id, register),
			"price": price(id),
		})
	return out


# ── Kept, seating, cull ─────────────────────────────────────────────────────

## An authored place hangs from this register: the campaign keeps it. Cull
## refuses a kept register and seating never relabels it.
func is_kept(graph_id: String, register: int) -> bool:
	var id := _child_at(graph_id, register)
	return id != "" and is_authored(id)


## Any charted inside, authored or generated, hangs from this register.
func has_inside(graph_id: String, register: int) -> bool:
	var id := _child_at(graph_id, register)
	return id != "" and is_charted(id)


## The register a seated word takes when the graph is full: the last one that
## is neither kept nor holds a charted inside. -1 when there is none.
func seat_target(graph_id: String) -> int:
	for register in range(_register_count(graph_id) - 1, -1, -1):
		if _pair_at(graph_id, register) == "":
			continue
		if not is_kept(graph_id, register) and not has_inside(graph_id, register):
			return register
	return -1


func cull_refusal(node_id: String) -> String:
	if not nodes.has(node_id):
		return REFUSALS["unknown_world"] % node_id
	if node_id == root:
		return REFUSALS["cull_root"]
	if node_id in path:
		return REFUSALS["cull_on_path"]
	if is_authored(node_id):
		return REFUSALS["cull_kept"]
	return ""


# ── Charting ────────────────────────────────────────────────────────────────

## Whether the inside of a node can be charted, as data. Already charted is
## not a refusal: Chart then steps in free.
func can_chart(node_id: String, farm_ref: Node) -> Dictionary:
	if not nodes.has(node_id):
		return {"ok": false, "error": "unknown_world", "message": REFUSALS["unknown_world"] % node_id}
	var n: Dictionary = nodes[node_id]
	var up := parent(node_id)
	if up != "" and not is_charted(up):
		return {"ok": false, "error": "parent_uncharted", "message": REFUSALS["parent_uncharted"]}
	if is_charted(node_id):
		return {"ok": true, "node": n}
	if bool(n.get("authored", false)):
		if farm_ref != null and farm_ref.has_method("door_is_open") and not bool(farm_ref.door_is_open(node_id)):
			return {"ok": false, "error": "door_closed", "message": REFUSALS["door_closed"]}
		return {"ok": true, "node": n}
	var rules := _generated_rules()
	var cap := int(rules.get("depth_cap", DEFAULT_DEPTH_CAP))
	if int(n.get("depth", 0)) > cap:
		return {"ok": false, "error": "depth_cap",
			"message": REFUSALS["depth_cap"] % [int(n.get("depth", 0)), cap]}
	if bool(rules.get("incorporate_gate", true)):
		var seed: Dictionary = n.get("seed", {})
		var incorporated := false
		var ledger = farm_ref.incorporated_icons if farm_ref != null and "incorporated_icons" in farm_ref else []
		if ledger is Array:
			for pair in ledger:
				if pair is Dictionary and str(pair.get("north", "")) == str(seed.get("pole_0", "")) \
						and str(pair.get("south", "")) == str(seed.get("pole_1", "")):
					incorporated = true
					break
		if not incorporated:
			return {"ok": false, "error": "not_incorporated", "message": REFUSALS["not_incorporated"]}
	return {"ok": true, "node": n}


func mark_charted(node_id: String) -> void:
	if nodes.has(node_id) and not is_authored(node_id):
		nodes[node_id]["charted"] = true


## Where you stand: the path from the root to this node.
func stand_at(node_id: String) -> void:
	var to := path_to(node_id)
	if not to.is_empty():
		path = to


## The charted ids of a node's subtree, the node last (deepest first), each
## marked uncharted. Authored nodes are reported but their flag is not ours.
func close(node_id: String) -> Array:
	var closed: Array = []
	for id in _subtree(node_id):
		if is_charted(id):
			closed.append(id)
			if not is_authored(id):
				nodes[id]["charted"] = false
	return closed


## Drop a node's generated subtree. Cull only.
func remove(node_id: String) -> void:
	if nodes.has(node_id) and not is_authored(node_id):
		_erase_subtree(node_id)


## The ids of a node and everything under it, deepest first.
func _subtree(node_id: String) -> Array:
	var out: Array = []
	for id in nodes:
		if str(nodes[id].get("parent", "")) == node_id:
			out.append_array(_subtree(str(id)))
	if nodes.has(node_id):
		out.append(node_id)
	return out


func _erase_subtree(node_id: String) -> void:
	for id in _subtree(node_id):
		if not is_authored(id):
			nodes.erase(id)
	path = path.filter(func(id): return nodes.has(id))
	if path.is_empty() and root != "":
		path = [root]


## A register of a graph was relabelled. A generated node stored under it with
## another pair and nothing charted inside is discarded: the node is bound to
## the register's pair, not to the register.
func on_register_written(graph_id: String, register: int, pair: String) -> void:
	for id in nodes.keys():
		if not nodes.has(id):
			continue
		var n: Dictionary = nodes[id]
		if bool(n.get("authored", false)) or str(n.get("parent", "")) != graph_id:
			continue
		if int(n.get("register", -1)) == register and str(n.get("pair", "")) != pair \
				and not bool(n.get("charted", false)):
			_erase_subtree(str(id))


## A register was removed from a graph: the generated nodes above it move down
## one register. Their ids do not change.
func reindex_after_shrink(graph_id: String, removed_register: int) -> void:
	for id in nodes.keys():
		var n: Dictionary = nodes[id]
		if bool(n.get("authored", false)) or str(n.get("parent", "")) != graph_id:
			continue
		var register := int(n.get("register", -1))
		if register == removed_register:
			push_warning("WorldTree: a node still sat on the removed register %d of %s" % [register, graph_id])
			_erase_subtree(str(id))
		elif register > removed_register:
			n["register"] = register - 1


# ── Travel ──────────────────────────────────────────────────────────────────

## The presses from one node to another:
## [{"verb": "ascend"}..., {"ring": "here"|"parent", "index": register, "verb": "chart"|"step"}...].
## A sibling that is charted is one T-ring step; otherwise ascend to the shared
## parent and Chart down through the G ring.
func route(from_id: String, to_id: String) -> Array:
	var a := path_to(from_id)
	var b := path_to(to_id)
	if a.is_empty() or b.is_empty():
		return []
	var shared := 0
	while shared < a.size() and shared < b.size() and a[shared] == b[shared]:
		shared += 1
	if shared == 0 or from_id == to_id:
		return []
	if a.size() == b.size() and shared == a.size() - 1 and is_charted(to_id):
		return [{"ring": "parent", "index": register_of(to_id), "verb": "step"}]
	var steps: Array = []
	for _i in range(a.size() - shared):
		steps.append({"verb": "ascend"})
	for i in range(shared, b.size()):
		steps.append({"ring": "here", "index": register_of(str(b[i])), "verb": "chart"})
	return steps


## Charted names, depth first from the root, register order.
func charted_names() -> Array[String]:
	var out: Array[String] = []
	_collect_charted(root, out)
	return out


func _collect_charted(node_id: String, out: Array[String]) -> void:
	if node_id == "" or not is_charted(node_id):
		return
	out.append(str(nodes[node_id].get("name", "")))
	for child in _children(node_id):
		_collect_charted(child, out)


## Children of a graph in register order (unseated ones last, in table order).
func _children(graph_id: String) -> Array:
	var kids: Array = []
	for id in nodes:
		if str(nodes[id].get("parent", "")) == graph_id:
			kids.append(str(id))
	var keyed: Array = []
	for i in range(kids.size()):
		var register := register_of(kids[i])
		keyed.append([register if register >= 0 else 1 << 20, i, kids[i]])
	keyed.sort()
	return keyed.map(func(k): return k[2])


## The charted generated ids, parents first.
func charted_generated_ids() -> Array:
	var out: Array = []
	for id in _subtree(root).duplicate():
		if not is_authored(id) and bool(nodes[id].get("charted", false)):
			out.append(id)
	out.reverse()
	return out


# ── Save ────────────────────────────────────────────────────────────────────

func to_dict() -> Dictionary:
	var saved := nodes.duplicate(true)
	for id in saved:
		if bool(saved[id].get("authored", false)):
			saved[id]["charted"] = is_charted(str(id))
			saved[id]["register"] = register_of(str(id))
	return {
		"schema": SCHEMA,
		"writer": writer,
		"root": root,
		"path": path.duplicate(),
		"nodes": saved,
	}


## The authored rows always come from the campaign; the save adds the
## generated nodes, where you stand, and nothing else.
static func from_dict(data: Dictionary) -> WorldTree:
	var t := from_campaign(CampaignRuntime.tree_rows())
	if data.is_empty():
		return t
	if str(data.get("schema", SCHEMA)) != SCHEMA:
		push_warning("WorldTree: unexpected schema %s" % str(data.get("schema")))
	t.writer = str(data.get("writer", "spacewheat"))
	var saved = data.get("nodes", {})
	if saved is Dictionary:
		for id in saved:
			var n = saved[id]
			if not (n is Dictionary) or bool(n.get("authored", false)):
				continue
			t.nodes[str(id)] = {
				"parent": str(n.get("parent", "")),
				"register": int(n.get("register", -1)),
				"pair": str(n.get("pair", "")),
				"name": str(n.get("name", "")),
				"authored": false,
				"depth": int(n.get("depth", 1)),
				"charted": bool(n.get("charted", false)),
				"seed": (n.get("seed", {}) as Dictionary).duplicate(true) if n.get("seed", {}) is Dictionary else {},
			}
	var orphaned := true
	while orphaned:
		orphaned = false
		for id in t.nodes.keys():
			var up := str(t.nodes[id].get("parent", ""))
			if not bool(t.nodes[id].get("authored", false)) and not t.nodes.has(up):
				push_warning("WorldTree: dropping %s, its parent is not in the tree" % str(id))
				t.nodes.erase(id)
				orphaned = true
	var saved_path = data.get("path", [])
	var kept: Array = []
	if saved_path is Array:
		for id in saved_path:
			if t.nodes.has(str(id)):
				kept.append(str(id))
	if not kept.is_empty() and kept[0] == t.root:
		t.path = kept
	return t
