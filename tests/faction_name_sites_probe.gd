extends "res://tests/smoke_test_base.gd"

## Every place code prints a faction's name to the player writes it with its quoted
## pair (docs/GLYPH_LANGUAGE.md section 17). One law over text (bare_names), then each
## page, toast and refusal is stood up headless and the law is held over what it says.
## The expected written form is built from the Faction's fields, never from
## FactionRegistry.display_name, so the check does not agree with itself.
## Run by tests/test_faction_name_sites.py.

const AlignmentGraphCls = preload("res://Core/Alignment/AlignmentGraph.gd")

const EIGEN_ROW_WIDTH := 170.0

var _registry
var _names: Array = []


class FakeGrid:
	extends Node
	var biomes: Dictionary = {}

	func get_all_biomes() -> Dictionary:
		return biomes

	func get_biome(n: String):
		return biomes.get(n, null)

	func has_biome(n: String) -> bool:
		return biomes.has(n)

	func get_plot_biome_assignments() -> Dictionary:
		return {}


class FakeFarm:
	extends Node
	var faction_density = null
	var grid = null
	var faction_standings: Dictionary = {}
	var player_alignment = null
	var world_tree = null
	var pinned_name: String = ""
	var economy = null
	var lattice = null
	var biome_evolution_batcher = null

	func get_market_lattice():
		return lattice

	func get_pinned_faction_name() -> String:
		return pinned_name

	func get_known_emojis() -> Array:
		return []


class StubShell:
	extends Node
	var hints: Array = []

	func show_hint(text: String, _a = 0, _b = "", _c = "") -> void:
		hints.append(text)


class StubEconomy:
	extends Node

	func get_resource(_e) -> int:
		return 100

	func remove_resource(_e, _n, _why) -> bool:
		return true

	func get_all_resources() -> Dictionary:
		return {}


class StubLattice:
	extends RefCounted

	func synthesize_and_exercise(_piece, _faction, _biome) -> Dictionary:
		return {"ok": false, "error": "stub"}


func _init() -> void:
	call_deferred("_run")


# ----------------------------------------------------------------- the law

func written(faction_name: String, between: String = "") -> String:
	return "%s %s" % [faction_name, quoted_pair(faction_name, between)]


func quoted_pair(faction_name: String, between: String = "") -> String:
	var f = _registry.get_by_name(faction_name)
	return "'%s%s%s'" % [_plain(f.name_icon_south), between, _plain(f.name_icon_north)]


## The written form carries no variation selector (glyph language section 5);
## the stored pair may.
func _plain(glyph: String) -> String:
	return glyph.replace("\uFE0E", "").replace("\uFE0F", "")


## Registered names (longest first) that `text` prints without their own pair. A
## `faction/Name@tag` or `ledger/Name@tag` scope is a key and is taken out first.
func bare_names(text: String) -> Array:
	var scope := RegEx.create_from_string("(faction|ledger)/[^@\\n]+@[0-9a-f]{4}")
	var t := scope.sub(text, "", true)
	var letter := RegEx.create_from_string("\\p{L}")
	var out: Array = []
	for n in _names:
		# as written, or with the word joiner between the poles (layout only, section 17)
		var suffixes := [" " + quoted_pair(n), " " + quoted_pair(n, "\u2060")]
		var at: int = t.find(n)
		while at >= 0:
			var end: int = at + n.length()
			var inside_word: bool = (at > 0 and letter.search(t.substr(at - 1, 1)) != null) \
					or (end < t.length() and letter.search(t.substr(end, 1)) != null)
			if inside_word:
				at = t.find(n, at + 1)
				continue
			var dressed := false
			for suffix in suffixes:
				if t.substr(end, suffix.length()) == suffix:
					end += suffix.length()
					dressed = true
					break
			if not dressed and not out.has(n):
				out.append(n)
			# masked, so a shorter name inside this one is not read again
			t = t.substr(0, at) + "#" + t.substr(end)
			at = t.find(n)
	return out


func _check_law() -> void:
	var w := written("Debt Wardens")
	_check(bare_names("Debt Wardens ask") == ["Debt Wardens"], "law: a bare name is found")
	_check(bare_names("%s ask" % w).is_empty(), "law: a written name passes")
	_check(bare_names("faction/Debt Wardens@0a1f · ledger/Debt Wardens@9c2d").is_empty(), "law: scopes pass")
	var long_name := "Cartographers of the Impossible"
	_check(bare_names(written(long_name)).is_empty(), "law: the long name is not read as Cartographers")
	_check(bare_names(long_name) == [long_name], "law: the bare long name is named as itself")
	_check(bare_names("Cartographers") == ["Cartographers"], "law: the short name alone is found")
	_check(bare_names(written("Debt Wardens", "\u2060")).is_empty(), "law: a joiner between the poles passes")
	_check(bare_names(w.replace(" '", " '\u2060")) == ["Debt Wardens"], "law: a joiner anywhere else does not")


## One printed surface: the written name is there, and no name is bare in it.
func _site(site: String, text: String, faction_name: String) -> void:
	_check(text.contains(written(faction_name)), "%s writes %s" % [site, written(faction_name)],
		"in: %s" % text.left(300))
	var bare := bare_names(text)
	_check(bare.is_empty(), "%s prints no bare faction name" % site, str(bare))


func _text_of(node: Node) -> String:
	var parts: Array = []
	_gather(node, parts)
	return "\n".join(parts)


func _gather(node: Node, parts: Array) -> void:
	if node.is_queued_for_deletion():
		return
	if node is Label or node is Button or node is RichTextLabel:
		parts.append(str(node.text))
	for child in node.get_children():
		_gather(child, parts)


# ----------------------------------------------------------------- the run

func _run() -> void:
	print("\n=== Faction name sites ===")
	_registry = load("res://Core/Factions/FactionRegistry.gd").get_shared()
	for f in _registry.get_all():
		if f.name_icon_north != "":
			_names.append(str(f.name))
	_names.sort_custom(func(a, b): return a.length() > b.length())
	_check(_names.size() == 101, "101 factions have a naming pair", str(_names.size()))
	_check_law()

	var holder := Node.new()
	root.add_child(holder)
	var farm := FakeFarm.new()
	farm.faction_density = FactionDensityMatrix.new()
	farm.grid = FakeGrid.new()
	var br := BiomeRegistry.new()
	for biome_name in ["Village", _bridged_with("Village", br)]:
		var spec = br.get_by_name(biome_name)
		if spec == null:
			_fail("biome spec %s" % biome_name)
			continue
		var res = BiomeBuilder.build_from_spec(spec, holder, {"skip_tree_add": true})
		if not bool(res.get("success", false)):
			_fail("biome %s builds" % biome_name)
			continue
		holder.add_child(res.biome_node)
		farm.grid.biomes[biome_name] = res.biome_node
	farm.player_alignment = AlignmentGraphCls.from_uniform_superposition()
	farm.pinned_name = "The Demos"
	farm.economy = StubEconomy.new()
	holder.add_child(farm.economy)
	holder.add_child(farm)
	var gsm = root.get_node_or_null("/root/GameStateManager")
	gsm.active_farm = farm
	var abm = root.get_node_or_null("/root/ActiveBiomeManager")
	abm.set("active_biome", "Village")
	await process_frame

	await _network_sites(farm)
	await _map_sites(farm, holder)
	await _toast_sites(holder)
	await _other_sites(farm, holder)
	await _arc_detail(holder)
	_bubble_labels()
	await _namesake_biome(holder)
	await _eigen_rows(farm, holder)

	gsm.active_farm = null
	holder.queue_free()
	_finish("Faction name sites")


## A biome that shares a register emoji and an admitted faction with `first`, so the
## Network page has a live edge with admitted bridges to name.
func _bridged_with(first: String, br) -> String:
	const FBM = preload("res://Core/Biomes/FactionBiomeMap.gd")
	var scratch := Node.new()
	root.add_child(scratch)
	var built: Dictionary = {}
	var found := ""
	var here = BiomeBuilder.build_from_spec(br.get_by_name(first), scratch, {"skip_tree_add": true}).biome_node
	scratch.add_child(here)
	var mine: Array = FBM.factions_for_biome_by_signature(here)
	var my_emojis: Array = br.get_by_name(first).emojis
	for spec in br.get_all():
		var name_ := str(spec.name)
		if name_ == first or _names.has(name_) or not spec.emojis.any(func(e): return my_emojis.has(e)):
			continue
		var res = BiomeBuilder.build_from_spec(spec, scratch, {"skip_tree_add": true})
		if not bool(res.get("success", false)):
			continue
		scratch.add_child(res.biome_node)
		var theirs: Array = FBM.factions_for_biome_by_signature(res.biome_node)
		if mine.any(func(n): return theirs.has(n) and _names.has(str(n))):
			found = name_
			break
	scratch.queue_free()
	return found


## N: the whole-biome page and the Network detail.
func _network_sites(farm) -> void:
	var board := InspectorOverlay.new()
	root.add_child(board)
	await process_frame
	board.activate()
	await process_frame

	board.set_frame("whole")
	await process_frame
	var admitted: Array = farm.grid.biomes["Village"].get_admitted_factions()
	_check(not admitted.is_empty(), "the Village admits a faction")
	if not admitted.is_empty():
		_site("Whole page", _text_of(board._body_box),
			str(admitted.filter(func(n): return _names.has(str(n)))[0]))

	board.set_frame("network")
	await process_frame
	var others: Array = farm.grid.biomes[farm.grid.biomes.keys()[1]].get_admitted_factions()
	var shared: Array = admitted.filter(func(n): return others.has(n) and _names.has(str(n)))
	var index := -1
	for i in range(board._network_edges.size()):
		if not bool(board._network_edges[i].get("faction_edge", false)):
			index = i
			break
	_check(index >= 0 and not shared.is_empty(), "a live edge with shared admitted bridges exists",
		"edge %d shared %s" % [index, str(shared)])
	if index >= 0 and not shared.is_empty():
		board._network_selected = index
		board._network_detail_open = true
		board._rebuild_body()
		await process_frame
		_site("Network detail", _text_of(board._body_box), str(shared[0]))
	board.queue_free()
	await process_frame


## The biome whose webway whisper is heard: a native speaker with its own authored line
## when there is one, so a lookup by the written name would say something else.
func _whisper_biome(register: String, needs_webway: bool) -> String:
	var overrides: Dictionary = QuestVoice.FACTION_WHISPER_OVERRIDES.get(register, {})
	var fallback := ""
	for b in BiomeRegistry.get_shared().get_all():
		var speaker := str(b.first_native_faction())
		if not _names.has(speaker) or _names.has(str(b.name)):
			continue
		if needs_webway and not JSON.stringify(b.atom_components).contains("lindblad"):
			continue
		if overrides.has(speaker):
			return str(b.name)
		if fallback == "":
			fallback = str(b.name)
	return fallback


## M: the six pages' headers, the Eigenstate inspect, the Drift page, the graph
## whisper (inspect and card) and the Atlas detail.
func _map_sites(farm, holder: Node) -> void:
	var overlay := MapMetaOverlay.new()
	holder.add_child(overlay)
	await process_frame
	overlay.farm = farm
	overlay.set_biome(farm.grid.biomes["Village"])
	overlay.activate()
	await process_frame

	for frame in overlay.frame_ids:
		overlay.set_frame(frame)
		await process_frame
		_site("header of %s" % frame, overlay._header_label.text, farm.pinned_name)
		# Every body is held by the law, not only the pages with a named site.
		var body := _text_of(overlay._body_box)
		var bare := bare_names(body)
		_check(bare.is_empty(), "body of %s prints no bare faction name" % frame, str(bare))
		print("WIDTH header %s: %s" % [frame, str(overlay._header_label.text.length())])

	overlay.set_frame(MapMetaOverlay.FRAME_EIGEN)
	await process_frame
	var top: Array = farm.faction_density.dominant_factions(3)
	_check(not top.is_empty(), "somebody holds the player")
	if not top.is_empty():
		_site("Eigenstate inspect", overlay.get_inspect_text(), str(top[0].get("name", "")))

	overlay.set_frame(MapMetaOverlay.FRAME_DRIFT)
	await process_frame
	_site("Drift page", _text_of(overlay._body_box), farm.pinned_name)
	for child in overlay._body_box.get_children():
		if child is Label and str(child.text).begins_with("Pinned:") and not child.is_queued_for_deletion():
			print("WIDTH drift header: %d chars, %d px" % [child.text.length(),
				int(child.get_theme_default_font().get_string_size(child.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x)])

	var whisper_at := _whisper_biome("webway", true)
	_check(whisper_at != "", "a webway biome with a native speaker exists")
	var speaker := str(BiomeRegistry.get_shared().get_by_name(whisper_at).first_native_faction())
	var line := QuestVoice.webway_whisper(speaker)
	overlay.set_frame(MapMetaOverlay.FRAME_GRAPH)
	await process_frame
	overlay._graph_zoom = whisper_at
	var inspect: String = overlay.get_inspect_text()
	_site("graph inspect whisper", inspect, speaker)
	_check(inspect.contains(line), "graph inspect whisper is the bare name's line", line)
	overlay._render_body()
	await process_frame
	var card := _text_of(overlay._body_box)
	_site("graph status card whisper", card, speaker)
	_check(card.contains(line), "graph status card whisper is the bare name's line", line)

	overlay.set_frame(MapMetaOverlay.FRAME_ATLAS)
	await process_frame
	var index := -1
	for i in range(overlay._atlas_selectable_nodes.size()):
		if str(overlay._atlas_selectable_nodes[i].get("kind", "")) == "faction":
			index = i
			break
	_check(index >= 0, "the Atlas offers a faction node")
	if index >= 0:
		var faction_name := str(overlay._atlas_selectable_nodes[index].get("name", ""))
		overlay._atlas_selected_idx = index
		overlay._atlas_selected_name = faction_name
		overlay._atlas_detail_open = true
		overlay._render_body()
		await process_frame
		_site("Atlas detail", _text_of(overlay._body_box), faction_name)
	overlay.queue_free()
	await process_frame


## The fusion / rite / contract / identity / measure toasts, and the incorporation toast.
func _toast_sites(holder: Node) -> void:
	var shell := StubShell.new()
	holder.add_child(shell)
	shell.add_to_group("player_shell")
	var input = load("res://UI/Core/QuantumInstrumentInput.gd").new()
	holder.add_child(input)
	await process_frame
	var biome_name := _whisper_biome("berry", false)
	var speaker := QuestVoice.native_speaker_for(biome_name)
	var line := QuestVoice.reap_whisper(speaker)
	shell.hints.clear()
	input._toast_whisper("the rite", speaker, line)
	_check(shell.hints.size() == 1, "the whisper toast is shown", str(shell.hints.size()))
	if shell.hints.size() == 1:
		_site("whisper toast", shell.hints[0], speaker)
		_check(shell.hints[0].contains(line), "the toast's whisper is the bare name's line", line)

	var bridge = root.get_node_or_null("/root/PlayerEventBridge")
	var event_log = root.get_node_or_null("/root/PlayerEventLog")
	event_log.clear()
	bridge._announce_incorporation({"north_emoji": "🌾", "south_emoji": "👥", "new_icon": true,
		"biome": biome_name})
	var pushed: Array = event_log.get_recent(1)
	_check(pushed.size() == 1, "the incorporation toast is pushed")
	if pushed.size() == 1:
		var message := str(pushed[0].get("message", ""))
		_site("incorporation toast", message, speaker)
		_check(message.contains(QuestVoice.whisper("berry", speaker)),
			"the incorporation whisper is the bare name's line", speaker)
	input.queue_free()
	shell.remove_from_group("player_shell")
	shell.queue_free()
	await process_frame


## The Atlas of words' alignment header, the Deals walk cue and the delivery refusal.
func _other_sites(farm, holder: Node) -> void:
	var words := QubitAtlasOverlay.new()
	holder.add_child(words)
	await process_frame
	words.activate()
	words.show_page(QubitAtlasOverlay.FRAME_ALIGNMENT)
	await process_frame
	_site("alignment header", _text_of(words), farm.pinned_name)
	words.queue_free()

	var deals = load("res://UI/Overlays/QuestBoard.gd").new()
	deals.frame_id = deals.FRAME_DEALS
	_site("Deals walk cue", str(deals.board_walk_cue({"faction": "Millwright's Union"})), "Millwright's Union")
	deals.free()

	var quests = load("res://Core/Quests/QuestManager.gd").new()
	root.add_child(quests)
	farm.lattice = StubLattice.new()
	quests.economy = farm.economy
	quests.active_quests[7] = {"id": 7, "faction": "Debt Wardens", "resource": "🌾", "quantity": 1,
		"pay_born": true, "biome": "Village"}
	_check(not quests.complete_quest(7), "the unpriced delivery is refused")
	_site("delivery refusal", quests.last_complete_error, "Debt Wardens")
	quests.queue_free()
	await process_frame


## The Arc page's unfolded detail: the gloss and the formula under it both name the
## faction of a standing gate.
func _arc_detail(holder: Node) -> void:
	var page := ControlsOverlay.new()
	holder.add_child(page)
	await process_frame
	var faction_name := "Millwright's Union"
	var pred := {"type": "standing_gte", "faction": faction_name, "channel": "access", "value": 0.1}
	page._arc_model = {"charges": [{"q": {"faction": faction_name, "state_predicates": [pred]},
		"held": true, "lines": []}]}
	page._arc_selected_idx = 0
	page._arc_inspect_open = true
	page._arc_detail_box = VBoxContainer.new()
	page.add_child(page._arc_detail_box)
	page._fill_arc_detail()
	await process_frame
	var text := _text_of(page._arc_detail_box)
	_site("Arc detail", text, faction_name)
	_check(text.contains("standing_gte.%s.access" % written(faction_name)),
		"Arc detail: the formula names the faction with its pair", text.left(400))
	page.queue_free()
	await process_frame


class FakeBiome:
	extends RefCounted
	var visual_config: Dictionary = {}

	func get_admitted_factions() -> Array:
		return []


## The Atlas bubbles show the quoted pair alone, so no faction label is ever cut.
## One BUBBLE_LABEL row per faction goes to the reference parser (the pytest).
func _bubble_labels() -> void:
	var view := BiomeAlignmentClusterView.new()
	var cut: Array = []
	for n in _names:
		var label: String = view._short_name({"kind": "faction", "name": n})
		print("BUBBLE_LABEL ", JSON.stringify({"name": n, "label": label}))
		if label != quoted_pair(n):
			cut.append("%s -> %s" % [n, label])
	_check(cut.is_empty(), "every faction bubble is its whole quoted pair", str(cut.slice(0, 5)))
	var long_label: String = view._short_name({"kind": "biome", "name": "A biome with a long name"})
	_check(long_label == "A biome with …", "a biome label is cut as before", long_label)
	view.free()


## A biome that shares a faction's name is not that faction: in the Atlas its bubble,
## as a neighbour or in the centre, and its panel title print its own label.
func _namesake_biome(holder: Node) -> void:
	var shared := "Debt Wardens"
	_check(_names.has(shared), "the namesake is a faction", shared)
	var view := BiomeAlignmentClusterView.new()
	var bubble: String = view._short_name({"kind": "biome", "name": shared})
	_check(bubble == shared, "a biome bubble prints its own label", bubble)
	bubble = view._short_name({"kind": "faction", "name": shared})
	_check(bubble == quoted_pair(shared), "a faction bubble of that name prints the pair", bubble)
	var biome := FakeBiome.new()
	biome.visual_config = {"label": shared}
	view.set_scope(null, "Elsewhere", biome)
	_check(str(view._center_node.get("name", "")) == shared, "the centre carries the biome's label")
	bubble = view._short_name(view._center_node)
	_check(bubble == shared, "the centre bubble prints the biome's own label", bubble)
	view.free()
	var overlay := MapMetaOverlay.new()
	holder.add_child(overlay)
	await process_frame
	for kind in ["biome", "faction"]:
		var panel: Control = overlay._build_atlas_node_detail_panel({"kind": kind, "name": shared, "score": 0.5})
		var title := str(panel.get_child(0).get_child(0).text)
		var want := "%s: %s" % [kind.capitalize(), shared if kind == "biome" else written(shared)]
		_check(title == want, "the %s panel title is %s" % [kind, want], title)
		panel.free()
	overlay.queue_free()
	await process_frame


## The Eigenstate row wraps the written name inside its width: nothing clipped, at most
## two lines, and the pair never split across them.
func _eigen_rows(farm, holder: Node) -> void:
	var overlay := MapMetaOverlay.new()
	holder.add_child(overlay)
	await process_frame
	overlay.farm = farm
	var box := VBoxContainer.new()
	box.size = Vector2(900, 600)
	root.add_child(box)
	var labels: Dictionary = {}
	for n in _names:
		var row: Control = overlay._make_eigen_row(
			{"f": _registry.get_by_name(n), "score": 0.5, "hamming": 3, "kind": "subject"}, "G", false)
		box.add_child(row)
		for child in row.get_child(0).get_children():
			if child is Label and str(child.text).begins_with(n):
				labels[n] = child
	await process_frame
	await process_frame
	_check(labels.size() == _names.size(), "every row has its name label", str(labels.size()))
	var clipped: Array = []
	var split: Array = []
	var tall: Array = []
	var wrapped := 0
	for n in labels:
		var label: Label = labels[n]
		var shaped := TextParagraph.new()
		shaped.width = label.size.x
		shaped.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
		shaped.add_string(label.text, label.get_theme_font("font"), label.get_theme_font_size("font_size"))
		var lines := shaped.get_line_count()
		var widest := 0.0
		for i in range(lines):
			widest = maxf(widest, shaped.get_line_width(i))
		if lines > 1:
			wrapped += 1
		if lines > 2:
			tall.append("%s: %d lines" % [n, lines])
		if label.clip_text or label.text != written(n, "\u2060") or label.size.x > EIGEN_ROW_WIDTH \
				or widest > label.size.x + 0.5 or label.get_line_count() != lines \
				or label.get_visible_line_count() != lines:
			clipped.append("%s: size %s widest %d lines %d/%d/%d clip %s" % [n, str(label.size), int(widest),
				lines, label.get_line_count(), label.get_visible_line_count(), str(label.clip_text)])
		# the pair is the quoted tail of the label
		var pair_at: int = label.text.rfind(" '") + 1
		var whole := false
		for i in range(lines):
			var span: Vector2i = shaped.get_line_range(i)
			if pair_at >= span.x and label.text.length() <= span.y:
				whole = true
		# and a word joiner stands between its two glyphs, however the row wraps today
		var pole: String = _plain(_registry.get_by_name(n).name_icon_south)
		if not label.text.substr(pair_at).begins_with("'" + pole + "\u2060"):
			whole = false
		if not whole:
			split.append(n)
	print("WIDTH eigen rows that wrap: %d of %d" % [wrapped, labels.size()])
	_check(clipped.is_empty(), "no Eigenstate name is clipped at %d px" % int(EIGEN_ROW_WIDTH),
		"%d, e.g. %s" % [clipped.size(), str(clipped.slice(0, 4))])
	_check(split.is_empty(), "no pair is split across the line break", "%d: %s" % [split.size(), str(split.slice(0, 12))])
	_check(tall.is_empty(), "no name takes more than two lines", str(tall))
	box.queue_free()
	overlay.queue_free()
	await process_frame
