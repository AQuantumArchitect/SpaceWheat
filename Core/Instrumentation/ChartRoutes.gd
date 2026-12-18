extends RefCounted
## Permanent addresses. A word can recur elsewhere without pointing to the same place.
const ROOT := "TheDemos"
static var _data: Dictionary = {}
static var _parents: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string("res://Core/Biomes/data/chart_routes.json"))
	return _data


static func home() -> Array:
	return data()["home"]


static func target(parent: String, seat: int, north: String, south: String) -> String:
	var row: Dictionary = {}
	if parent == ROOT:
		if seat > 0 and seat < home().size():
			row = home()[seat]
	else:
		row = data()["routes"].get(parent, {}).get(str(seat), {})
	if row.is_empty() or EmojiUtil.normalize(north) != row.pole_0 or EmojiUtil.normalize(south) != row.pole_1:
		return ""
	return row.target


static func parent_of(child: String) -> Dictionary:
	if _parents.is_empty():
		for i in range(1, home().size()):
			_parents[home()[i].target] = {"parent": ROOT, "seat": i, "row": home()[i]}
		for graph in data()["routes"]:
			var seats: Dictionary = data()["routes"][graph]
			for seat in seats:
				_parents[seats[seat].target] = {"parent": graph, "seat": int(seat), "row": seats[seat]}
	return _parents.get(child, {})


## One hop from here. A bookmark is the shortcut when the paths diverge.
static func next_step(here: String, destination: String) -> Dictionary:
	var cursor := destination
	var visited := {}
	while cursor != "" and cursor != here and not visited.has(cursor):
		visited[cursor] = true
		if cursor == ROOT:
			return {"key": "T", "target": ROOT}
		var edge := parent_of(cursor)
		if edge.is_empty():
			break
		if edge.parent == ROOT:
			return {"key": "TYUIOP"[edge.seat], "target": cursor}
		if edge.parent == here:
			return {"seat": edge.seat, "target": cursor,
				"word": edge.row.pole_0 + edge.row.pole_1}
		cursor = edge.parent
	return {}
