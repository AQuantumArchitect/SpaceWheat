class_name SurfaceRooms
extends Object

## One grammar for C and X.
##   T  identity of the surface (Manifold / Self)
##   Y  the board of offers (Market / Arc)
##   U  what you have taken on (Commitments / Charge)
##   I  information (Guide, on X)
##   O  the world's chatter (Story, on X)
##
## InputBindingRegistry supplies each tab's key using its room id.
## SurfaceGraph walks the same rooms for the live Guide.
##
## Commitments hold market contracts only. Charge holds signed teachings.
## The item noun is Contract on C, Teaching on X — toasts, tabs, and
## Accept/Claim gold compose from this file.

const ROOM_MANIFOLD := "manifold"
const ROOM_MARKET := "market"
const ROOM_COMMITMENTS := "commitments"
const ROOM_SELF := "self"
const ROOM_ARC := "arc"
const ROOM_CHARGE := "charge"
const ROOM_GUIDE := "guide"
const ROOM_STORY := "story"

const NAME_MANIFOLD := "Manifold"
const NAME_MARKET := "Market"
const NAME_COMMITMENTS := "Commitments"
const NAME_SELF := "Self"
const NAME_ARC := "Arc"
const NAME_CHARGE := "Charge"
const NAME_GUIDE := "Guide"
const NAME_STORY := "Story"

const NOUN_C := "Contract"
const NOUN_X := "Teaching"


static func c_tabs() -> Array:
	return [
		_room(ROOM_MANIFOLD, NAME_MANIFOLD),
		_room(ROOM_MARKET, NAME_MARKET),
		_room(ROOM_COMMITMENTS, NAME_COMMITMENTS),
	]


static func x_tabs() -> Array:
	return [
		_room(ROOM_SELF, NAME_SELF),
		_room(ROOM_ARC, NAME_ARC),
		_room(ROOM_CHARGE, NAME_CHARGE),
		_room(ROOM_GUIDE, NAME_GUIDE),
		_room(ROOM_STORY, NAME_STORY),
	]


static func _room(id: String, title: String) -> Dictionary:
	return {"frame": id, "name": title, "key": InputBindingRegistry.key_label(id)}


static func item_noun(surface: String) -> String:
	if str(surface) == "C":
		return NOUN_C
	return NOUN_X


## Selected-row gold: ▸ [R] Accept the [G] Contract (C) / Teaching (X).
static func row_item_cue(surface: String, verb_cue: String, key: String = "") -> String:
	var k := str(key).strip_edges()
	if k != "":
		return "▸ %s the [%s] %s" % [verb_cue, k, item_noun(surface)]
	return "▸ %s" % verb_cue


static func tab_cue(key: String, name: String) -> String:
	return "[%s]%s" % [str(key), str(name)]


static func offers_cue(surface: String) -> String:
	if str(surface) == "C":
		return tab_cue(InputBindingRegistry.key_label(ROOM_MARKET), NAME_MARKET)
	return tab_cue(InputBindingRegistry.key_label(ROOM_ARC), NAME_ARC)


static func held_cue(surface: String) -> String:
	if str(surface) == "C":
		return tab_cue(InputBindingRegistry.key_label(ROOM_COMMITMENTS), NAME_COMMITMENTS)
	return tab_cue(InputBindingRegistry.key_label(ROOM_CHARGE), NAME_CHARGE)


static func walk_open_offers(surface: String) -> String:
	if str(surface) == "C":
		return InputBindingRegistry.render("▸ [{key:board}] Contracts then %s" % offers_cue("C"))
	return InputBindingRegistry.render("▸ [{key:playthrough}] then Arc [{key:arc}]")


static func walk_open_held(surface: String) -> String:
	if str(surface) == "C":
		return InputBindingRegistry.render("▸ [{key:board}] Contracts then %s" % held_cue("C"))
	return InputBindingRegistry.render("▸ [{key:playthrough}] then Charge [{key:charge}]")


static func self_pointer_with_doors() -> String:
	return InputBindingRegistry.render("this is Self [{key:self}]  ·  open doors live on Arc [{key:arc}]")


static func self_pointer_banner() -> String:
	return InputBindingRegistry.render("this is Self [{key:self}]  ·  the live door is the banner")
