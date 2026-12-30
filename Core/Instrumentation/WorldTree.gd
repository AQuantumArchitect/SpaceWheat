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
const DEFAULT_MAX_CHARTED := 6

## One voice for every refusal this tree makes.
const REFUSALS := {
	"unknown_world": "No world node for %s",
	"parent_uncharted": "The place that holds this icon is not charted yet.",
	"uncharted": "Chart it from the place above first: Up, then Chart.",
	"door_closed": "No door opens into this place yet.",
	"too_many_charted": "%d inner worlds are charted already. Cull one to chart another.",
	"depth_cap": "Depth %d exceeds depth_cap %d",
	"not_incorporated": "This world only opens to icons you've truly incorporated — track it (Icon-hat F), then incorporate it (R) once ripe.",
	"cull_root": "The root cannot be culled.",
	"cull_on_path": "You stand in it or under it. Go up first.",
	"cull_kept": "A place hangs from this icon, so it stays.",
	"cull_last": "Cannot remove last icon",
	"cull_no_target": "Cull needs a focused plot in this graph. G H J K L ; picks one.",
}

## node_id -> {parent: node_id|"", register: int, pair: "N/S", name: String,
## authored: bool, depth: int, charted: bool, seed: Dictionary}.
## An authored node's register is -1 until it is asked for (the pair names it in
## its parent). Every node, authored or generated, keeps its own charted flag:
## this tree is the one store of which places are charted.
var nodes: Dictionary = {}
var root: String = ""
var path: Array = []
var writer: String = "spacewheat"
var farm: Node = null

var _rows: Dictionary = {}  # authored name -> campaign row

## Names an older save charted that the world has no row for (a drawn biome).
var unplaced: Array[String] = []


static func _sha16(text: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode().substr(0, 16)


## `salt` is 0 for the first node minted on a (parent, register, poles) and the
## ordinal of each later one: a node kept its id when the register under it was
## removed, so the same triple can name a second node.
static func child_id(parent_id: String, register_id: int, pole_0: String, pole_1: String, salt: int = 0) -> String:
	var payload := "%s|%d|%s|%s" % [parent_id, register_id, pole_0, pole_1]
	if salt > 0:
		payload += "|%d" % salt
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
			"charted": parent_name == "",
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


## Each node's hanging pair on the way down to it, root first.
func pairs_to(node_id: String) -> Array:
	return path_to(node_id).map(func(id): return str(nodes[id].get("pair", "")))


## The stored node a path of pairs names, walking from the root, "" when the tree
## holds none. It reads only: no node is minted.
func node_for_path(pairs: Array) -> String:
	if pairs.is_empty() or not nodes.has(root) or str(nodes[root].get("pair", "")) != str(pairs[0]):
		return ""
	var at := root
	for i in range(1, pairs.size()):
		var next := ""
		for id in nodes:
			if str(nodes[id].get("parent", "")) == at and str(nodes[id].get("pair", "")) == str(pairs[i]):
				next = str(id)
				break
		if next == "":
			return ""
		at = next
	return at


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
	return bool(nodes.get(node_id, {}).get("charted", false))


## How many generated insides are charted now (what the cap counts).
func charted_generated_count() -> int:
	var count := 0
	for id in nodes:
		if not is_authored(str(id)) and is_charted(str(id)):
			count += 1
	return count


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
## register and poles. A node already stored under that id is returned only when
## it sits on this register; one that was moved down by a Cull keeps its id and
## the new node takes the next salted id.
func mint_generated(graph_id: String, register: int, pole_0: String, pole_1: String, seed: Dictionary = {}) -> String:
	if not nodes.has(graph_id):
		return ""
	var cid := child_id(graph_id, register, pole_0, pole_1)
	var salt := 0
	while nodes.has(cid):
		var held: Dictionary = nodes[cid]
		if str(held.get("parent", "")) == graph_id and int(held.get("register", -1)) == register:
			return cid
		salt += 1
		cid = child_id(graph_id, register, pole_0, pole_1, salt)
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
		var keys: Array = InputBindingRegistry.get_biome_keys()
		out.append({
			"register": register,
			"key": str(keys[register]).to_upper() if register < keys.size() else "",
			"pair": _pair_at(graph_id, register),
			"node_id": id,
			"name": str(nodes[id].get("name", "")),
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


## Why a node cannot be culled, as a REFUSALS key ("" when it can): the root,
## the place you stand in or under, a register an authored place hangs from.
func cull_code(node_id: String) -> String:
	if not nodes.has(node_id):
		return "unknown_world"
	if node_id == root:
		return "cull_root"
	if node_id in path:
		return "cull_on_path"
	if is_authored(node_id):
		return "cull_kept"
	return ""


## The same refusal as a line for the player ("" when the node can be culled).
func cull_refusal(node_id: String) -> String:
	var code := cull_code(node_id)
	if code == "":
		return ""
	return REFUSALS[code] % node_id if code == "unknown_world" else REFUSALS[code]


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
	var max_charted := int(rules.get("max_charted", DEFAULT_MAX_CHARTED))
	if charted_generated_count() >= max_charted:
		return {"ok": false, "error": "too_many_charted", "message": REFUSALS["too_many_charted"] % max_charted}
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
	if nodes.has(node_id):
		nodes[node_id]["charted"] = true


## The charted ids of a node's subtree, the node last (deepest first), each
## marked uncharted.
func close(node_id: String) -> Array:
	var closed: Array = []
	for id in _subtree(node_id):
		if is_charted(id):
			closed.append(id)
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


## The ring key (T Y U I O P) that steps to this node from where you stand: it
## must be charted and a sibling of the place you stand in. "" otherwise.
func rail_key(node_id: String) -> String:
	if node_id == "" or not is_charted(node_id) or node_id == current():
		return ""
	var up := parent(current())
	if up == "" or parent(node_id) != up:
		return ""
	var keys: Array = InputBindingRegistry.get_biome_keys()
	var register := register_of(node_id)
	return str(keys[register]).to_upper() if register >= 0 and register < keys.size() else ""


## Charted ids, depth first from the root, register order: parents before
## their insides. The grid's rows and every list of the world come from here.
func charted_ids() -> Array[String]:
	var out: Array[String] = []
	_collect_charted(root, out)
	return out


## Charted names in the same order.
func charted_names() -> Array[String]:
	var out: Array[String] = []
	for id in charted_ids():
		out.append(str(nodes[id].get("name", "")))
	return out


func _collect_charted(node_id: String, out: Array[String]) -> void:
	if node_id == "" or not is_charted(node_id):
		return
	out.append(node_id)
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
			if not (n is Dictionary):
				continue
			if bool(n.get("authored", false)):
				# An authored row comes from the campaign; the save says whether it is charted.
				if t.nodes.has(str(id)):
					t.nodes[str(id)]["charted"] = bool(n.get("charted", false)) or str(id) == t.root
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


# ── From a loaded state ─────────────────────────────────────────────────────

## The tree a loaded state describes. A version 12 state carries it whole (a new
## game carries none yet: the campaign's boot rows are the tree). Only a version
## 11 save names its charted places in unlocked_biomes: each name that has a row
## is charted, with the places above it; a name with no row is in `unplaced` for
## the loader to close. Where you stand is the saved path, or the place the old
## save named, or the root.
static func from_state(state) -> WorldTree:
	var saved = state.world_tree if "world_tree" in state else {}
	if int(state.save_version) >= 12:
		if saved is Dictionary and not saved.is_empty():
			return from_dict(saved)
		return from_campaign(CampaignRuntime.tree_rows())
	var t := from_campaign(CampaignRuntime.tree_rows())
	var names: Array = state.unlocked_biomes if "unlocked_biomes" in state else []
	for raw in names:
		var id := t.node_for_biome(str(raw))
		if id == "":
			if str(raw) != "" and str(raw) not in t.unplaced:
				t.unplaced.append(str(raw))
			continue
		for up in t.path_to(id):
			t.nodes[up]["charted"] = true
	var standing := t.node_for_biome(str(state.active_biome_name) if "active_biome_name" in state else "")
	if standing != "" and t.is_charted(standing):
		t.path = t.path_to(standing)
	return t
