class_name ClockSpeedRow
extends "res://UI/Widgets/SelectionButtonRow.gd"

## Clock-speed chips — the pointer twin of the `−` / `=` keys.
##
## Until this row existed, `_increase_time_controls()` / `_decrease_time_controls()`
## had exactly TWO call sites, both inside QuantumInstrumentInput's
## `_unhandled_key_input` — so the biome clock was keyboard-only, with no chip,
## no menu item and no gesture anywhere.
##
## That is not a convenience gap. Act 0's own step 1 is the icon ritual: track a
## plot, let the loop ripen, incorporate. Ripening runs in REAL TIME — a
## mouse-only lost-lamb leg measured ~6% per 15s, i.e. roughly four minutes of
## staring at ×1 before the first incorporation is even possible — while the
## game's own tracking hint says "⏩ = speeds this biome's clock (up to ×32), −
## slows it", naming a control that a mouse could not reach. The hint promised a
## dial that wasn't there.
##
## Authority: clicks call the SAME two QII methods the keys call. This row never
## owns timescale state — it only asks for a change — so the keyboard and the
## pointer cannot drift apart. (Same rule ModeSelectionRow follows, and for the
## same reason: two input paths, one authority.)

const SLOWER_ID := 0
const FASTER_ID := 1
const PAUSE_ID := 2

signal speed_step_requested(delta: int)
signal pause_toggle_requested()

var _paused: bool = false
var _review := false
var _moving := false
var _observation_stride: Variant = null
@onready var _speed_readout := Label.new()


func _ready() -> void:
	# Rides the LEFT end of the TimeBar's track (2026-08-25 second pass, owner
	# ask: "the time controls need to start getting integrated into the
	# timebar"). It used to own a whole top band in the right corner, inset
	# past the contract chip — three separate things stacked in one corner,
	# which is the clutter the same pass was sent to fix. Down here the
	# transport reads left-to-right against the timeline it drives, and the top
	# strip is one band shorter.
	z_index = 6
	compact = true
	alignment = BoxContainer.ALIGNMENT_BEGIN
	super._ready()
	if not button_selected.is_connected(_on_button_selected):
		button_selected.connect(_on_button_selected)
	_speed_readout.name = "SpeedReadout"
	_speed_readout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speed_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_speed_readout.custom_minimum_size.x = 60.0 * scale_factor
	_speed_readout.add_theme_font_size_override("font_size", int(15 * scale_factor))
	add_child(_speed_readout)
	_resolve_shell()
	_rebuild_buttons()
	_update_speed_readout()


## The pause glyph has to tell the truth about the world's state, so the chip
## follows PlayerShell's `paused_changed` rather than tracking its own flag —
## E/F on the keyboard, the escape menu and this chip all move one bit.
func _resolve_shell() -> void:
	var n: Node = get_parent()
	while n != null:
		if n.has_signal("paused_changed"):
			_paused = n.paused
			if not n.paused_changed.is_connected(_on_paused_changed):
				n.paused_changed.connect(_on_paused_changed)
			return
		n = n.get_parent()


func _on_paused_changed(is_paused: bool) -> void:
	if is_paused == _paused:
		return
	_paused = is_paused
	_rebuild_buttons()
	_update_speed_readout()


func set_review(active: bool, moving: bool) -> void:
	if active == _review and moving == _moving:
		return
	_review = active
	_moving = moving
	_rebuild_buttons()
	_update_speed_readout()


func set_observation_stride(stride: Variant) -> void:
	if _observation_stride == stride:
		return
	_observation_stride = stride
	if is_node_ready():
		_update_speed_readout()


func _update_speed_readout() -> void:
	if _review:
		_speed_readout.text = "review"
	elif _paused:
		_speed_readout.text = "paused"
	elif _observation_stride == null:
		_speed_readout.text = ""
	elif _observation_stride == 0:
		_speed_readout.text = "frozen"
	else:
		_speed_readout.text = "x%d" % _observation_stride


## The TimeBar draws the box around this whole band (casing pass 2026-08-25) —
## a chip tray nested inside it would be a box in a box, which is the "messy
## trims and boundaries" this pass was sent to fix, not structure.
func _draws_own_casing() -> bool:
	return false


func _rebuild_buttons() -> void:
	var specs: Array[Dictionary] = [
		{
			"id": SLOWER_ID,
			"text": "⏪",
			"icon_path": "",
			"enabled": not _review,
			"tooltip": "Slow this biome's clock [−] — loops ripen slower; the "
					+ "physics is unchanged, only how fast you watch it.",
		},
		{
			"id": PAUSE_ID,
			"text": "▶" if _paused and not _moving else "⏸",
			"icon_path": "",
			"enabled": true,
			"tooltip": ("Pause review" if _moving else "Play toward now") if _review else (
					"Let time run again [F] — the world is frozen."
					if _paused else
					"Freeze time [E] — look as long as you like; nothing ripens "
					+ "and nothing decays while it holds."),
		},
		{
			"id": FASTER_ID,
			"text": "⏩",
			"icon_path": "",
			"enabled": not _review,
			"tooltip": "Speed this biome's clock [=] — loops ripen "
					+ "faster. Berry-tracking needs real time; this is the dial.",
		},
	]
	build_buttons(specs)
	move_child(_speed_readout, 2)
	# Distinct names, for the same reason ModeSelectionRow carries its own
	# prefix: every SelectionButtonRow names its containers SelectBtn_N, so an
	# unscoped lookup by name resolves to whichever row the tree walk reaches
	# first — which during the mode-row work silently matched a chip three
	# bands away.
	for i in range(buttons.size()):
		var container: Control = buttons[i].get("container")
		if container:
			container.name = "ClockChip_%d" % i


func _on_button_selected(id: int) -> void:
	# No selected state: these are momentary steps, not a mode choice. Clearing
	# it keeps the gold underline off a chip that isn't a persistent setting.
	# (Pause IS a persistent state, but it wears its state in the glyph — ⏸ vs
	# ▶ — which is a truer cue than an underline on a two-state transport.)
	selected_id = -1
	if id == PAUSE_ID:
		pause_toggle_requested.emit()
		return
	speed_step_requested.emit(1 if id == FASTER_ID else -1)
