class_name ActFilament
extends PanelContainer

## ActFilament — the objective PORTAL: the game's ONE live ask.
##
## Face law: one readable line (the live ACCEPTED ask). Chapter and "Next"
## live on the Arc. This chip is a tracker. Tap opens a menu only when the
## ask is a fill/claim verb (Commitments). Field work is a label — the
## spotlight names the control. Hides until a quest is accepted.
##
## Purely cosmetic (anti-gating law) — reads, never writes.
##
## FORM (2026-08-25, owner ask): "the objective and the toast should have a
## pleasant harmony in form … maybe the stable objective hint can be a stable
## toast looking item?" So it IS one: a PanelContainer wearing
## UIStyleFactory.create_toast_style — the same ink, radius and padding every
## HintToast wears, gold-bordered because gold is the persistent tier. It sits
## at the bottom of the same bottom-right column the toasts stack up from, and
## reads as the one card in that column that never fades.

const UIProgression = preload("res://UI/Core/UIProgression.gd")
const _GUIDE_FADE = preload("res://Core/Campaign/GuideFade.gd")

const ACCENT := UIStyleFactory.COLOR_ACCENT_GOLD
const POLL_S := 0.5
## The persistent tier's border — HintToast's importance-3 gold, so a gold
## toast landing directly above the banner reads as the same family of card.
const BORDER_GOLD := Color(1.0, 0.82, 0.2, 0.95)
const BANNER_WIDTH := float(UIStyleFactory.TOAST_WIDTH)  # toasts' own width
const BANNER_HEIGHT := 56.0   # one 14px ask + toast 12px margins. Chapter / Next live on Arc.
var _overlay_manager: Node = null
var _box: VBoxContainer = null
var _label: Label = null
var _readout: Label = null
var _accum: float = 0.0
var _text: String = ""
var _ladder: ClickLadder = ClickLadder.new()


## Signature kept for RuntimeMount's existing wiring; the quest manager and
## farm are resolved by UIProgression (one authority), so only the overlay
## manager is retained (tap → Commitments when the ask is a fill).
func setup(_quest_manager: Node, _farm: Node, overlay_manager: Node) -> void:
	add_to_group("objective_chrome")
	_overlay_manager = overlay_manager
	custom_minimum_size = Vector2(BANNER_WIDTH, BANNER_HEIGHT)
	# RuntimeMount anchors us to a screen corner and sets left/right plus
	# whichever vertical offset is the FIXED edge for that corner (offset_top
	# when top-anchored, offset_bottom when bottom-anchored — bottom-RIGHT
	# since 2026-08-25: bottom-left put the column straight over the field's
	# portal rail). Derive the other vertical offset from whichever one is
	# fixed, so the banner claims BANNER_HEIGHT of room in either corner.
	if anchor_top >= 1.0:
		offset_top = offset_bottom - BANNER_HEIGHT
	else:
		offset_bottom = offset_top + BANNER_HEIGHT
	clip_contents = true  # a long objective crops at the card edge, never bleeds
	add_theme_stylebox_override("panel", UIStyleFactory.create_toast_style(BORDER_GOLD))
	if _box == null:
		# PanelContainer lays out exactly one child inside its content margins.
		_box = VBoxContainer.new()
		_box.name = "BannerLines"
		_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_box.add_theme_constant_override("separation", 2)
		add_child(_box)
	if _label == null:
		_label = Label.new()
		_label.name = "ObjectiveLabel"
		_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_label.add_theme_font_size_override("font_size", 14)
		_label.add_theme_color_override("font_color", ACCENT)
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_box.add_child(_label)
	if _readout == null:
		_readout = Label.new()
		_readout.name = "ObjectiveReadings"
		_readout.add_theme_font_size_override("font_size", 12)
		_readout.add_theme_color_override("font_color", Color("#c8dfdf"))
		_readout.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_readout.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_readout.hide()
		_box.add_child(_readout)
	_ladder.has_detail = false
	_ladder.has_scoot = false
	_apply_banner_home()
	_refresh()


func force_refresh() -> void:
	_accum = 0.0
	_refresh()


func _process(delta: float) -> void:
	_accum += delta
	if _accum >= POLL_S:
		_accum = 0.0
		_refresh()


func _refresh() -> void:
	var objective := UIProgression.objective_view()
	var obj := str(objective["text"])
	var readings: Array = objective["readings"]
	# Late instruments stay visible while they are the current ask. Ordinary
	# hints still recede as the player learns the controls.
	if readings.is_empty() and obj != "" \
			and not _GUIDE_FADE.speaks(UIProgression._quest_manager(), UIProgression._active_farm()):
		obj = ""
	var detail_text := "" if obj.is_empty() else "\n".join(readings)
	if obj == _text and detail_text == _readout.text and (obj != "") == visible:
		return
	if obj != _text:
		_ladder.reset()
	_text = obj
	_readout.text = detail_text
	_readout.visible = not detail_text.is_empty()
	_apply_rung_visuals()
	if obj == "":
		visible = false  # nothing to point at (no quest, no offer, no story yet)
		queue_redraw()
		return
	visible = true
	if _label != null:
		_label.text = obj
	_apply_banner_home()
	_apply_rung_visuals()
	queue_redraw()


func _banner_height() -> float:
	if not _readout or not _readout.visible:
		return BANNER_HEIGHT
	return BANNER_HEIGHT + 18.0 * float(_readout.text.get_slice_count("\n")) + 2.0


func _apply_rung_visuals() -> void:
	custom_minimum_size = Vector2(BANNER_WIDTH, _banner_height())
	if anchor_top >= 1.0:
		offset_top = offset_bottom - _banner_height()
	else:
		offset_bottom = offset_top + _banner_height()
	var stack := get_parent().get_node_or_null("HintToastStack") as VBoxContainer
	if stack != null and anchor_top >= 1.0:
		stack.offset_bottom = offset_top - 16.0
	var obj := _text
	if not _ladder.has_home:
		tooltip_text = ("Now: %s" % obj) if obj != "" else ""
	elif _ladder.rung == ClickLadder.Rung.FACE:
		var cue := ClickLadder.tap_home(_ladder.home_name)
		tooltip_text = ("Now: %s\n%s" % [obj, cue]) if obj != "" else cue
	else:
		tooltip_text = ClickLadder.TAP_AGAIN_SCOOT


func _apply_banner_home() -> void:
	var home := UIProgression.banner_home()
	_ladder.has_home = home != ""
	_ladder.has_scoot = false
	if home == "commitments":
		_ladder.home_name = "the board"
		_ladder.home_key = "C"
	else:
		_ladder.home_name = "the Arc"
		_ladder.home_key = ""
	# Visible banner always STOP — a label-only ask used to IGNORE and
	# leak taps through to the menu drawn behind this column.
	if visible and _text != "":
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = (
			Control.CURSOR_POINTING_HAND if _ladder.has_home else Control.CURSOR_ARROW
		)
	else:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		mouse_default_cursor_shape = Control.CURSOR_ARROW


func _open_banner_home() -> void:
	if _overlay_manager == null:
		return
	var home := UIProgression.banner_home()
	if home == "commitments" and _overlay_manager.has_method("open_board_on_commitments"):
		_overlay_manager.open_board_on_commitments()
		return
	if home == "arc" and _overlay_manager.has_method("open_controls_on_arc"):
		_overlay_manager.open_controls_on_arc()


func _gui_input(event: InputEvent) -> void:
	if not ((event is InputEventMouseButton and event.pressed
			and event.button_index == MOUSE_BUTTON_LEFT) \
			or (event is InputEventScreenTouch and event.pressed)):
		return
	accept_event()
	if is_inside_tree():
		get_viewport().set_input_as_handled()
	if not _ladder.has_home:
		return
	var action := _ladder.next_action()
	_ladder.commit(action)
	match action:
		"home":
			_open_banner_home()
			_apply_rung_visuals()
		_:
			_ladder.reset()
			_apply_rung_visuals()


# (No _draw: the toast form's StyleBoxFlat paints the card now — one recipe
# shared with HintToast instead of a hand-rolled 35%-black rect that could
# drift away from the toasts stacked directly above it.)
