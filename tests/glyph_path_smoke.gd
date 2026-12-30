extends "res://tests/smoke_test_base.gd"

## glyph_path_smoke.gd — every authored row of the world tree resolves from its
## path of icon pairs and back (WorldTree.node_for_path, pairs_to). Prints
## `GLYPH_PATH <name> <path>` as GlyphLanguage writes it, so
## tests/test_glyph_path.py can read each line with its own grammar.

const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")


func _init() -> void:
	var rows: Array = CampaignRuntime.tree_rows()
	_check(not rows.is_empty(), "the campaign has a world tree")
	var tree := WorldTree.from_campaign(rows)
	for row in rows:
		var id := "world:campaign:%s" % str(row.name)
		_check(tree.node_for_path(row.path) == id, "%s resolves from its path" % str(row.name))
		_check(tree.pairs_to(id) == row.path, "%s writes its path back" % str(row.name))
		print("GLYPH_PATH %s %s" % [str(row.name), GlyphLanguage.path(row.path)])
	var held := tree.nodes.size()
	_check(tree.node_for_path(["🦅/🐇"]) == "", "a path not from the root names nothing")
	_check(tree.node_for_path([]) == "", "an empty path names nothing")
	_check(tree.node_for_path(["👥/🌾", "🌲/🍂"]) == "", "a pair with no stored node names nothing")
	_check(tree.nodes.size() == held, "resolving mints no node")
	_finish("Glyph path smoke")
