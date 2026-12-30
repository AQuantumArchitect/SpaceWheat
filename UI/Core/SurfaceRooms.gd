class_name SurfaceRooms
extends Object

## The names of the board's and the playthrough surface's frames, and the item nouns.
##
## The board has two frames: Manifold, and Deals (offers and the deals you hold, one page
## of glyph lines). Arc holds offered and signed teachings on one page, grouped by arc.
## The item noun is Contract on the board ("C"), Teaching on the playthrough surface ("X")
## — toasts and Accept/Claim gold compose from this file.

const ROOM_MANIFOLD := "manifold"
const ROOM_DEALS := "deals"
const ROOM_SELF := "self"
const ROOM_ARC := "arc"
const ROOM_GUIDE := "guide"

const NAME_MANIFOLD := "Manifold"
const NAME_DEALS := "Deals"
const NAME_SELF := "Self"
const NAME_ARC := "Arc"
const NAME_GUIDE := "Guide"
const NAME_STORY := "Story"

const NOUN_C := "Contract"
const NOUN_X := "Teaching"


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
