class_name FieldLabelStyle
extends RefCounted

## One size for every world-space caption on the farm field (#256): portal / faction
## rail labels ("Village [Y]") and the forecast field's action captions.
##
## Label3D is not a Control, so UILayoutManager.apply_text_scale never reached these and
## they rendered ~7 px tall at 1280x720 (font 34 / pixel_size 0.0022). Base is now font 64
## (like the slot letters) at pixel_size 0.0030, multiplied by UILayoutManager
## .get_text_scale() (1.0 desktop, 2.2 touch / phone viewport).

const FONT_SIZE := 64
const PIXEL_SIZE := 0.0030
const OUTLINE_SIZE := 8
const DROP := 0.46            # world units below the orb at scale 1.0
const DROP_PER_EXTRA_SCALE := 0.06


static func pixel_size(scale: float) -> float:
	return PIXEL_SIZE * scale


## World-space height of one em at this scale.
static func em_world(scale: float) -> float:
	return FONT_SIZE * pixel_size(scale)


static func apply(lbl: Label3D, scale: float) -> void:
	lbl.font_size = FONT_SIZE
	lbl.pixel_size = pixel_size(scale)


## Label stays on its orb: the drop grows with the text so a taller caption does not
## climb back over the orb. Rail orbs sit >= 0.7 world units apart at five biomes; one
## 2.2x line is ~0.42 tall, so neighbouring captions do not touch.
static func apply_portal(lbl: Label3D, orb_pos: Vector3, scale: float) -> void:
	apply(lbl, scale)
	lbl.outline_size = OUTLINE_SIZE
	lbl.position = orb_pos + Vector3(0, -DROP - DROP_PER_EXTRA_SCALE * (scale - 1.0), 0)
