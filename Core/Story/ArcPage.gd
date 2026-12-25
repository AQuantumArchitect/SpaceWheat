extends RefCounted

## ArcPage — the model behind X → Arc, the one page where Arc and Charge used to be two
## rooms (docs/design/ARC_CHARGE_STRUCTURE.md). Reads the compiled arcs
## (CampaignRuntime.arc_of / arc) and the quest manager; writes nothing.
##
## The page is a list of charges grouped by arc:
##   offered   a story offer waiting for Accept (Core/Quests QuestManager.story_offers)
##   held      an accepted story beat or signed lesson (QuestManager.charge_quests)
## The page shows the graph you stand in: the charges whose arc sits on that place or on
## a place directly under it.
## A charge is one quest, a story beat or a lesson. An arc is a section; a section is indented one `›` for each
## place below the graph you stand in; the note is the arc's place, written as a path, and
## its step position `n/N` (the step the charges listed belong to, over the arc's steps).
## The section holding a held lesson comes first; the rest follow authored order.
##
## One ordering, shared with the Guide: row r of the page is `charges()[r]`, so the key
## the Guide names for a charge is the key on the page, whether the charge is offered
## or held.

const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")
const ChargeGlyph := preload("res://Core/Story/ChargeGlyph.gd")
const IntroVoice := preload("res://Core/Story/IntroVoice.gd")

## The sections and charges, cheap: no predicate is read. A section is
## {arc, title, step, steps, indent, charges: [{q, held, step, ...}]}; `charges` on the
## result is every charge in page order.
static func structure(qm, farm = null) -> Dictionary:
	var here := _here(farm)
	var out := {"sections": [], "charges": []}
	if qm == null:
		return out
	var items: Array = []
	if qm.has_method("charge_quests"):
		for q in qm.charge_quests():
			if q is Dictionary:
				items.append({"q": q, "held": true})
	if qm.has_method("get_story_offers"):
		for q in qm.get_story_offers():
			if q is Dictionary and str(q.get("category", "")) in ["ARC", "TUTORIAL"]:
				items.append({"q": q, "held": false})
	var order := _arc_order()
	var by_arc := {}
	for it in items:
		var q: Dictionary = it["q"]
		if not _shown(q, here):
			continue
		var at := _arc_entry(q)
		var arc_id := str(at.get("arc", ""))
		it["step"] = int(at.get("step", 0))
		it["pos"] = _position(arc_id, q)
		if not by_arc.has(arc_id):
			by_arc[arc_id] = []
		by_arc[arc_id].append(it)
	var ids: Array = by_arc.keys()
	var rank := {}
	for id in ids:
		var live: bool = by_arc[id].any(func(i): return bool(i["held"]) and str(i["q"].get("category", "")) == "TUTORIAL")
		rank[id] = [0 if live else 1, int(order.get(str(id), 99999))]
	ids.sort_custom(func(a, b): return rank[a] < rank[b])
	for arc_id in ids:
		var list: Array = by_arc[arc_id]
		list.sort_custom(func(a, b):
			if int(a["step"]) != int(b["step"]):
				return int(a["step"]) < int(b["step"])
			if int(a["pos"]) != int(b["pos"]):
				return int(a["pos"]) < int(b["pos"])
			return int(a["q"].get("id", 0)) < int(b["q"].get("id", 0)))
		var arc: Dictionary = CampaignRuntime.arc(str(arc_id))
		var step := int(list[0]["step"])
		var steps := int(arc.get("steps", []).size())
		var sec := {
			"arc": str(arc_id),
			"title": str(arc.get("title", "")),
			"step": step, "steps": steps,
			"indent": _indent(str(arc_id), here),
			"charges": list,
		}
		out["sections"].append(sec)
		for it in list:
			it["row"] = out["charges"].size()
			it["arc"] = str(arc_id)
			out["charges"].append(it)
	_append_doors_ahead(out, qm, here)
	return out


## The doors ahead: what the old Arc room listed (IntroVoice.doors_ahead) that is not on the
## page as an offered or held charge: the live lesson you have not signed. In the language's
## own terms they are DARK: a section after the lit ones, its charges read with no
## measurement (`?`), no light lit, nothing to accept.
static func _append_doors_ahead(out: Dictionary, qm, here: Array) -> void:
	if qm == null or not qm.has_method("get_story_offers") or not ("active_quests" in qm):
		return
	var have := {}
	for it in out["charges"]:
		have[int(it["q"].get("id", -1))] = true
	var by_arc := {}
	var order: Array = []
	for row in IntroVoice.doors_ahead(6, qm):
		var q = row.get("data", {})
		if not (q is Dictionary) or q.is_empty() or have.has(int(q.get("id", -1))) or not _shown(q, here):
			continue
		have[int(q.get("id", -1))] = true
		var at := _arc_entry(q)
		var arc_id := str(at.get("arc", ""))
		if not by_arc.has(arc_id):
			by_arc[arc_id] = []
			order.append(arc_id)
		by_arc[arc_id].append({"q": q, "held": false, "dark": true,
				"step": int(at.get("step", 0)), "pos": _position(arc_id, q)})
	for arc_id in order:
		var list: Array = by_arc[arc_id]
		var arc: Dictionary = CampaignRuntime.arc(str(arc_id))
		out["sections"].append({
			"arc": str(arc_id), "dark": true,
			"title": str(arc.get("title", "")),
			"step": int(list[0]["step"]), "steps": int(arc.get("steps", []).size()),
			"indent": _indent(str(arc_id), here), "charges": list})
		for it in list:
			it["row"] = out["charges"].size()
			it["arc"] = str(arc_id)
			out["charges"].append(it)


## The page, live: structure plus each charge's lines (ChargeGlyph), its lead line and
## its row line. `farm` may be null (every reading is then dark).
static func build(qm, farm) -> Dictionary:
	var page := structure(qm, farm)
	for it in page["charges"]:
		var q: Dictionary = it["q"]
		# A door ahead is read with no measurement: every number is dark.
		var lines := ChargeGlyph.lines_for(q.get("state_predicates", []),
				null if bool(it.get("dark", false)) else qm, null if bool(it.get("dark", false)) else farm)
		it["lines"] = lines
		it["ready"] = str(q.get("status", "")) == "ready"
		it["title"] = IntroVoice.quest_title(q)
		it["hat"] = str(q.get("hat", ""))
		it["row_line"] = row_line(it, lines)
	for sec in page["sections"]:
		var fields: Array = []
		for it in sec["charges"]:
			for g in it["row_line"].get("glyphs", []):
				var c := GlyphLanguage.canonical(str(g))
				if c != "" and c not in fields:
					fields.append(c)
		sec["header"] = GlyphLanguage.ledger_scope(_scope_name(str(sec["title"])), fields)
		var place: Array = CampaignRuntime.arc(str(sec["arc"])).get("at", [])
		sec["note"] = ("%s  %d/%d" % [GlyphLanguage.path(place), int(sec["step"]) + 1, int(sec["steps"])]) \
				if int(sec["steps"]) > 0 else ""
	return page


## The single line a charge shows on the page: its lead predicate as a glyph line, or,
## when none of its predicates has a glyph form (or it has none), a ledger scope named by
## the charge's title carrying only the light (the prose is under the page).
static func row_line(it: Dictionary, lines: Array) -> Dictionary:
	var lead := ChargeGlyph.lead(lines)
	if not lead.is_empty() and lead.get("form", "") == ChargeGlyph.FORM_GLYPH:
		return lead
	var met = null
	if bool(it.get("held", false)):
		met = bool(it.get("ready", false))
	elif bool(it.get("ready", false)):
		met = true
	var name := _scope_name(IntroVoice.quest_title(it["q"], true))
	var scope := GlyphLanguage.ledger_scope(name, [])
	return {"form": ChargeGlyph.FORM_GLYPH, "type": "", "scope": scope, "glyphs": [],
			"sentence": scope + GlyphLanguage.CLAUSE_SEP + GlyphLanguage.light(met), "met": met}


## A scope name is one run: no `@`, no double spaces, no newlines.
static func _scope_name(title: String) -> String:
	var t := title.replace("@", "").replace("\n", " ").strip_edges()
	while t.contains("  "):
		t = t.replace("  ", " ")
	return t if t != "" else "charge"


static func _arc_order() -> Dictionary:
	var order := {}
	var i := 0
	for a in CampaignRuntime.arcs():
		order[str(a.get("id", ""))] = i
		i += 1
	return order


## The compiled {arc, step} holding `q`: the lesson's charge, else the beat's; {} when neither.
static func _arc_entry(q: Dictionary) -> Dictionary:
	var lesson := CampaignRuntime.lesson_arc(str(q.get("tutorial_teaches", "")))
	if not lesson.is_empty():
		return lesson
	var flag := str(q.get("source_flag", ""))
	return CampaignRuntime.arc_of(flag) if flag != "" else {}


## Where a quest sits among the charges of its arc (authored order): a lesson by its
## charge in the arc's steps flattened, a beat among the arc's beats.
static func _position(arc_id: String, q: Dictionary) -> int:
	var teaches := str(q.get("tutorial_teaches", ""))
	if teaches != "":
		var n := 0
		for step in CampaignRuntime.arc(arc_id).get("steps", []):
			for charge in step:
				if str(charge.get("lesson", "")) == teaches:
					return n
				n += 1
		return 9999
	var beats: Array = CampaignRuntime.arc(arc_id).get("beats", [])
	var at := beats.find(str(q.get("source_flag", "")))
	return at if at >= 0 else 9999


## The place the player stands in, as pole pairs from the root. A page with no farm
## reads as standing at home.
static func _here(farm) -> Array:
	var tree = farm.get("world_tree") if farm != null else null
	if tree != null:
		return tree.pairs_to(tree.current())
	return CampaignRuntime.tree_rows()[0]["path"]


## The place of the arc that holds `q`; [] when it is in no arc.
static func place_of(q: Dictionary) -> Array:
	return CampaignRuntime.arc(str(_arc_entry(q).get("arc", ""))).get("at", [])


## On the page from `here`: in no arc, on this place, or on a place directly under it.
static func _shown(q: Dictionary, here: Array) -> bool:
	var at := place_of(q)
	return at.is_empty() or at == here or at.slice(0, at.size() - 1) == here


## How many `›` a section is indented: the places below `here`.
static func _indent(arc_id: String, here: Array) -> int:
	return maxi(0, CampaignRuntime.arc(arc_id).get("at", []).size() - here.size())


## The row a quest has on the page (-1 when it is not on it). The Guide asks this to
## name the key that selects it.
static func row_of(qm, q: Dictionary, farm = null) -> int:
	var qid := int(q.get("id", -2))
	for it in structure(qm, farm)["charges"]:
		if int(it["q"].get("id", -1)) == qid:
			return int(it["row"])
	return -1
