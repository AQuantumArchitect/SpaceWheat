class_name Deal
extends RefCounted

## Deal: the one shape of a market contract and a supply trade.
##
## A deal is an operator between two corners of a block, `|pay⟩⟨ask|`
## (docs/GLYPH_LANGUAGE.md §13): the ask on the right is what you hand over, the
## pay on the left is what you get. `|🍞×4⟩⟨🌾×3 🧺×1|`. Each side is `{emoji: n}`.
## At most three emoji a side is the design (one block has six faces; six is hands).
##
## The record is the quest dict (Quest.defaults), with these fields:
##   ask          {emoji: n}   what the player delivers; one PIECE per ask emoji
##   pay          {emoji: n}   what the deal grants when the LAST piece lands
##   pieces_done  [emoji]      ask emoji already delivered (each frees one hand)
##   pay_born     bool         does a delivered piece Born-sample its axis (a market
##                             contract: true) or settle at its table price (a supply
##                             trade: false)? The one switch today's two branches become.
##
## Today's market contract is the 1-ask case: ask {resource: quantity}. Today's supply
## trade is the many-ask case: ask is its old `give`. Pricing is not here: a live
## contract's ask is MarketLattice.quote's ask, a trade's is its table price.
##
## Legacy mirrors (survivors, written ONLY by mirror()): `resource` and `quantity` hold
## the next undelivered piece (a one-ask deal: the ask itself), and `reward_resources`
## holds `pay`. Their readers are listed in the PR body. `supply_trade` is set where a
## deal is built and read where the board and the Guide still ask "is this a trade";
## settlement reads `pay_born`.

const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")
const MAX_SIDE := 3


## The ask as {emoji: int}, in piece order. A quest with no `ask` (an old test dict,
## an arc delivery) reads its `resource` × `quantity`.
static func ask_of(q: Dictionary) -> Dictionary:
	var a = q.get("ask", {})
	var out := {}
	if a is Dictionary and not (a as Dictionary).is_empty():
		for k in a:
			if int(a[k]) > 0:
				out[str(k)] = int(a[k])
		return out
	var res := str(q.get("resource", "")).strip_edges()
	if res != "" and int(q.get("quantity", 0)) > 0:
		out[res] = int(q.get("quantity", 0))
	return out


## The pay as {emoji: int}: `pay`, or the pre-rolled reward_resources it mirrors.
static func pay_of(q: Dictionary) -> Dictionary:
	var p = q.get("pay", {})
	if not (p is Dictionary) or (p as Dictionary).is_empty():
		p = q.get("reward_resources", {})
	var out := {}
	if p is Dictionary:
		for k in p:
			if int(p[k]) > 0:
				out[str(k)] = int(p[k])
	return out


static func pieces(q: Dictionary) -> Array:
	return ask_of(q).keys()


static func done_of(q: Dictionary) -> Array:
	var d = q.get("pieces_done", [])
	var out: Array = []
	if d is Array:
		for e in d:
			out.append(str(e))
	return out


## The ask emoji still to deliver, in piece order. Each holds one hand.
static func pieces_left(q: Dictionary) -> Array:
	var done := done_of(q)
	var out: Array = []
	for e in pieces(q):
		if not done.has(e):
			out.append(e)
	return out


## Born-sample the axis on delivery (a market contract) or settle at the table
## price (a supply trade). A quest that predates the flag reads its supply_trade.
static func pay_born(q: Dictionary) -> bool:
	if q.has("pay_born"):
		return bool(q["pay_born"])
	return not bool(q.get("supply_trade", false))


## A deal is a market delivery with an ask: it takes hands and settles in pieces.
static func is_deal(q: Dictionary) -> bool:
	if str(q.get("source", "")) != Quest.SOURCE_MARKET:
		return false
	var t = q.get("type", QuestTypes.Type.DELIVERY)
	if (typeof(t) == TYPE_INT or typeof(t) == TYPE_FLOAT) and int(t) != int(QuestTypes.Type.DELIVERY):
		return false
	return not ask_of(q).is_empty()


## The ONE writer of the legacy mirrors. Call it after any change to ask, pay or
## pieces_done; nothing else assigns resource, quantity or reward_resources on a deal.
static func mirror(q: Dictionary) -> Dictionary:
	var ask := ask_of(q)
	if ask.is_empty():
		return q
	var left := pieces_left(q)
	var head: String = str(left[0]) if not left.is_empty() else str(ask.keys()[0])
	q["resource"] = head
	q["quantity"] = int(ask[head])
	var pay := pay_of(q)
	if not pay.is_empty():
		q["reward_resources"] = pay.duplicate()
	return q


## Stamp a deal's own fields on a quest dict: ask, pay, pieces_done and pay_born, then
## mirror. `ask` and `pay` may be given; absent ones are read from the legacy fields.
static func stamp(q: Dictionary, born: bool, ask: Dictionary = {}, pay: Dictionary = {}) -> Dictionary:
	q["ask"] = ask.duplicate() if not ask.is_empty() else ask_of(q)
	q["pay"] = pay.duplicate() if not pay.is_empty() else pay_of(q)
	if not (q.get("pieces_done", null) is Array):
		q["pieces_done"] = []
	q["pay_born"] = born
	return mirror(q)


## A live contract's ask moved (the board heartbeat): a one-ask deal's single
## number changes, nothing else.
static func set_live_ask(q: Dictionary, qty: int) -> void:
	var ask := ask_of(q)
	if ask.size() != 1:
		return
	q["ask"] = {str(ask.keys()[0]): qty}
	mirror(q)


## "hands needed" for a deal about to be accepted: one per undelivered piece.
static func hands_needed(q: Dictionary) -> int:
	return pieces_left(q).size()


## The operator, as GlyphLanguage writes it: `|🍞×4⟩⟨🌾×3 🧺×1|`. A live ask is a
## forecast (`~` after its digits); a locked or table ask is settled.
static func operator_text(q: Dictionary, forecast: bool = false) -> String:
	var ask := ask_of(q)
	var pay := pay_of(q)
	if ask.is_empty() or pay.is_empty():
		return ""
	var ask_parts: PackedStringArray = []
	for e in ask:
		ask_parts.append(GlyphLanguage.count(str(e), ask[e], forecast))
	return "%s%s%s%s%s" % [GlyphLanguage.KET_OPEN, GlyphLanguage.counts(pay), GlyphLanguage.KET_CLOSE + GlyphLanguage.BRA_OPEN,
			" ".join(ask_parts), GlyphLanguage.BRA_CLOSE]
