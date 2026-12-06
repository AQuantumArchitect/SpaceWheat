extends SceneTree

## Drive the REAL FieldLabelStyle (what QuantumField3D uses for portal labels) and the
## REAL UILayoutManager text scale, headless, and print JSON.
## Run: godot --headless --script tests/field_label_scale_probe.gd

const Layout := preload("res://UI/Managers/UILayoutManager.gd")
const Style := preload("res://Core/Visualization/FieldLabelStyle.gd")

# QuantumField3D: Camera3D fov 54 at CAM_BASE_POS (0, 1.5, 7.1); the 3D viewport is 720 tall.
const FOV := 54.0
const CAM_DIST := 7.2565  # |(0, 1.5, 7.1)|
const VP_H := 720.0


func _em_px(lbl: Label3D) -> float:
	var world_per_px: float = 2.0 * CAM_DIST * tan(deg_to_rad(FOV * 0.5)) / VP_H
	return float(lbl.font_size) * lbl.pixel_size / world_per_px


func _init() -> void:
	var lm = Layout.new()
	lm.viewport_size = Vector2(1280, 720)
	lm.is_touch_device = false
	var desktop_scale: float = lm.get_text_scale()
	lm.is_touch_device = true
	var touch_scale: float = lm.get_text_scale()

	var a := Label3D.new()
	Style.apply_portal(a, Vector3(-4.2, 0.0, 0.0), desktop_scale)
	var b := Label3D.new()
	Style.apply_portal(b, Vector3(-4.2, 0.0, 0.0), touch_scale)
	var slot := Label3D.new()
	slot.font_size = 64
	slot.pixel_size = 0.0034  # _spawn_slot_label

	print(JSON.stringify({
		"desktop_scale": desktop_scale, "touch_scale": touch_scale,
		"desktop_px": _em_px(a), "touch_px": _em_px(b), "slot_px": _em_px(slot),
		"desktop_drop": a.position.y, "touch_drop": b.position.y,
		"touch_em_world": Style.em_world(touch_scale),
	}))
	quit()
