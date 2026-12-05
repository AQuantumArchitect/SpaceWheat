extends CanvasLayer
## "Rotate your phone" overlay (#182). The game is landscape-only on phones.
##
## Autoload. On the web build with a touchscreen, a portrait viewport (height > width)
## shows a full-screen overlay that swallows input until the device is rotated. Hides
## itself on resize. Desktop browsers and native builds never show it. UI glue only:
## nothing is paused, so simulation timing is untouched.
## Also asks the browser to lock the screen to landscape (Chrome honours it in
## fullscreen; iOS Safari rejects it, which is ignored).

## Pure rule behind the overlay, so a headless test can feed it sizes.
static func should_show(viewport: Vector2, mobile_web: bool) -> bool:
	return mobile_web and viewport.y > viewport.x

## Screen Orientation API lock. No-op off the web; rejection is swallowed in JS.
static func try_lock_landscape() -> void:
	if not OS.has_feature("web") or not ClassDB.class_exists("JavaScriptBridge"):
		return
	JavaScriptBridge.eval(
		"try { var p = screen.orientation && screen.orientation.lock && screen.orientation.lock('landscape'); if (p && p.catch) p.catch(function(){}); } catch (e) {}",
		true)

## Overridable in tests.
var mobile_web: bool = false
var _root: Control
var _label: Label
var _locked_on_tap := false


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	mobile_web = OS.has_feature("web") and RuntimeEnv.is_touch()
	_build()
	get_viewport().size_changed.connect(refresh)
	refresh()


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.06, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)
	_label = Label.new()
	_label.text = "📱↻\nRotate your phone to landscape"
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_label)
	add_child(_root)
	_root.visible = false


func refresh() -> void:
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var want := should_show(vp, mobile_web)
	_root.visible = want
	if want:
		# UILayoutManager scales by viewport; a throwaway instance gives the same ladder.
		var lm := UILayoutManager.new()
		lm.viewport_size = vp
		lm.scale_factor = clampf(vp.x / UILayoutManager.BASE_RESOLUTION.x, 0.5, 1.5)
		var fs := lm.get_scaled_font_size(64)
		lm.free()
		_label.add_theme_font_size_override("font_size", maxi(fs, 28))


func is_showing() -> bool:
	return _root != null and _root.visible


func _input(event: InputEvent) -> void:
	# First tap is a user gesture: the only moment a browser lets us lock orientation.
	# Resolve the autoload at runtime: a global-name reference would make a
	# compile cycle with DisplaySettings, which preloads this script.
	var ds := get_node_or_null("/root/DisplaySettings")
	if mobile_web and not _locked_on_tap and ds != null and ds.is_fullscreen() \
			and event is InputEventScreenTouch and event.pressed:
		_locked_on_tap = true
		try_lock_landscape()
