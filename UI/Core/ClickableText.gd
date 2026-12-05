class_name ClickableText
extends RefCounted

enum Kind { LINK, ACTION }

const GROUP := &"clickable_text"
const STYLE_TAG := &"clickable_text_kind"


## Whole-control target. Use the press edge for surfaces whose existing tap
## grammar starts on contact. The callback receives a position local to target.
static func attach(target: Control, kind: Kind, activate: Callable, on_press := false) -> void:
	set_kind(target, kind)
	target.add_to_group(GROUP)
	target.mouse_filter = Control.MOUSE_FILTER_STOP
	target.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	target.focus_mode = Control.FOCUS_CLICK
	var state := {"hovered": false, "pressed": false}
	target.mouse_entered.connect(func() -> void:
		state.hovered = true
		target.queue_redraw()
	)
	target.mouse_exited.connect(func() -> void:
		state.hovered = false
		state.pressed = false
		target.queue_redraw()
	)
	target.focus_entered.connect(target.queue_redraw)
	target.focus_exited.connect(target.queue_redraw)
	var chip := UIStyleFactory.create_panel_style(
		UIStyleFactory.COLOR_ACTION_FILL, UIStyleFactory.COLOR_ACTION_BORDER, 1, 5, 0)
	target.draw.connect(func() -> void:
		var focused := target.has_focus()
		var rect := Rect2(Vector2.ZERO, target.size)
		if target.get_meta(STYLE_TAG) == Kind.ACTION:
			chip.bg_color = UIStyleFactory.COLOR_ACTION_FILL
			if state.pressed:
				chip.bg_color = UIStyleFactory.COLOR_ACTION_PRESSED
			elif state.hovered or focused:
				chip.bg_color = UIStyleFactory.COLOR_ACTION_HOVER
			target.draw_style_box(chip, rect.grow(-2.0))
		if focused or (state.hovered and target.get_meta(STYLE_TAG) == Kind.LINK):
			target.draw_rect(rect.grow(-2.0), UIStyleFactory.COLOR_CLICKABLE_FOCUS, false)
	)
	target.gui_input.connect(func(event: InputEvent) -> void:
		var pressed := ClickWire.is_press(event)
		var released := ClickWire.is_release(event)
		if not (pressed or released):
			return
		state.pressed = pressed
		target.queue_redraw()
		target.accept_event()
		if target.is_inside_tree():
			target.get_viewport().set_input_as_handled()
		if (pressed if on_press else released):
			var position: Vector2 = event.position
			if Rect2(Vector2.ZERO, target.size).has_point(position):
				activate.call(position)
	)


static func set_kind(target: Control, kind: Kind) -> void:
	target.set_meta(STYLE_TAG, kind)
	target.queue_redraw()


## Use for a visible link cue on a whole-control target.
static func link_text(bbcode: String) -> String:
	return "[color=#%s][u]%s[/u][/color]" % [UIStyleFactory.COLOR_CLICKABLE_LINK.to_html(false), bbcode]


## Opt a RichTextLabel into inline links. Godot handles character hit testing
## and shows a pointing hand over URL spans. Plain text can pass GUI input on.
static func attach_inline(label: RichTextLabel, activate: Callable) -> void:
	label.bbcode_enabled = true
	label.meta_underlined = true
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.meta_clicked.connect(func(destination: Variant) -> void:
		activate.call(destination)
	)


static func inline_link(destination: String, bbcode: String) -> String:
	return link_text("[url=%s]%s[/url]" % [destination, bbcode])
