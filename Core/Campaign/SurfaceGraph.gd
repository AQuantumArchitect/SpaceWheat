class_name SurfaceGraph
extends RefCounted

## The UI as a graph, and where the player is on it right now.
##
## Nodes are surfaces: "field" (the farm, keys act on plots), "field:icon" and
## "field:gate" (the Icon and gate submenus on the field), every page id of
## MenuRegistry, and "menu:<registry name>" for any other overlay (system,
## welcome, debug). Edges are keys: the step keys walk the worn hat's list of
## pages, the farm in it, and `close` (ESC) leaves anything that is not the field.
##
## Every instruction that names keys asks this file for the path from the
## surface that is open NOW to the surface the next action lives on. Nothing
## else spells a menu path by hand, so a line can't tell you to press a tab
## key of a menu you don't have open.

const UIP := preload("res://UI/Core/UIProgression.gd")
const ToolConfig := preload("res://Core/GameState/ToolConfig.gd")

const FIELD := "field"


static func close_key() -> String:
	return str(CampaignRuntime.guide().get("keymap", {}).get("close", "ESC"))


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

## Outgoing edges of `node`: [{to, key, label}]. The farm and each page step both ways
## through the worn hat's list; a page off that list steps as the farm does.
static func edges(node: String) -> Array:
	var out: Array = []
	if node != FIELD:
		out.append({"to": FIELD, "key": close_key(), "label": "close"})
	if node != FIELD and not MenuRegistry.is_page(node):
		return out
	var pages := _step_list()
	var at := maxi(0, pages.find(node))
	for step in [[1, MenuRegistry.STEP_NEXT_KEY], [-1, MenuRegistry.STEP_PREV_KEY]]:
		var to: String = pages[posmod(at + step[0], pages.size())]
		var label := "Farm" if to == MenuRegistry.FARM else MenuRegistry.page_label(to)
		if to == MenuRegistry.FARM:
			to = FIELD
		if to != node:
			out.append({"to": to, "key": step[1], "label": label})
	return out


## The list the keys walk; with no shell mounted, the worn hat's whole list.
static func _step_list() -> Array:
	var om = UIP._overlay_manager()
	if om != null and om.has_method("step_list"):
		return om.step_list()
	return MenuRegistry.pages_for_hat(ToolConfig.get_current_frame())


## Whether keys lead to `target` at all. path() is [] both when the player is
## there and when no key reaches it (a locked page): this tells the two apart.
static func reaches(target: String) -> bool:
	return target == FIELD or _same(current(), target) or not path(target, FIELD).is_empty()


## Breadth-first path from the current surface (or `from`) to `target`, as
## Guide chord parts: [[label, key], ...]. [] when already there, and when no key
## from the field reaches it (a locked page).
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
	return [] if start == FIELD else [["close", close_key()]]


static func _same(a: String, b: String) -> bool:
	if a == b:
		return true
	# Field keys pass through a transparent page, so it needs no close.
	return b == FIELD and MenuRegistry.is_transparent(a)
