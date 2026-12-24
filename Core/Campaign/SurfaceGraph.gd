class_name SurfaceGraph
extends RefCounted

## The UI as a graph, and where the player is on it right now.
##
## Nodes are surfaces: "field" (the farm, keys act on plots), "field:icon" and
## "field:gate" (the Icon and gate submenus on the field), every page id of
## MenuRegistry, and "menu:<registry name>" for any other overlay (system,
## welcome, debug). Edges are keys, from guide.keymap.surfaces in the campaign
## spec: a menu's `open` key from the field, a tab key inside it, and `close`
## (ESC) from anything that is not the field.
##
## Every instruction that names keys asks this file for the path from the
## surface that is open NOW to the surface the next action lives on. Nothing
## else spells a menu path by hand, so a line can't tell you to press a tab
## key of a menu you don't have open.

const UIP := preload("res://UI/Core/UIProgression.gd")

const FIELD := "field"
const ANY_TAB := "*"   # a menu just opened onto its last-shown tab


static func _surfaces() -> Dictionary:
	var km: Dictionary = CampaignRuntime.guide().get("keymap", {})
	var s = km.get("surfaces", {})
	return s if s is Dictionary else {}


static func close_key() -> String:
	return str(CampaignRuntime.guide().get("keymap", {}).get("close", "ESC"))


## Menu ids in the spec.
static func menus() -> Array:
	var out: Array = []
	for m in _surfaces():
		if not str(m).begins_with("_") and _surfaces()[m] is Dictionary:
			out.append(str(m))
	return out


static func tabs(menu: String) -> Array:
	var spec = _surfaces().get(menu, {})
	return spec.get("tabs", []) if spec is Dictionary else []


## The overlay a spec menu opens (OverlayManager's registry name).
static func _overlay_of(menu: String) -> String:
	for entry in MenuRegistry.get_top_level_menus():
		if str(entry.get("key_label", "")) == menu:
			return str(entry.get("overlay_name", ""))
	return ""


# ------------------------------------------------------------------ where am I

## The node the player is on right now, read from the live UI.
static func current() -> String:
	var om = UIP._overlay_manager()
	# The stack's bottom is the permanent play base (the game itself), so the
	# top only means a menu when the stack says something sits above it.
	var above: bool = om != null and om.has_method("is_overlay_active") and bool(om.is_overlay_active())
	var top = om.get_active_overlay() if above and om.has_method("get_active_overlay") else null
	# A transparent page is a lens over the field: a confirm or a submenu under
	# it still owns the keys.
	var lens := ""
	if top != null:
		var page: String = str(om.page_id()) if om.has_method("page_id") else ""
		if page == "":
			return "menu:" + str(om.overlays.find_key(top))
		if not MenuRegistry.is_transparent(page):
			return page
		lens = page
	# An armed destructive confirm (Trim/Cull/Break) owns F until it is
	# answered: the field's own F (Attend) would confirm it instead. Leaving
	# it is one key (any other key cancels), so it is a surface to step out of.
	var shell = UIP._shell()
	var qii = shell.get("instrument_input") if shell != null else null
	if qii != null and qii.has_method("has_pending_confirm") and bool(qii.has_pending_confirm()):
		return "field:confirm"
	if UIP._in_icon_submenu():
		return "field:icon"
	if UIP._in_gate_submenu():
		return "field:gate"
	return lens if lens != "" else FIELD


static func on(node: String) -> bool:
	return current() == node


# ------------------------------------------------------------------ the graph

## Outgoing edges of `node`: [{to, key, label}].
static func edges(node: String) -> Array:
	var out: Array = []
	if node != FIELD:
		out.append({"to": FIELD, "key": close_key(), "label": "close"})
	var here_menu := node.split("/")[0] if "/" in node else ""
	for m in menus():
		var spec: Dictionary = _surfaces()[m]
		var overlay := _overlay_of(m)
		if overlay == here_menu:
			for t in tabs(m):
				var tid := str(t.get("id", ""))
				if node != overlay + "/" + tid:
					out.append({"to": overlay + "/" + tid, "key": str(t.get("key", "")), "label": str(t.get("name", tid))})
		elif node == FIELD:
			# Opening a menu lands on its `reopens` tab, else on whatever tab it
			# last showed — a node the path must still step out of with a tab key.
			var land := str(spec.get("reopens", ANY_TAB))
			out.append({"to": overlay + "/" + land, "key": str(spec.get("open", "")), "label": str(spec.get("name", m))})
	return out


## Breadth-first path from the current surface (or `from`) to `target`, as
## Guide chord parts: [[label, key], ...]. [] when already there. A target of
## "controls/*" means "that menu, any tab".
static func path(target: String, from: String = "") -> Array:
	var start := from if from != "" else current()
	if _same(start, target):
		return []
	var prev := {start: null}
	var queue: Array = [start]
	while not queue.is_empty():
		var n: String = queue.pop_front()
		for e in edges(n):
			var to := str(e["to"])
			if prev.has(to):
				continue
			prev[to] = [n, [str(e["label"]), str(e["key"])]]
			if _same(to, target):
				var parts: Array = []
				var cur := to
				while prev[cur] != null:
					parts.push_front(prev[cur][1])
					cur = prev[cur][0]
				return parts
			queue.append(to)
	return [[ "close", close_key() ]]


static func _same(a: String, b: String) -> bool:
	if a == b:
		return true
	# Field keys pass through a transparent page, so it needs no close.
	if b == FIELD and MenuRegistry.is_transparent(a):
		return true
	# "controls/*" (just opened, tab unknown) is not yet on a specific tab, but a
	# target of "controls/*" is satisfied by any of its tabs.
	if b.ends_with("/" + ANY_TAB) and a.split("/")[0] == b.split("/")[0] and "/" in a:
		return true
	return false
