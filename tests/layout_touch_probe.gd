extends SceneTree

## Drive the REAL UILayoutManager at small logical sizes and print JSON.
## Run: godot --headless --script tests/layout_touch_probe.gd

const Layout := preload("res://UI/Managers/UILayoutManager.gd")


func _case(size: Vector2, touch: bool) -> Dictionary:
	var lm = Layout.new()
	lm.viewport_size = size
	lm.is_touch_device = touch
	var modals := {}
	for mode in ["small", "medium", "large"]:
		var m: Vector2 = lm.get_modal_size(mode)
		modals[mode] = [m.x, m.y]
	var out := {
		"size": [size.x, size.y],
		"touch": touch,
		"modals": modals,
		"touch_min": lm.get_touch_min_size(),
		"action_row_h": lm.get_action_row_height(),
		"chip_h_30": lm.ensure_min_hit(30.0),
		"chip_h_60": lm.ensure_min_hit(60.0),
	}
	out["text_scale"] = lm.get_text_scale()
	out["sizes"] = [lm.scale_text_size(14), lm.scale_text_size(10), lm.scale_text_size(18)]
	# Representative HUD controls: explicit sizes, default size, RichTextLabel.
	var root := Control.new()
	var lbl := Label.new()
	lbl.add_theme_font_size_override("font_size", 14)
	var btn := Button.new()
	btn.add_theme_font_size_override("font_size", 10)
	var dflt := Label.new()
	var rtl := RichTextLabel.new()
	rtl.add_theme_font_size_override("normal_font_size", 12)
	for n in [lbl, btn, dflt, rtl]:
		root.add_child(n)
	var default_size: int = dflt.get_theme_font_size("font_size")
	lm.apply_text_scale(root)
	lm.apply_text_scale(root)  # idempotent
	out["hud"] = [lbl.get_theme_font_size("font_size"), btn.get_theme_font_size("font_size"),
		rtl.get_theme_font_size("normal_font_size"), dflt.get_theme_font_size("font_size"), default_size]
	root.free()
	lm.free()
	return out


func _init() -> void:
	var cases := []
	for size in [Vector2(1280, 720), Vector2(1024, 600), Vector2(640, 360), Vector2(540, 1200)]:
		for touch in [false, true]:
			cases.append(_case(size, touch))
	print(JSON.stringify({"cases": cases}))
	quit()
