extends RefCounted

## ArcPage — the model behind X → Arc, the one page where Arc and Charge used to be two
## rooms (docs/design/ARC_CHARGE_STRUCTURE.md). Reads the compiled arcs
## (CampaignRuntime.arc_of / arc) and the quest manager; writes nothing.
##
## The page is a list of charges grouped by arc:
##   offered   a story offer waiting for Accept (Core/Quests QuestManager.story_offers)
##   held      an accepted story beat or signed lesson (QuestManager.charge_quests)
## A charge is one quest. Each local section carries its chapter breadcrumb
## and local step n/N, so a page break never hides the parent or consumes a key.
##
## One ordering, shared with the Guide: row r of the page is `charges()[r]`, so the key
## the Guide names for a charge is the key on the page, whether the charge is offered
## or held.

const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")
const ChargeGlyph := preload("res://Core/Story/ChargeGlyph.gd")
const IntroVoice := preload("res://Core/Story/IntroVoice.gd")

const LESSONS_ID := "lessons"
const LESSONS_TITLE := "The Lessons"


## The sections and charges, cheap: no predicate is read. A section is
## {arc, title, step, steps, indent, charges: [{q, held, step, ...}]}; `charges` on the
## result is every charge in page order.
static func structure(qm) -> Dictionary:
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
	_append_sections(out, items, false)
	# An unsigned live lesson stays dark, after the selectable charges.
	if qm.has_method("get_story_offers") and "active_quests" in qm:
		var have := {}
		for it in items:
			have[int(it["q"].get("id", -1))] = true
		var ahead: Array = []
		for row in IntroVoice.doors_ahead(6, qm):
			var q = row.get("data", {})
			if not (q is Dictionary) or q.is_empty() or have.has(int(q.get("id", -1))):
				continue
			have[int(q.get("id", -1))] = true
			ahead.append({"q": q, "held": false, "dark": true})
		_append_sections(out, ahead, true)
	return out


## The quest manager decides eligibility. Never add waiting siblings by
## expanding a whole chapter, or hide a charge because its sibling is dark.
static func _append_sections(out: Dictionary, items: Array, dark: bool) -> void:
	if items.is_empty():
		return
	var order := _arc_order()
	var by_arc := {}
	for it in items:
		var q: Dictionary = it["q"]
		var at := CampaignRuntime.lesson_arc(str(q.get("tutorial_teaches", "")))
		if at.is_empty():
			at = CampaignRuntime.arc_of(str(q.get("source_flag", "")))
		var arc_id := str(at.get("arc", LESSONS_ID))
		it["step"] = int(at.get("step", 0))
		it["pos"] = _position(arc_id, q)
		if not by_arc.has(arc_id):
			by_arc[arc_id] = []
		by_arc[arc_id].append(it)
	var ids: Array = by_arc.keys()
	ids.sort_custom(func(a, b): return int(order.get(str(a), 99999)) < int(order.get(str(b), 99999)))
	for arc_id in ids:
		var list: Array = by_arc[arc_id]
		list.sort_custom(func(a, b):
			if int(a["step"]) != int(b["step"]):
				return int(a["step"]) < int(b["step"])
			if int(a["pos"]) != int(b["pos"]):
				return int(a["pos"]) < int(b["pos"])
			return int(a["q"].get("id", 0)) < int(b["q"].get("id", 0)))
		var arc := CampaignRuntime.arc(str(arc_id))
		var parent := str(arc.get("parent", ""))
		var chapter := CampaignRuntime.arc(parent) if parent != "" else {}
		var sec := {
			"arc": str(arc_id), "title": str(arc.get("title", LESSONS_TITLE)),
			"chapter": str(arc.get("chapter", "")), "chapter_arc": parent,
			"chapter_title": str(chapter.get("title", "")),
			"step": int(list[0]["step"]), "steps": arc.get("steps", []).size(),
			"indent": 0, "charges": list, "dark": dark,
		}
		out["sections"].append(sec)
		for it in list:
			it["row"] = out["charges"].size()
			it["arc"] = str(arc_id)
			it["chapter"] = sec["chapter"]
			out["charges"].append(it)


## The page, live: structure plus each charge's lines (ChargeGlyph), its lead line and
## its row line. `farm` may be null (every reading is then dark).
static func build(qm, farm) -> Dictionary:
	var page := structure(qm)
	for it in page["charges"]:
		var q: Dictionary = it["q"]
		# A door ahead is read with no measurement: every number is dark.
		var lines := ChargeGlyph.lines_for(q.get("state_predicates", []),
				null if bool(it.get("dark", false)) else qm, null if bool(it.get("dark", false)) else farm)
		it["lines"] = lines
		it["ready"] = str(q.get("status", "")) == "ready"
		it["title"] = IntroVoice.quest_title(q)
		it["row_line"] = row_line(it, lines)
	for sec in page["sections"]:
		var fields: Array = []
		for it in sec["charges"]:
			for g in it["row_line"].get("glyphs", []):
				var c := GlyphLanguage.canonical(str(g))
				if c != "" and c not in fields:
					fields.append(c)
		var title := str(sec["title"])
		if sec["chapter_title"] != "":
			title = "%s › %s" % [sec["chapter_title"], title]
		sec["header"] = GlyphLanguage.ledger_scope(_scope_name(title), fields)
		sec["note"] = ("%d/%d" % [int(sec["step"]) + 1, int(sec["steps"])]) if int(sec["steps"]) > 0 else ""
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
	var name := _scope_name(IntroVoice.quest_title(it["q"]))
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
	var order := {LESSONS_ID: -1}
	var i := 0
	for a in CampaignRuntime.arcs():
		order[str(a.get("id", ""))] = i
		i += 1
	return order


## Within a step, prefer authored order over the order of acceptance.
static func _position(arc_id: String, q: Dictionary) -> int:
	if arc_id == LESSONS_ID or str(q.get("tutorial_teaches", "")) != "":
		return int(q.get("tutorial_step", 0))
	var beats: Array = CampaignRuntime.arc(arc_id).get("beats", [])
	var at := beats.find(str(q.get("source_flag", "")))
	return at if at >= 0 else 9999


## The row a quest has on the page (-1 when it is not on it). The Guide asks this to
## name the key that selects it.
static func row_of(qm, q: Dictionary) -> int:
	var qid := int(q.get("id", -2))
	for it in structure(qm)["charges"]:
		if int(it["q"].get("id", -1)) == qid:
			return int(it["row"])
	return -1
