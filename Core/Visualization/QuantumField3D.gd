class_name QuantumField3D
extends SubViewportContainer
# The 3D cognifold renderer for the live farm, the one renderer. It reads
# `biome.viz_cache` — per-register Bloch
# coords (theta/phi/r, p0/p1) — and draws each register as a legible BLOCH BALL:
#   • a translucent biome-tinted state-space ball; a LIT register wears the CAGE: three
#     thin great-circle rings (the XY, YZ and ZX planes), each carrying one bar, the
#     Bloch vector projected onto that plane (see _update_cage);
#   • both basis emojis as billboarded Sprite3Ds — |0⟩ north above, |1⟩ south below;
#   • the honest state DOT at the live (theta,phi,r) inside the ball — its motion IS
#     the physics — plus (under the B microscope) its vector and fading trail;
#   • the cage's brightness is `ask`, the binary entropy of the reading (brighter the more
#     uncertain), GlyphReading.ask — there is no separate ripeness mark;
#   • a camera-space CIRCLE around the focused orb (set_focused_plot) —
#     a stroke on the view, not a mesh on the ball, so the Bloch globe
#     stays readable. Multi-select uses the same overlay in cyan — no checkbox glyph.
# No passive camera drift: a playtester read the old idle auto-rotation as meaningful
# motion when it wasn't, so every visible movement is now either real physics (state
# evolution, force dynamics below) or the player's own camera drag — nothing spins on
# its own. Mini-Metro clarity: flat vibrant colour, no bloom/glow.
#
# Mechanics input is wired through FarmView's seam: a TAP on an orb
# emits node_clicked(grid_pos) (FarmView → handle_bubble_tap), and a SWIPE across 2+ orbs
# emits chain_swiped([grid_pos…]) (FarmView → apply_chain_gate → bell/cluster gate build).
# A left-drag that begins on EMPTY space orbits the camera instead — that is how tap, chain,
# and orbit are disambiguated from one pointer. Presents the interface FarmView expects
# (connect_to_farm / node_clicked / chain_swiped / teardown / selected_plot_positions /
# _on_plot_selection_changed) so it drops into GameRoot._mount_quantum_visualization behind
# the flag. Defensive throughout: any missing farm/viz_cache API fails to an empty field,
# never a crash.
#
# Two distinct navigation layers share this field, both docs/architecture/fractal_atlas.md
# calls "fractal" but which are genuinely different mechanics:
#   • the sibling portal rail (_rebuild_portals): every OTHER assigned biome as a labelled
#     orb on the fixed left rail (slot order = TYUIOP) — lateral, one level. A dive sets
#     ActiveBiomeManager then emits biome_confirmed, which FarmView routes to the shared
#     QII.confirm_biome_switch tail (toast, Focus repoint, confirm-cancel — mouse parity);
#   • descend/ascend (_rebuild_fractal_portals): a small indigo satellite per register
#     (Chart — real recursive icon→world depth, WorldTree/
#     ProceduralIconBiome) and a single cyan ascend portal shown whenever the graph you
#     stand in has a parent graph. Both call farm_ref.instrument directly,
#     the same precedent the sibling rail already set.
#
# Three line/glyph channels, each a genuinely different physical quantity, never overlapping
# (parallel-track offset on the edges; local, register-attached glyphs for the arrows):
#   • MI edges (_recompute_mi_segs) — live measured correlation, symmetric, no direction.
#   • metro lines (_recompute_metro_segs) — the PERMANENT Hamiltonian coupling (icons.json),
#     static per biome, from the biome's icon couplings.
#   • Lindblad flow arrows (_rebuild_lindblad_glyphs) — directional pump/drain cones local to
#     a register's own poles (BasePlot.lindblad_pump_active/lindblad_drain_active), not an
#     edge between two registers.

signal quantum_node_selected(node)
signal biome_selected(biome_name: String)
## Rail-dive confirm tail (mouse parity): emitted ONLY when a sibling-portal click
## actually switched the biome. FarmView routes it to QII.confirm_biome_switch — the
## same toast/Focus-repoint/cancel/close tail the keyboard TYUIOP path speaks.
signal biome_confirmed(old_biome: String, new_biome: String, key: String)
signal node_clicked(grid_pos: Vector2i, button_index: int, shift: bool)   # tap on an orb → handle_bubble_tap
signal chain_swiped(positions: Array)                        # swipe across 2+ orbs → apply_chain_gate
## Portal taps (mouse parity, #241). FarmView routes them to the SAME QII
## methods the Captain's R (Chart) and E (Up) call, so a tap speaks exactly like the key.
signal descend_requested(biome_name: String, register_id: int)
signal ascend_requested()

const BVT = preload("res://Core/Visualization/BiomeVisualTheme.gd")
const PRR = preload("res://Core/GameMechanics/PlotRegisterResolver.gd")

const CYAN := Color(0.42, 0.95, 0.88)
const R := 0.34                     # orb radius
const LIGHT_SMOOTH := 14.0          # 1/s: visual lerp rate for |r|, theta, phi (faithful, de-jittered)
const MIN_BALL_SCALE := 0.04        # the inner ball never collapses to a degenerate zero-size mesh
const CAGE_SEGMENTS := 64           # one shared ring mesh: a unit-radius circle of this many chords
const CAGE_ALPHA_MIN := 0.18        # ring alpha at certainty (ask = 0); rings stay readable
const CAGE_ALPHA_SPAN := 0.72       # added alpha at the most uncertain reading (ask = 1)
const CAGE_MIN_BAR := 0.012         # a projected radius below this draws no bar (no direction to show)
const DOT_PRIORITY := 20            # render_priority: the state dot draws after its bubble's pole emoji (#302)
const GlyphReading = preload("res://Core/Story/GlyphReading.gd")
const GlyphLanguage = preload("res://Core/Story/GlyphLanguage.gd")
const CAGE_PLANES := ["XY", "YZ", "ZX"]
const FFL = preload("res://Core/Visualization/FieldForceLayout.gd")
const MI_STRIDE := 6                # recompute mutual-information correlations every N frames
const METRO_STRIDE := 90            # H-coupling is static per biome ("H only moves on incorporation")
const LINDBLAD_STRIDE := 24         # pump/drain flags are gameplay-driven, refresh a bit livelier
const LINE_TRACK_OFFSET := 0.055    # perpendicular push so MI/H tracks never literally overlap
const PUMP_COLOR := Color(0.45, 0.85, 0.55)   # energy flowing IN at the north pole
const DRAIN_COLOR := Color(0.95, 0.40, 0.32)  # population flowing OUT at the south pole
# The force graph (FieldForceLayout.gd): the field steps it on its own sim clock, FFL.STEP_S at a
# time (never by the frame's dt), and samples the slow inputs (ties, attractor) every
# SAMPLE_STEPS steps: a half second of sim time at the 30 Hz step.
const SAMPLE_STEPS := 15
const MAX_STEPS_PER_FRAME := 24     # a time skip is spent over several frames; the unspent time is carried, never dropped
const NEWS_MEMORY_S := 0.2          # sim seconds the field takes to catch up with what it last showed (a second of play at 1x)
const MOVE_EPS := 0.0001           # a step that moves nothing by more than this repositions no node
const CENTRE_UNKNOWN := 0.5        # no attractor forecast: neither pole is favoured, so half the pull
# Unattended ground (owner ruling 2026-08-11): a register the player has not attended still
# draws its BALL — dimmed, desaturated and unlabelled — instead of vanishing. A biome then
# always holds the same shape and only its LABELLING changes with attendance, which is what
# gives a pointer a visible target for every plot (#513: the orbs were always pickable, but
# an invisible orb is not a click affordance). Saturation/value are pulled right down so the
# fog ball reads as inert matter rather than a live instrument; alpha rises a little because
# there is no state dot inside it to make the silhouette legible.
const FOG_SAT := 0.16               # desaturate toward grey — hue survives, vibrancy does not
const FOG_VAL := 0.44
const FOG_ALPHA := 0.22             # vs 0.12 live: no dot inside, so the shell carries the shape
const FACE_NORTH := Color(0.28, 0.94, 0.88)   # recorded face: toward north / toward south
const FACE_SOUTH := Color(0.62, 0.52, 1.0)
const FACE_DARK := Color(0.48, 0.52, 0.60)
const PORTAL_LABEL_COLOR := Color(0.88, 0.93, 0.98, 0.85)   # UIStyleFactory.COLOR_HEADER family
const SLOT_KEYS := ["G", "H", "J", "K", "L", ";"]
const SLOT_LABEL_COLOR := Color(0.95, 0.97, 0.88, 0.95)
## The verb of the glyph language the held mark draws (GlyphLanguage.VERBS).
const HELD_MARK_VERB := "commit"
const CHECK_CYAN := Color(0.0, 1.0, 1.0, 0.95)
## Hover lift on a rail orb — matches the HUD chips' hover_color (SelectionButtonRow 1.35)
## so "the pointer is over something clickable" reads identically on the chips and the rail.
const RAIL_HOVER_LIFT := Color(1.35, 1.35, 1.35)
## Below this the reported free band is a layout still settling, not a real strip —
## fall back to the play-area centre rather than jam the cloud into a sliver.
const MIN_FIELD_BAND_PX := 120.0
## Perceptual-balance nudge below the free band's pure geometric midpoint —
## see _update_camera_framing.
const CENTER_BIAS_DOWN_PX := 14.0

var selected_plot_positions: Dictionary = {}
var farm_ref = null
## Why the field is drawing nothing right now, in one sentence; "" while healthy.
## A blank field used to be indistinguishable from a field showing the wrong biome
## (#519) — this is the channel that tells them apart, read by rig_field_status().
var _field_blocked := ""
var _sv: SubViewport
var _world: Node3D
var _pivot: Node3D
## The drawn graph's live nodes (balls, labels, badges, webs), under the pivot. Hidden while
## the playhead is back, when the reticle paints the recorded face instead.
var _live: Node3D
## The recorded face on show: one {reg, grid_pos, row, at} per register of the graph, `at`
## pivot-local. A register with no row at the playhead is dark ({}), at its live position.
var _face: Array = []
const PIVOT_BASE := Vector3(0, -0.45, 0)
var _cage_ring_mesh: ArrayMesh = null   # ONE shared unit circle (XY plane), reused by every ring
var _cage_bar_mesh: ArrayMesh = null    # ONE shared unit segment (0,0,0)->(1,0,0), reused by every bar
var _multi_live := false                # pushed by UIContextController (VerbGrammar.is_multi_live)
var _cam: Camera3D
var _plots: Array = []             # visual and pointer targets, including empty ground
var _register_count := -1
var _bubbles: Array = []            # {reg, mesh, cage, np, spr, dot, pos, grid_pos, ...}
var _portals: Array = []            # {mesh, hue_ring, sprite, label, name, key, pos, placeholder}
var _rail_hover_name := ""          # rail orb under the pointer ("" = none) — hover lift + hand cursor
var _spotlight_biome := ""          # rail orb the ObjectiveSpotlight wants breathing ("" = none)
var _spot_t := 0.0                  # spotlight breath clock — reset on retarget so the cycle starts at 1.0
const DESCEND_HUE_COLOR := Color(0.55, 0.35, 0.95)  # fixed indigo — "go deeper", never a biome hue
var _descend_portals: Array = []    # {mesh, ring, sprite, biome_name, register_id} — per register, click to Chart
var _ascend_portal = null           # {mesh, ring, sprite} or null — only present inside a fractal child world
# QII.selection_changed → FarmView → set_focused_plot; the reticle follows the plot column.
var _sel_plot_idx := -1
var _sel_biome := ""
var _sel_reticle: Control = null   # screen-space circle, child overlay — not a 3D mesh
var _sel_pulse := 0.0
# B-microscope contract: the default view
# is the clean metro map — deep-physics webs (live MI edges, state vectors + trails) draw
# only while the B biome microscope is open. Wired in RuntimeMount.
var show_inspection_layers: bool = false
# E-pause contract: 0 freezes the
# live Bloch-state trail accumulation and force dynamics below.
var _time_scale: float = 1.0
var _edges: MeshInstance3D = null   # live MI correlation lines between orbs
var _vectors: MeshInstance3D = null # live Bloch state-vector lines (centre → state point)
var _dragging := false

# --- Pinch / wheel zoom (#177): a dolly of the camera along its own pivot ray. ---
# _cam_dist_scale multiplies CAM_BASE_POS: 1.0 = the original framing, <1 closer.
# Clamps: 0.5 (half the distance, ~2x zoom; nearest orb stays well past the near
# plane) .. 1.5 (1.5x farther). _update_camera_framing reads _cam.position, so
# the pan offsets and unproject_position-based picking stay exact after a zoom.
const CAM_BASE_POS := Vector3(0, 1.5, 7.1)
const CAM_BASE := CAM_BASE_POS   # orbit-centroid code/tests: the unzoomed framing
var _orbit_anchor := Vector3.ZERO  # pivot/camera offset (the graph's centre of mass is pinned on the pivot: zero)
const CAM_LOOK_AT := Vector3(0, -0.45, 0)
const CAM_DIST_MIN := 0.5
const CAM_DIST_MAX := 1.5
const WHEEL_ZOOM_STEP := 0.92
var _cam_dist_scale := 1.0
var _touch_pos: Dictionary = {}       # finger index -> screen position (field-local)
var _pinch_prev_span := 0.0
var _pinch_blocking := false          # true from 2nd finger down until ALL fingers lift
var _press_pos := Vector2.ZERO
var _press_msec := 0   # when the left button went down
var _hold_armed := false   # pressed on an orb, not yet moved: fires the hold verb at PlotTile.LONG_PRESS_TIME
var _hold_fired := false   # the hold already fired; the release does nothing
var _press_moved := false
var _chain_mode := false          # a left-drag that began on an orb builds a gate chain
var _chain: Array = []            # orbs gathered by the current chain-swipe (bell/cluster)
var _chain_mesh: MeshInstance3D = null  # live gold thread through the chained orbs
var _waterfall: FieldWaterfall = null    # the drawn graph's past, extruded behind it
var _wf_history: FieldHistory = null     # the record it reads; a load brings a new one
var _pointer_pos := Vector2.ZERO
var _cost_us := {"frames": 0, "tick": 0, "force": 0, "samples": 0, "sample_us": 0, "tick_max": 0, "force_max": 0, "waterfall": 0, "waterfall_max": 0}   # rig read: field cost per frame, mean and worst
var _mi_frame := 0                # MI stride counter (recompute correlations every MI_STRIDE)
var _mi_segs: Array = []          # cached correlation segments: [posA, posB, color]
var _mi_dirty := true             # force an MI recompute after a rebuild
var _sim_acc := 0.0               # sim-clock seconds not yet spent on a force step (carried, never dropped)
var _sim_clock_s := 0.0           # sim seconds the layout has taken in total (rig read)
var _evo_seen := -1.0             # the biome's sim seconds when last read; -1 = not yet
var _sim_steps := 0               # force steps taken since the last rebuild
var _sample_due := true           # re-read ties and the attractor on the next tick
var _ties_by_reg: Dictionary = {} # reg -> {partner reg: mutual information, bits} (stride cache)
var _target_by_reg: Dictionary = {} # reg -> {north emoji: p, south emoji: p} of the biome's forecast attractor (stride cache)
                                   # H-coupling combined, drives the gentle drift toward correlated partners
var _metro_mesh: MeshInstance3D = null  # static H-coupling lines — the permanent transit map
var _metro_frame := 0
var _metro_segs: Array = []       # cached coupling segments: [posA, posB, color]
var _metro_dirty := true
var _lindblad_frame := 0
var _lindblad_glyphs: Array = []  # {shaft, head, register_id} — pump/drain flow cones, cleared on rebuild
var _last_biome := ""
var _drawn_viz_cache = null
var _drawn_register_layout_revision = null
var _known_sig := 0                 # incorporation-ledger signature the known-word halos were drawn for
# current biome theme colours
var _glow := Color(0.96, 0.80, 0.36)
var _orb_base := Color(0.14, 0.11, 0.05)
var _accent := Color(0.96, 0.80, 0.36)
var _fog := Color(0.42, 0.42, 0.46)   # unattended ball tint; re-derived per biome in _apply_theme


func _ready() -> void:
	# "2D is being deprecated" (owner ruling, 2026-08-06): SelectionButtonRow-based HUD
	# rows look this group up to defer taps that actually land on a live 3D pick target
	# (see has_pickable_target/receive_deferred_tap below) instead of letting a fixed
	# HUD band silently steal a tap meant for a drifting orb.
	add_to_group("quantum_field_3d")
	stretch = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	_sv = SubViewport.new()
	_sv.own_world_3d = true
	_sv.transparent_bg = false
	_sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_sv.msaa_3d = Viewport.MSAA_4X
	add_child(_sv)

	_world = Node3D.new()
	_sv.add_child(_world)
	_cam = Camera3D.new()
	_cam.position = CAM_BASE_POS
	_cam.fov = 54.0
	_world.add_child(_cam)
	_cam.look_at(Vector3(0, -0.45, 0), Vector3.UP)   # slight top-down so Bloch spheres read as spheres

	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	# Mini-Metro clarity: a clean dark canvas, bright even light so flat colours read bold,
	# and NO bloom/glow haze (vibrant colour does the work, not glow).
	env.background_color = Color(0.10, 0.11, 0.14)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.80, 0.82, 0.92)
	env.ambient_light_energy = 0.85
	env.glow_enabled = false
	we.environment = env
	_world.add_child(we)

	# (no DirectionalLight3D: every material in this renderer is UNSHADED by design —
	# the light rig that used to sit here was dead weight)

	_pivot = Node3D.new()
	_pivot.position = PIVOT_BASE   # sit the field below the top HUD chrome
	_world.add_child(_pivot)
	# A sibling of the pivot: it copies the pivot's turn each tick, and time runs along one fixed
	# axis, the camera's home view direction, whatever the orbit or zoom.
	_waterfall = FieldWaterfall.new()
	_waterfall.time_axis = (CAM_LOOK_AT - CAM_BASE_POS).normalized()
	_world.add_child(_waterfall)
	_live = Node3D.new()
	_pivot.add_child(_live)
	_build_cage_meshes()

	# manifold edges: live mutual-information correlation lines, rebuilt each frame
	_edges = MeshInstance3D.new()
	_edges.mesh = ImmediateMesh.new()
	var emat := StandardMaterial3D.new()
	emat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	emat.vertex_color_use_as_albedo = true
	emat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_edges.material_override = emat
	_live.add_child(_edges)

	# metro lines: static Hamiltonian-coupling edges — the biome's PERMANENT wiring
	# (icons.json), distinct from the live MI overlay above. Offset onto its own parallel
	# track (LINE_TRACK_OFFSET) so a coupled pair that's ALSO correlated never renders as
	# one overlapping line — see _perp_offset.
	_metro_mesh = MeshInstance3D.new()
	_metro_mesh.mesh = ImmediateMesh.new()
	var mmat := StandardMaterial3D.new()
	mmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mmat.vertex_color_use_as_albedo = true
	mmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_metro_mesh.material_override = mmat
	_live.add_child(_metro_mesh)

	# live Bloch state-vector lines + fading trails (centre → the evolving state point),
	# rebuilt every frame so the picture IS the physics simulation, not a decorative spin
	_vectors = MeshInstance3D.new()
	_vectors.mesh = ImmediateMesh.new()
	var vmat := StandardMaterial3D.new()
	vmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	vmat.vertex_color_use_as_albedo = true
	vmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_vectors.material_override = vmat
	_live.add_child(_vectors)

	# live chain-swipe thread: a gold line through the orbs the current drag has gathered
	# (2+ orbs on release builds a bell/cluster gate).
	_chain_mesh = MeshInstance3D.new()
	_chain_mesh.mesh = ImmediateMesh.new()
	var cmat := StandardMaterial3D.new()
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.vertex_color_use_as_albedo = true
	cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_chain_mesh.material_override = cmat
	_live.add_child(_chain_mesh)

	# THE selection cursor: a circle on the CAMERA, not a mesh on the ball.
	# A filled gold shell sat on the globe and hid the plot; a 3D torus
	# read as a second ripeness ring. This overlay strokes around the
	# qubit's screen position so the Bloch ball stays fully visible.
	_sel_reticle = CameraReticle.new()
	_sel_reticle.host = self
	_sel_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sel_reticle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_sel_reticle)


# ------------------------------------------------- interface (FarmView contract)
func connect_to_farm(farm: Node) -> void:
	if farm_ref != farm:
		if is_instance_valid(farm_ref):
			_disconnect_reveal_signals(farm_ref)
		_last_biome = ""
	farm_ref = farm
	_connect_reveal_signals(farm_ref)


func _connect_reveal_signals(farm: Node) -> void:
	if farm == null:
		return
	if farm.has_signal("plot_revealed") and not farm.plot_revealed.is_connected(_on_plot_revealed):
		farm.plot_revealed.connect(_on_plot_revealed)
	if farm.has_signal("plot_unrevealed") and not farm.plot_unrevealed.is_connected(_on_plot_unrevealed):
		farm.plot_unrevealed.connect(_on_plot_unrevealed)
	if farm.has_signal("terminal_released") and not farm.terminal_released.is_connected(_on_terminal_released):
		farm.terminal_released.connect(_on_terminal_released)
	if farm.has_signal("biome_icons_changed") and not farm.biome_icons_changed.is_connected(_on_biome_icons_changed):
		farm.biome_icons_changed.connect(_on_biome_icons_changed)
	# The rail is the parent ring (TYUIOP): charting or culling a place must reflow
	# the orbs even while the active biome stays put. Blanking _last_biome forces the
	# next tick's full rebuild (the fade-in guard reads _last_biome != "", so no
	# spurious fade).
	if farm.has_signal("world_tree_changed") and not farm.world_tree_changed.is_connected(_on_world_tree_changed):
		farm.world_tree_changed.connect(_on_world_tree_changed)


func _on_world_tree_changed() -> void:
	_last_biome = ""


## A biome's icon set changed: forget what was drawn so the next tick redraws.
func _on_biome_icons_changed(_biome_name: String) -> void:
	_drawn_register_layout_revision = null


func _disconnect_reveal_signals(farm: Node) -> void:
	if farm == null:
		return
	if farm.has_signal("plot_revealed") and farm.plot_revealed.is_connected(_on_plot_revealed):
		farm.plot_revealed.disconnect(_on_plot_revealed)
	if farm.has_signal("terminal_released") and farm.terminal_released.is_connected(_on_terminal_released):
		farm.terminal_released.disconnect(_on_terminal_released)
	if farm.has_signal("biome_icons_changed") and farm.biome_icons_changed.is_connected(_on_biome_icons_changed):
		farm.biome_icons_changed.disconnect(_on_biome_icons_changed)
	if farm.has_signal("world_tree_changed") and farm.world_tree_changed.is_connected(_on_world_tree_changed):
		farm.world_tree_changed.disconnect(_on_world_tree_changed)


## Cosmetic reveal state. Fail OPEN
## (visible) when no farm is connected — a bare field without a farm must never
## render empty by accident.
func _is_plot_revealed(grid_pos: Vector2i) -> bool:
	if farm_ref and farm_ref.has_method("is_plot_revealed"):
		return farm_ref.is_plot_revealed(grid_pos)
	return true


func _on_plot_revealed(grid_pos: Vector2i) -> void:
	for b in _bubbles:
		if b.get("grid_pos") == grid_pos:
			_set_bubble_revealed(b, true)
	_update_selection_visuals()


func _on_plot_unrevealed(grid_pos: Vector2i) -> void:
	for b in _bubbles:
		if b.get("grid_pos") == grid_pos:
			_set_bubble_revealed(b, false)
	_update_selection_visuals()


## HARVEST pops the bubble back to unattended fog — the register persists, only the
## cosmetic reveal state resets.
func _on_terminal_released(grid_pos: Vector2i, _terminal_id: String, _credits_earned: int) -> void:
	# Farm.revealed_plots is the reveal authority _spawn()/_rebuild() read back from
	# (see _is_plot_revealed above). Without clearing it here too, a later rebuild of
	# this biome (switching the active-biome view to explore elsewhere and back) reads
	# the still-true entry and re-paints full glow, undoing the grey.
	if farm_ref and farm_ref.has_method("unreveal_plot"):
		farm_ref.unreveal_plot(grid_pos)
	for b in _bubbles:
		if b.get("grid_pos") == grid_pos:
			_set_bubble_revealed(b, false)
	_update_selection_visuals()


## THE reveal authority for an orb's presentation. `b.revealed` is the single flag every
## reveal-gated channel reads (via _bubble_shown) — it used to be inferred from
## `b.mesh.visible`, which stopped being a truthful proxy the moment unattended ground
## started drawing a ball (owner ruling 2026-08-11). An inferred flag that quietly means
## two things is exactly the split authority this codebase keeps paying for, so it is
## stored once, here, and read everywhere else.
##
## Attended: the full instrument — translucent Bloch ball, equator, measurement axis, both
## pole emoji, the live state dot, the gold ripeness ring.
## Unattended: the BALL ONLY, dimmed and unlabelled. The shape of the biome is constant;
## attendance adds the labels and the readouts, it does not conjure the ground.
func _set_bubble_revealed(b: Dictionary, revealed: bool) -> void:
	b["revealed"] = revealed
	# Everything that READS state stays gated on attendance — an unattended register must
	# not display physics the player has not looked at yet.
	for k in ["np", "spr", "dot", "cage"]:
		var node = b.get(k)
		if node != null and is_instance_valid(node):
			node.visible = revealed
	# The ball itself is the ground, and ground does not come and go.
	var mesh = b.get("mesh")
	if mesh == null or not is_instance_valid(mesh):
		return
	mesh.visible = true
	var mat = mesh.material_override
	if mat is StandardMaterial3D:
		(mat as StandardMaterial3D).albedo_color = (
			Color(_glow.r, _glow.g, _glow.b, 0.12) if revealed
			else Color(_fog.r, _fog.g, _fog.b, FOG_ALPHA)
		)
	# A trail accumulated while attended would otherwise hang in the air over fog after a
	# harvest pops the bubble back to unattended.
	if not revealed:
		b["trail"] = []
	var slot_lbl = b.get("slot_lbl")
	if slot_lbl != null and is_instance_valid(slot_lbl):
		# Fog balls wear the select letter in the middle; attended orbs already
		# have pole emojis, so the letter steps aside.
		slot_lbl.visible = not revealed


func teardown() -> void:
	_reset_waterfall()
	_disconnect_reveal_signals(farm_ref)
	_clear_bubbles()
	_clear_portals()
	_clear_fractal_portals()
	farm_ref = null


## Multi-select (checkbox) channel, fed by
## PlotGridDisplay.plot_selection_changed via FarmView. The rack still owns checkbox STATE;
## the field just mirrors it so batch verbs read against a visible set.
func _on_plot_selection_changed(grid_pos: Vector2i, is_selected: bool) -> void:
	if is_selected:
		selected_plot_positions[grid_pos] = true
	else:
		selected_plot_positions.erase(grid_pos)
	_queue_reticle_redraw()


## Focused-plot channel (the single cursor, keyboard G-; or tap) — fed by
## QII.selection_changed via FarmView. Drives the selection ring and which orb shows its
## descend satellite (selected-orb-only, owner default 2026-08-04: satellites on every orb
## both stole clicks from the orb's outer half and read as clutter).
func set_focused_plot(plot_idx: int, biome_name: String) -> void:
	_sel_plot_idx = plot_idx
	_sel_biome = biome_name
	_update_selection_visuals()


func _selected_plot() -> Dictionary:
	if _sel_plot_idx < 0:
		return {}
	if _sel_biome != "" and _last_biome != "" and _sel_biome != _last_biome:
		return {}
	for b in _plots:
		if b.grid_pos.x == _sel_plot_idx:
			return b
	return {}


func _update_selection_visuals() -> void:
	_update_descend_visibility()
	_queue_reticle_redraw()


## Descend satellites show ONLY on the focused, revealed orb — they exist as an affordance
## for "descend into THIS register", not as a permanent constellation.
func _update_descend_visibility() -> void:
	var sel := _selected_plot()
	var sel_reg: int = int(sel.get("reg", -1))
	for dp in _descend_portals:
		var b := _bubble_for_reg(int(dp.register_id))
		var vis: bool = (not b.is_empty()) and _bubble_shown(b) \
			and int(dp.register_id) == sel_reg
		for k in ["mesh", "ring", "sprite"]:
			var node = dp.get(k)
			if node != null and is_instance_valid(node):
				node.visible = vis


func _bubble_for_reg(reg: int) -> Dictionary:
	for b in _bubbles:
		if int(b.reg) == reg:
			return b
	return {}


## B-microscope contract: deep-physics webs
## (MI edges, state vectors + trails) draw only while B is open.
func on_overlay_changed(overlay_name: String, is_open: bool) -> void:
	if overlay_name == "biome_detail":
		show_inspection_layers = is_open
		_mi_dirty = true


## E-pause contract: 0 freezes the live state
## trail + force dynamics so a paused game LOOKS paused.
func set_time_flow_scale(s: float) -> void:
	_time_scale = s


## The shell's hold, as a connection that goes with this renderer when it is freed.
func set_world_held(is_held: bool) -> void:
	set_time_flow_scale(0.0 if is_held else 1.0)


## Route a renderer-side refusal (e.g. the fractal depth cap) to the player as a toast —
## a click that does nothing and says nothing is a silent hindrance (anti-gating law).
func _toast(msg: String) -> void:
	if msg == "":
		return
	var tree := get_tree()
	var app = tree.get_first_node_in_group("app_root") if tree else null
	var shell = app.player_shell if app != null and ("player_shell" in app) else null
	if shell != null and shell.has_method("show_hint"):
		# importance=2 (teal) — PlayerShell.show_hint() silently discards importance<2
		# ("logged only; no toast is shown"), its own default. Every OTHER call site in
		# the codebase passes 2+ explicitly; this one didn't, so every _toast() from this
		# file — including the pre-existing depth-cap refusal below — has been invisible
		# since it was added (caught live: a miss-tap toast never appeared on screen).
		shell.show_hint("[color=#8899aa]•[/color] %s" % msg, 2)


## Centre the field on the PLAY AREA, not the window: top chrome (resource bar + TimeBar
## placeholder + menu/clock band, 2026-08-25) still outweighs bottom chrome (QERF + the
## hat/mode band, 2026-08-24 re-band) at typical resolutions, so the window centre sits
## above the usable strip's centre, sliding top orbs under the HUD — CENTER_BIAS_DOWN_PX
## nudges the pivot a touch further down than the pure midpoint for that reason. Camera
## h/v_offset pans the frame so the pivot projects at
## UILayoutManager.get_play_area_center() — unproject_position
## includes the offsets, so picking stays exact. The standalone cognifold instrument has
## no shell/layout manager and keeps the plain window-centred frame.
func _update_camera_framing() -> void:
	if _cam == null or size.y < 4.0:
		return
	var lm = _layout_manager_ref()
	if lm == null or not lm.has_method("get_play_area_center"):
		return
	var pc: Vector2 = lm.get_play_area_center()
	# Vertically, defer to the HUD's own owner: ActionBarManager knows where its rows
	# actually sit, and play_area_rect does not (see get_free_band — #520). Horizontally
	# the HUD spans the full width and constrains nothing, so play_area_center.x stands.
	var abm = _action_bars_ref()
	if abm != null and abm.has_method("get_free_band"):
		var band: Vector2 = abm.get_free_band()
		band = band.clamp(Vector2.ZERO, Vector2(size.y, size.y))
		if band.y - band.x > MIN_FIELD_BAND_PX:
			# Deliberate nudge below the pure geometric midpoint (2026-08-25,
			# owner ask): a mathematically-centered pivot still READS a touch
			# high once the top chrome outweighs the bottom (resource strip +
			# TimeBar + 2 chip bands vs QERF + hat/mode) — this is perceptual
			# balance, not a bug fix. Zero it out if it overshoots on review.
			pc.y = (band.x + band.y) * 0.5 + CENTER_BIAS_DOWN_PX
	var vc: Vector2 = size * 0.5
	var dist := (_cam.position - _pivot.position).length()   # camera → pivot origin
	var world_per_px := 2.0 * dist * tan(deg_to_rad(_cam.fov * 0.5)) / size.y
	# camera pans opposite to where the subject should appear: play-centre right of the
	# window centre → camera left; play-centre BELOW (screen y grows down) → camera up.
	_cam.h_offset = -(pc.x - vc.x) * world_per_px
	_cam.v_offset = (pc.y - vc.y) * world_per_px


var _lm_cache: Node = null
func _layout_manager_ref() -> Node:
	if _lm_cache != null and is_instance_valid(_lm_cache):
		return _lm_cache
	var tree := get_tree()
	if tree == null:
		return null
	var fv = tree.get_first_node_in_group("farm_view")
	var shell = fv.shell if fv != null and ("shell" in fv) else null
	_lm_cache = shell.layout_manager if shell != null and ("layout_manager" in shell) else null
	return _lm_cache


## The HUD's own row owner — the only thing that knows where the chrome really is.
## Not cached: ActionBarManager is a RefCounted held by PlayerShell, and a shell rebuild
## replaces it. The lookup is two hops off a group, once per frame.
func _action_bars_ref():
	var tree := get_tree()
	if tree == null:
		return null
	var fv = tree.get_first_node_in_group("farm_view")
	var shell = fv.shell if fv != null and ("shell" in fv) else null
	return shell.action_bar_manager if shell != null and ("action_bar_manager" in shell) else null


# ----------------------------------------------------------- farm/biome access
func _farm_grid():
	if farm_ref == null or not is_instance_valid(farm_ref):
		return null
	return farm_ref.grid if ("grid" in farm_ref) else null


func _get_active_biome():
	# Authority: ActiveBiomeManager owns the active biome NAME; Farm.grid (a FarmGrid)
	# maps name -> biome object with the live viz_cache.
	#
	# THE ONE RULE (#519): substitute another biome only when the authority has no
	# opinion about THIS grid. If ABM names a biome and the grid holds it, that biome
	# is the only honest thing to draw — if it isn't renderable yet we draw NOTHING and
	# say why, because drawing a neighbour instead renders a country the player is not
	# standing in and speaks no refusal (cf. #141 hard-fail silent fallbacks).
	# The fall-through is still load-bearing for the standalone cognifold instrument
	# (CognifoldTraceView's grid holds "belief-field: <world>", a name ABM never knows),
	# which is exactly the "no opinion about this grid" case.
	var grid = _farm_grid()
	if grid == null:
		_field_blocked = "no farm grid"
		return null
	var abm = get_node_or_null("/root/ActiveBiomeManager")
	var want := ""
	if abm != null and abm.has_method("get_active_biome"):
		want = str(abm.get_active_biome())
	if want != "" and grid.has_method("get_biome"):
		var b = grid.get_biome(want)
		if b != null:
			# This grid IS the world ABM governs. Its answer is final.
			if _biome_ok(b):
				_field_blocked = ""
				return b
			_field_blocked = "%s not renderable: %s" % [want, _biome_gap(b)]
			return null
	if grid.has_method("get_all_biomes"):
		for bb in grid.get_all_biomes().values():
			if _biome_ok(bb):
				_field_blocked = ""
				return bb
	_field_blocked = "no renderable biome in grid" if want == "" else \
		"%s is not in this grid, and nothing here is renderable" % want
	return null


func _biome_ok(b) -> bool:
	return b != null and is_instance_valid(b) and ("viz_cache" in b) and b.viz_cache != null \
		and b.viz_cache.has_metadata() and b.viz_cache.get_num_qubits() > 0


## Which link of _biome_ok's chain broke — the sentence the field says instead of
## quietly drawing somewhere else.
func _biome_gap(b) -> String:
	if b == null or not is_instance_valid(b):
		return "no biome object"
	if not ("viz_cache" in b) or b.viz_cache == null:
		return "no viz_cache"
	if not b.viz_cache.has_metadata():
		return "viz_cache carries no axes yet"
	if b.viz_cache.get_num_qubits() <= 0:
		return "viz_cache reports 0 registers"
	return "unknown"


# ------------------------------------------------------------------- rendering
func _emoji_tex(e: String) -> Texture2D:
	if e == "":
		return null
	return EmojiRegistry.shared().get_texture(e)


func _apply_theme(biome_name: String) -> void:
	# Orb glows in the biome's theme hue; the ripeness ring stays the global gold accent.
	var theme: Dictionary = BVT.get_theme(biome_name)
	var hue: float = float(theme.get("base", Color(0.1, 0.1, 0.1)).h)
	# _glow: vibrant self-light kept bold on the shaded side; _orb_base: the flat albedo.
	_glow = Color.from_hsv(hue, 0.85, 0.95)
	_orb_base = Color.from_hsv(hue, 0.82, 0.74)
	_accent = theme.get("accent", Color(0.98, 0.82, 0.30))
	# Unattended ground keeps the biome's hue so the fog still reads as THIS country, but
	# drained of saturation and light so it never competes with a live register.
	_fog = Color.from_hsv(hue, FOG_SAT, FOG_VAL)


func _rebuild(biome, preserve_positions: bool = false) -> void:
	var previous := {}
	if preserve_positions:
		for b in _bubbles:
			previous[b.grid_pos] = b
	_clear_bubbles()
	var vc = biome.viz_cache
	_register_count = vc.get_num_qubits()
	var grid = _farm_grid()
	var positions: Array[Vector2i] = []
	if grid.has_method("get_plot_positions_for_biome"):
		positions = grid.get_plot_positions_for_biome(_last_biome)
	# Standalone cognifold and fractal worlds can have registers without farm plots.
	var has_assignments := not positions.is_empty()
	if not has_assignments:
		for reg in range(_register_count):
			positions.append(Vector2i(reg, 0))

	var count := positions.size()
	# The graph's centre of mass is the pivot (the force step pins it), so the camera never
	# needs an offset: a lone register sits on the pivot.
	_set_orbit_anchor(Vector3.ZERO)

	for i in range(count):
		var grid_pos := positions[i]
		# Every plot starts on the shelf at its own slot; a LIT register leaves it for the graph
		# on the first tick that reads it (_apply_force_layout).
		var pos := FFL.shelf_position(i, count)
		var reg := int(PRR.resolve(farm_ref, grid_pos).register_id) if has_assignments else i
		if reg < 0 or reg >= _register_count:
			var label := _spawn_slot_label(grid_pos.x, pos)
			label.modulate.a = 0.68
			_plots.append({"grid_pos": grid_pos, "mesh": label, "slot": i, "shelf_n": count})
			continue
		var axis = vc.get_axis(reg)
		var north_e := str(axis.get("north", "")) if typeof(axis) == TYPE_DICTIONARY else ""
		var south_e := str(axis.get("south", "")) if typeof(axis) == TYPE_DICTIONARY else ""
		_spawn(reg, pos, north_e, south_e, grid_pos)
		var bubble: Dictionary = _bubbles.back()
		bubble["slot"] = i
		bubble["shelf_n"] = count
		var old: Dictionary = previous.get(grid_pos, {})
		if not old.is_empty() and old.reg == reg and bool(old.get("in_graph", false)):
			# Same register, same plot: it stays where the graph had it.
			bubble.pos = old.pos
			bubble["in_graph"] = true
			for k in ["shown_p0", "size_s", "p_s"]:
				if old.has(k):
					bubble[k] = old[k]
			_reposition_bubble_visuals(bubble)
		_plots.append(bubble)
	_sim_acc = 0.0
	_evo_seen = -1.0
	_sample_due = true


## Move the orbit pivot (and the camera, rigidly) to `anchor`, an offset from the base
## framing. The camera keeps its orientation and distance, so framing/picking math holds.
func _set_orbit_anchor(anchor: Vector3) -> void:
	if _pivot == null or _cam == null:
		return
	_pivot.position = PIVOT_BASE + anchor
	_orbit_anchor = anchor
	_cam.position = CAM_BASE_POS * _cam_dist_scale + anchor


func _spawn(reg: int, pos: Vector3, north_emoji: String, south_emoji: String, grid_pos: Vector2i) -> void:
	# ── BLOCH SPHERE — every element maps to a physical quantity ──────────────────
	# translucent ball = this register's STATE SPACE (the Bloch ball); tint = its biome.
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new(); sm.radius = R; sm.height = R * 2.0
	sm.radial_segments = 32; sm.rings = 20
	mi.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED   # see the far wall + the vector inside
	mat.albedo_color = Color(_glow.r, _glow.g, _glow.b, 0.12)
	mi.material_override = mat
	mi.position = pos
	_live.add_child(mi)

	# known-word halo (#105): a steady
	# pale shell behind the ball when this register's word is in your vocabulary —
	# ProbeActions.word_known, the same check that pays the strike multiplier.
	var halo := MeshInstance3D.new()
	var hm := SphereMesh.new(); hm.radius = R * 1.24; hm.height = R * 2.48
	hm.radial_segments = 24; hm.rings = 12
	halo.mesh = hm
	var hmat := StandardMaterial3D.new()
	hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hmat.cull_mode = BaseMaterial3D.CULL_FRONT   # back faces only: a soft disc behind the ball
	var kc: Color = QuantumVisualGrammar.COLOR_KNOWN_WORD
	hmat.albedo_color = Color(kc.r, kc.g, kc.b, 0.24)
	halo.material_override = hmat
	halo.position = pos
	halo.visible = false
	_live.add_child(halo)

	# poles: |0⟩ = north emoji (top), |1⟩ = south emoji (bottom) — the basis observables
	var np := _pole_sprite(north_emoji, pos + Vector3(0, R + 0.12, 0), 0.5)
	var spr := _pole_sprite(south_emoji, pos + Vector3(0, -(R + 0.12), 0), 0.38)

	# THE STATE: a bright point at the real (x,y,z) inside the ball (positioned live in
	# _process); a line + fading trail are drawn from the centre by _update_vectors.
	# Its distance from centre = purity/coherence r; its motion IS the physics evolving.
	var dot := MeshInstance3D.new()
	var dm := SphereMesh.new(); dm.radius = 0.05; dm.height = 0.1
	dot.mesh = dm
	var dmat := StandardMaterial3D.new(); dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.albedo_color = Color(1, 1, 1)
	# #302: pole emoji ignore depth (so they read through the ball) and sit in the alpha
	# pass, so an opaque dot would always lose to them. The dot joins the alpha pass at a
	# higher render_priority: drawn after every emoji, still depth-tested against the rest.
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.render_priority = DOT_PRIORITY
	dot.material_override = dmat
	dot.position = pos
	_live.add_child(dot)

	var cage := _spawn_cage(pos)

	var slot_lbl := _spawn_slot_label(grid_pos.x, pos)
	var b := {"reg": reg, "mesh": mi, "halo": halo, "known": false, "shared": false, "np": np,
		"spr": spr, "dot": dot, "cage": cage, "lit": false, "pos": pos, "in_graph": false, "grid_pos": grid_pos,
		"trail": [], "north_e": north_emoji, "south_e": south_emoji, "revealed": false,
		"slot_lbl": slot_lbl}
	_bubbles.append(b)
	# Attend-on-action (owner ruling 2026-08-02): a register stays UNLABELLED until the
	# player actually attends its plot — the reveal gate is what
	# "attended" means here. Since 2026-08-11 the ball itself always
	# draws (dimmed), so the biome's shape is constant and every plot has a click target.
	# The SLOT LETTER stays on unattended fog so G H J K L ; are findable.
	_set_bubble_revealed(b, _is_plot_revealed(grid_pos))
	_apply_known_glow(b)


## Known-word glow (#105): on iff this register's axis is in the incorporation
## ledger. Derived from the vocabulary alone, so the same rule lights the Demos,
## the Village and the Forest — and fog too: you recognise your own word in the
## ground before you have explored what it is doing.
func _apply_known_glow(b: Dictionary) -> void:
	var tier := str(ProbeActions.vocabulary_tier(farm_ref, str(b.get("north_e", "")), str(b.get("south_e", ""))).get("tier", "none"))
	var known := tier == ProbeActions.TIER_ICON
	var shared := tier == ProbeActions.TIER_EMOJI
	b["known"] = known
	b["shared"] = shared
	var halo = b.get("halo")
	if halo != null and is_instance_valid(halo):
		halo.visible = known or shared
		# Full lime shell for a known word; a faint one for a shared emoji.
		var hmat = halo.material_override
		if hmat != null:
			var kc: Color = QuantumVisualGrammar.COLOR_KNOWN_WORD if known else QuantumVisualGrammar.COLOR_SHARED_EMOJI
			hmat.albedo_color = Color(kc.r, kc.g, kc.b, 0.24 if known else 0.07)


## The ledger only changes on an incorporate (or a load), so the halos are
## redrawn when its contents change, not every frame.
func _ledger_sig() -> int:
	if farm_ref == null or not is_instance_valid(farm_ref) or not ("incorporated_icons" in farm_ref):
		return 0
	return farm_ref.incorporated_icons.hash()


## Registers (of the biome on screen) whose shared-emoji highlight is lit.
func shared_emoji_regs() -> Array:
	var out: Array = []
	for b in _bubbles:
		if bool(b.get("shared", false)):
			out.append(int(b.reg))
	return out


## Registers (of the biome on screen) whose known-word halo is lit.
func known_glow_regs() -> Array:
	var out: Array = []
	for b in _bubbles:
		if bool(b.get("known", false)):
			out.append(int(b.reg))
	return out


func _spawn_slot_label(column: int, pos: Vector3) -> Label3D:
	var lbl := Label3D.new()
	lbl.text = SLOT_KEYS[column] if column >= 0 and column < SLOT_KEYS.size() else str(column)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.font_size = 64
	lbl.pixel_size = 0.0034
	lbl.outline_size = 12
	lbl.modulate = SLOT_LABEL_COLOR
	lbl.position = pos
	_live.add_child(lbl)
	return lbl


## What a struck plot has banked for Q: one emoji + count per resource, beside
## the ball. The qubit stays live under it (waiting between strikes pays more),
## so the badge sits alongside the bubble, never replaces it. Rebuilt only when
## the bank's contents change.
func _update_bank_badge(b: Dictionary, bname: String) -> void:
	var totals: Dictionary = {}
	if farm_ref != null and is_instance_valid(farm_ref) and farm_ref.get("terminal_pool") != null:
		var term = farm_ref.terminal_pool.get_terminal_for_register(int(b.reg), bname)
		if term != null and term.has_method("banked_totals"):
			totals = term.banked_totals()
	var sig := str(totals)
	if sig == str(b.get("bank_sig", "{}")) and b.get("bank_nodes") != null:
		return
	b["bank_sig"] = sig
	for n in b.get("bank_nodes", []):
		if n != null and is_instance_valid(n):
			n.queue_free()
	var nodes: Array = []
	var row := 0
	for emoji in totals:
		if row >= 3:
			break
		var at: Vector3 = b.pos + Vector3(R + 0.3, 0.2 - 0.3 * row, 0)
		var sp := _pole_sprite(str(emoji), at, 0.3)
		if sp != null:
			nodes.append(sp)
		var lbl := Label3D.new()
		lbl.text = "×%d" % int(totals[emoji])
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.font_size = 64
		lbl.pixel_size = 0.0034
		lbl.outline_size = 12
		lbl.modulate = SLOT_LABEL_COLOR
		lbl.position = at + Vector3(0.28, 0, 0)
		_live.add_child(lbl)
		nodes.append(lbl)
		row += 1
	b["bank_nodes"] = nodes


## The record's gate (GlyphReading `lit`): a revealed register draws its reading.
## Attention is one state (a probe is bound), so nothing dims once it is struck.
## Fog is still fog (_set_bubble_revealed).
func _update_attention_visual(b: Dictionary, bname: String) -> void:
	b["lit"] = bool(b.get("revealed", false))
	# The chart holds this register's probe (a charted icon hangs from it): the
	# plot stays attended, marked as held rather than as the player's own.
	var held := false
	if farm_ref != null and is_instance_valid(farm_ref) and farm_ref.get("terminal_pool") != null:
		var term = farm_ref.terminal_pool.get_terminal_for_register(int(b.reg), bname)
		held = term != null and bool(term.held_by_chart)
	b["held_by_chart"] = held
	# The mark: a glyph of the glyph language under the ball, made on first need,
	# shown only while the chart holds the probe. The chart commits a probe here and
	# Gather pays it without letting it go: the verb commit, 📌 (docs/GLYPH_LANGUAGE.md,
	# §7). No English word is drawn on the field; with no picture for the glyph the
	# plot wears no mark (dark, never a stand-in word).
	var mark = b.get("held_mark")
	if held and (mark == null or not is_instance_valid(mark)):
		var glyph: String = GlyphLanguage.VERBS[HELD_MARK_VERB]
		var sp := _pole_sprite(glyph, b.pos + Vector3(0, -(R + 0.22), 0), 0.3)
		if sp != null:
			b["held_mark"] = sp
			b["held_mark_glyph"] = glyph
			mark = sp
	if mark != null and is_instance_valid(mark):
		mark.visible = held and _bubble_shown(b)


func _queue_reticle_redraw() -> void:
	if _sel_reticle != null and is_instance_valid(_sel_reticle):
		_sel_reticle.queue_redraw()


func _pole_sprite(e: String, at: Vector3, sz: float) -> Sprite3D:
	var tex := _emoji_tex(e)
	if tex == null:
		return null
	var sp := Sprite3D.new()
	sp.texture = tex
	sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sp.shaded = false
	sp.no_depth_test = true
	sp.render_priority = 0   # below DOT_PRIORITY: the state dot always draws over its emoji (#302)
	sp.pixel_size = sz / float(max(8, tex.get_width()))
	sp.position = at
	_live.add_child(sp)
	return sp


func _clear_bubbles() -> void:
	_end_chain()
	for plot in _plots:
		if not plot.has("reg") and is_instance_valid(plot.mesh):
			plot.mesh.queue_free()
	_plots.clear()
	_face.clear()
	for b in _bubbles:
		for k in ["mesh", "halo", "np", "spr", "dot", "cage",
				"slot_lbl", "held_mark"]:
			if b.get(k) != null and is_instance_valid(b[k]):
				b[k].queue_free()
		for n in b.get("bank_nodes", []):
			if n != null and is_instance_valid(n):
				n.queue_free()
	_bubbles.clear()
	_mi_segs.clear()
	_mi_dirty = true
	_metro_segs.clear()
	_metro_dirty = true
	_ties_by_reg.clear()
	_target_by_reg.clear()
	_clear_lindblad_glyphs()


# ------------------------------------------------------- fractal biome portals
## Every OTHER assigned biome becomes a labelled portal orb on the fixed left rail.
## Rail order = TYUIOP slot order, so the orb the copy names and the key it brackets
## always agree. An assigned slot whose biome isn't renderable yet (save/load, boot
## ordering) still gets a fog-styled placeholder orb: keyboard T/Y switches there
## regardless, so the mouse must be able to as well. Loaded non-slot biomes (fractal
## children) append below the slots with no key label.
func _rebuild_portals(active_name: String) -> void:
	_clear_portals()
	_clear_fractal_portals()
	var grid = _farm_grid()
	if grid == null or not grid.has_method("get_all_biomes"):
		return
	var by_name := {}
	for bb in grid.get_all_biomes().values():
		var loaded_nm := str(bb.get_biome_type()) if bb != null and bb.has_method("get_biome_type") else ""
		if loaded_nm != "":
			by_name[loaded_nm] = bb
	var entries := []   # {name, key, biome (null → placeholder)}
	var slotted := {}
	var ring: Array = farm_ref.parent_ring() if farm_ref != null and is_instance_valid(farm_ref) and farm_ref.has_method("parent_ring") else []
	for entry in ring:
		if not bool(entry.get("charted", false)):
			continue
		var nm := str(entry.get("name", ""))
		slotted[nm] = true
		if nm == active_name:
			continue
		var bb2 = by_name.get(nm)
		entries.append({"name": nm, "key": str(entry.get("key", "")),
			"biome": bb2 if _biome_ok(bb2) else null})
	for nm3 in by_name.keys():
		if str(nm3) == active_name or slotted.has(nm3):
			continue
		if not _biome_ok(by_name[nm3]):
			continue
		entries.append({"name": str(nm3), "key": "", "biome": by_name[nm3]})
	var n := entries.size()
	for i in range(n):
		# a fixed vertical "travel rail" down the empty left side — never occluded by the
		# field or its bloom, always clickable to dive into that biome. x=−4.2 mirrors the
		# ascend portal's +4.2 (the old −4.9 sat ~76% out toward the left edge and read as
		# a lopsided composition with ≥2 biomes loaded).
		var t := (float(i) + 0.5) / float(max(1, n))   # 0..1, centered
		var pos := Vector3(-4.2, 0.8 - t * 3.6, 0.0)
		var e: Dictionary = entries[i]
		if e.biome != null:
			_spawn_portal(e.biome, pos, str(e.key))
		else:
			_spawn_placeholder_portal(str(e.name), pos, str(e.key))

	_rebuild_fractal_portals(active_name)


## Icon→world nav (WorldTree/ProceduralIconBiome): a small indigo "descend"
## satellite next to every register (Chart on tap, real recursive depth — not the
## lateral sibling dive above), plus a single ascend portal when the graph you stand
## in has a parent graph (Up on tap). Descend satellites are
## children of _live, under _pivot (they orbit WITH their register); the ascend portal is fixed on _world
## like the sibling rail, since "leave this world" isn't tied to any one register.
## Depth-cap enforcement stays server-side in WorldTree — the
## renderer doesn't duplicate the cap check; a refused descend (success=false) surfaces
## the server's message as a toast in _try_pick (polish pass 2026-08-04).
func _rebuild_fractal_portals(active_name: String) -> void:
	for reg in _bubbles:
		_spawn_descend_portal(int(reg.reg), reg.pos, active_name, str(reg.get("north_e", "")))

	# An ascend portal whenever the graph you stand in has a parent graph.
	if farm_ref != null and is_instance_valid(farm_ref) and ("world_tree" in farm_ref) and farm_ref.world_tree != null:
		var here_id: String = farm_ref.world_tree.node_for_biome(active_name)
		if here_id != "" and farm_ref.world_tree.parent(here_id) != "":
			_spawn_ascend_portal()
	# Satellites spawn hidden; selection + reveal state decide which one shows.
	_update_selection_visuals()


func _spawn_descend_portal(register_id: int, base_pos: Vector3, biome_name: String, north_emoji: String = "") -> void:
	# Push the satellite further out along the same radial direction as its register orb —
	# purely geometric, no extra layout math needed.
	var dir := base_pos.normalized() if base_pos.length() > 0.01 else Vector3(0, 1, 0)
	var pos := base_pos + dir * 0.42

	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new(); sm.radius = 0.09; sm.height = 0.18
	sm.radial_segments = 14; sm.rings = 8
	mi.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = DESCEND_HUE_COLOR.darkened(0.35)
	mi.material_override = mat
	mi.position = pos
	mi.visible = false   # selected-orb-only: _update_descend_visibility decides
	_live.add_child(mi)

	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new(); tm.inner_radius = 0.10; tm.outer_radius = 0.125
	tm.rings = 32; tm.ring_segments = 10
	ring.mesh = tm
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.albedo_color = DESCEND_HUE_COLOR
	ring.material_override = rmat
	ring.position = pos
	ring.visible = false
	_live.add_child(ring)

	# label the satellite with the register's icon so it reads as "descend into THIS
	# register's world" instead of a meaningless indigo dot
	var sp: Sprite3D = null
	var tex := _emoji_tex(north_emoji)
	if tex != null:
		sp = Sprite3D.new()
		sp.texture = tex
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sp.shaded = false
		sp.no_depth_test = true
		sp.pixel_size = 0.16 / float(max(8, tex.get_width()))
		sp.position = pos
		sp.visible = false
		_live.add_child(sp)

	_descend_portals.append({"mesh": mi, "ring": ring, "sprite": sp, "pos": pos, "biome_name": biome_name, "register_id": register_id})


func _spawn_ascend_portal() -> void:
	var pos := Vector3(4.2, 1.6, 0.0)   # mirrors the sibling rail's −4.2
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new(); sm.radius = 0.20; sm.height = 0.40
	sm.radial_segments = 20; sm.rings = 12
	mi.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = CYAN.darkened(0.55)
	mi.material_override = mat
	mi.position = pos
	_world.add_child(mi)

	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new(); tm.inner_radius = 0.215; tm.outer_radius = 0.25
	tm.rings = 44; tm.ring_segments = 14
	ring.mesh = tm
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.albedo_color = CYAN
	ring.material_override = rmat
	ring.position = pos
	ring.rotation_degrees = Vector3(90, 0, 0)
	_world.add_child(ring)

	# "go back up" needs a glyph, not just a cyan dot
	var sp: Sprite3D = null
	var tex := _emoji_tex("⬆")
	if tex != null:
		sp = Sprite3D.new()
		sp.texture = tex
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sp.shaded = false
		sp.no_depth_test = true
		sp.pixel_size = 0.28 / float(max(8, tex.get_width()))
		sp.position = pos
		_world.add_child(sp)

	_ascend_portal = {"mesh": mi, "ring": ring, "sprite": sp, "pos": pos}


func _clear_fractal_portals() -> void:
	for p in _descend_portals:
		for k in ["mesh", "ring", "sprite"]:
			if p.get(k) != null and is_instance_valid(p[k]):
				p[k].queue_free()
	_descend_portals.clear()
	if _ascend_portal != null:
		for k in ["mesh", "ring", "sprite"]:
			if _ascend_portal.get(k) != null and is_instance_valid(_ascend_portal[k]):
				_ascend_portal[k].queue_free()
		_ascend_portal = null


func _spawn_portal(biome, pos: Vector3, key: String = "") -> void:
	var nm := str(biome.get_biome_type()) if biome.has_method("get_biome_type") else ""
	var theme: Dictionary = BVT.get_theme(nm)
	var hue: float = float(theme.get("base", Color(0.1, 0.1, 0.1)).h)
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new(); sm.radius = 0.19; sm.height = 0.38
	sm.radial_segments = 20; sm.rings = 12
	mi.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.from_hsv(hue, 0.5, 0.11)   # dark backing; colour is the ring
	mat.metallic = 0.0; mat.roughness = 0.75
	mat.rim_enabled = false
	mi.material_override = mat
	mi.position = pos
	_world.add_child(mi)   # on _world, NOT _pivot: portals stay a fixed nav ring, don't orbit

	# thin biome-colour identity ring (matches the field orbs' look)
	var pring := MeshInstance3D.new()
	var ptm := TorusMesh.new(); ptm.inner_radius = 0.205; ptm.outer_radius = 0.235
	ptm.rings = 44; ptm.ring_segments = 14
	pring.mesh = ptm
	var pmat := StandardMaterial3D.new()
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.albedo_color = Color.from_hsv(hue, 0.8, 0.85)
	pring.material_override = pmat
	pring.position = pos
	pring.rotation_degrees = Vector3(90, 0, 0)
	_world.add_child(pring)

	var emoji := ""
	if ("viz_cache" in biome) and biome.viz_cache != null and biome.viz_cache.get_num_qubits() > 0:
		var axis = biome.viz_cache.get_axis(0)
		emoji = str(axis.get("north", "")) if typeof(axis) == TYPE_DICTIONARY else ""
	var sp: Sprite3D = null
	var tex := _emoji_tex(emoji)
	if tex != null:
		sp = Sprite3D.new()
		sp.texture = tex
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sp.shaded = false
		sp.no_depth_test = true
		sp.pixel_size = 0.46 / float(max(8, tex.get_width()))   # bigger, clean icon
		sp.position = pos
		_world.add_child(sp)

	var lbl := _spawn_portal_label(nm, key, pos)
	_portals.append({"mesh": mi, "hue_ring": pring, "sprite": sp, "label": lbl,
		"name": nm, "key": key, "pos": pos, "placeholder": false})


## An assigned slot whose biome isn't renderable yet still needs a rail orb — the
## keyboard switches there regardless, so the mouse must too (mouse parity). Fog
## styling (FOG_SAT/FOG_VAL, same ruling as unattended registers): inert matter,
## not a live instrument. Clicking it runs the same dive; the field then says
## honestly why it can't draw the far side (_field_blocked / _biome_gap).
func _spawn_placeholder_portal(nm: String, pos: Vector3, key: String) -> void:
	var theme: Dictionary = BVT.get_theme(nm)
	var hue: float = float(theme.get("base", Color(0.1, 0.1, 0.1)).h)
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new(); sm.radius = 0.19; sm.height = 0.38
	sm.radial_segments = 20; sm.rings = 12
	mi.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color.from_hsv(hue, FOG_SAT, FOG_VAL, FOG_ALPHA)
	mi.material_override = mat
	mi.position = pos
	_world.add_child(mi)

	var pring := MeshInstance3D.new()
	var ptm := TorusMesh.new(); ptm.inner_radius = 0.205; ptm.outer_radius = 0.235
	ptm.rings = 44; ptm.ring_segments = 14
	pring.mesh = ptm
	var pmat := StandardMaterial3D.new()
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.albedo_color = Color.from_hsv(hue, FOG_SAT, FOG_VAL)
	pring.material_override = pmat
	pring.position = pos
	pring.rotation_degrees = Vector3(90, 0, 0)
	_world.add_child(pring)

	var lbl := _spawn_portal_label(nm, key, pos)
	_portals.append({"mesh": mi, "hue_ring": pring, "sprite": null, "label": lbl,
		"name": nm, "key": key, "pos": pos, "placeholder": true})


## The orb must say which country it is — "say the click" needs a name on screen,
## and the bracketed key keeps the keyboard copy honest (BiomeSelectionRow rendered
## "🌲 Starter Forest [T]"; the rail speaks RAW biome names, the same words the
## "→ Village" toast and the travel line already use). Label idiom:
## CognifoldForecastField's billboarded Label3D markers.
##
## Size (#256): see FieldLabelStyle — one readable base, multiplied by the HUD's
## get_text_scale() (2.2 on touch / phone viewports), pushed in via set_text_scale()
## by PlayerShell since Label3D is not a Control.
var text_scale: float = 1.0


func set_text_scale(s: float) -> void:
	s = maxf(s, 0.1)
	if is_equal_approx(s, text_scale):
		return
	text_scale = s
	for p in _portals:
		var lbl = p.get("label")
		if lbl != null and is_instance_valid(lbl):
			FieldLabelStyle.apply_portal(lbl, p.get("pos", Vector3.ZERO), text_scale)


func _spawn_portal_label(nm: String, key: String, pos: Vector3) -> Label3D:
	var lbl := Label3D.new()
	lbl.text = ("%s [%s]" % [nm, key]) if key != "" else nm
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	FieldLabelStyle.apply_portal(lbl, pos, text_scale)
	lbl.modulate = PORTAL_LABEL_COLOR
	_world.add_child(lbl)
	return lbl


func _clear_portals() -> void:
	for p in _portals:
		for k in ["mesh", "hue_ring", "sprite", "label"]:
			if p.get(k) != null and is_instance_valid(p[k]):
				p[k].queue_free()
	_portals.clear()
	_rail_hover_name = ""


## ObjectiveSpotlight's cross-biome cue lives HERE now: the bar's tab chip died with
## the bar, so the "go there" pulse breathes the named rail orb instead — same
## amplitude family as ObjectiveSpotlight.PULSE_SCALE (1.22), the field's per-frame
## animation style. Purely cosmetic (anti-gating law): reads, never writes.
func set_spotlight_biome(nm: String) -> void:
	if nm == _spotlight_biome:
		return
	_spotlight_biome = nm
	_spot_t = 0.0
	if nm == "":
		_reset_rail_scales()


func _tick_rail_spotlight(dt: float) -> void:
	if _spotlight_biome == "":
		return
	_spot_t += dt
	# 1.0 → 1.22 → 1.0 breath every 0.8s; cosine, so the loop seam never snaps.
	var s := 1.0 + 0.11 * (1.0 - cos(TAU * _spot_t / 0.8))
	for p in _portals:
		if str(p.name) != _spotlight_biome:
			continue
		for k in ["mesh", "hue_ring", "sprite", "label"]:
			if p.get(k) != null and is_instance_valid(p[k]):
				p[k].scale = Vector3.ONE * s


func _reset_rail_scales() -> void:
	for p in _portals:
		for k in ["mesh", "hue_ring", "sprite", "label"]:
			if p.get(k) != null and is_instance_valid(p[k]):
				p[k].scale = Vector3.ONE


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_tick_field(dt)
	_tick_rail_spotlight(dt)
	if _hold_armed and not _press_moved 			and float(Time.get_ticks_msec() - _press_msec) / 1000.0 >= PlotTile.LONG_PRESS_TIME:
		# Hold: fires at the mark with the button still down (the right-click verb).
		_hold_armed = false
		_hold_fired = true
		_try_pick(_press_pos, MOUSE_BUTTON_RIGHT, false)
	var used := Time.get_ticks_usec() - t0
	_cost_us["frames"] += 1
	_cost_us["tick"] += used
	_cost_us["tick_max"] = maxi(int(_cost_us["tick_max"]), used)
	FrameCostLedger.add_us("viz_field3d", used)
	var vc = get_node_or_null("/root/VerboseConfig")
	if vc and vc.has_method("hitch"):
		vc.hitch("viz_field3d", float(used) / 1000.0, {"bubbles": _bubbles.size()})


func _tick_field(dt: float) -> void:
	# Force sizing: if anchor resolution left us collapsed, re-assert the full-rect
	# anchors (the authority for our rect). The old fallback copied win.size — PHYSICAL
	# window pixels — into the 1280×720 canvas_items space, which shifted the render
	# down-right and zoomed it ~1.5× whenever it fired, permanently.
	if size.x < 4.0 or size.y < 4.0:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	elif _sv != null and Vector2(_sv.size) != size:
		# stretch=true must keep the render target in lockstep with the container —
		# any divergence breaks centring AND picking together (unproject vs ev.position).
		_sv.size = Vector2i(size)
	if _sel_reticle != null and is_instance_valid(_sel_reticle) and _sel_reticle.size != size:
		# Container parents can forget a non-viewport child's anchors; the
		# reticle has to cover the same pixels unproject_position speaks.
		_sel_reticle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_update_camera_framing()

	# _rebuild() below reads _is_plot_revealed(), which fails OPEN (visible) when
	# farm_ref is null — correct for the standalone cognifold instrument (no farm,
	# nothing to attend) but wrong here: FarmView's connect_to_farm() lands a few
	# frames after this node starts ticking, so the first rebuild used to fire with
	# farm_ref still unset and every plot came up pre-revealed, permanently (a
	# biome only rebuilds again on biome change). Wait for the real connection.
	if farm_ref == null or not is_instance_valid(farm_ref):
		# A farm that was here and is now gone means the world got swapped underneath
		# us. Freezing the last render would keep a dead world on screen and let the
		# player go on clicking it (#519) — drop it and say so instead.
		if not _plots.is_empty():
			_clear_bubbles()
			_clear_portals()
			_clear_fractal_portals()
			_reset_waterfall()
			_last_biome = ""
			_field_blocked = "the farm this field was wired to is gone"
		return

	var biome = _get_active_biome()
	if biome == null:
		if is_instance_valid(_waterfall):
			_waterfall.reset()
		return
	var bname := ""
	if biome.has_method("get_biome_type"):
		bname = str(biome.get_biome_type())
	var vc = biome.viz_cache
	# Standalone trace caches can keep the same register layout across frames.
	var layout_revision = vc.get("register_layout_revision")
	if bname != _last_biome or _bubbles.is_empty() or _drawn_viz_cache != vc \
			or _drawn_register_layout_revision != layout_revision \
			or _register_count != vc.get_num_qubits():
		var switched := _last_biome != "" and bname != _last_biome
		var tr := Time.get_ticks_usec()
		var preserve_positions := _last_biome == bname
		_last_biome = bname
		_drawn_viz_cache = vc
		_drawn_register_layout_revision = layout_revision
		_apply_theme(bname)
		_rebuild(biome, preserve_positions)
		_rebuild_portals(bname)
		FrameCostLedger.add_us("viz_field3d_rebuild", Time.get_ticks_usec() - tr)
		if switched:
			# soften the hard cut on biome switch / descend / ascend — a short fade-in
			# instead of the whole world teleporting between frames
			modulate.a = 0.35
			var tw := create_tween()
			tw.tween_property(self, "modulate:a", 1.0, 0.28)
		if OS.has_environment("SW_FIELD_3D_DEBUG"):
			print("[QF3D] rebuilt biome=", bname, " registers=", _bubbles.size(), " portals=", _portals.size())

	# Null in the standalone cognifold scenes, which have no farm and keep no record.
	var history: FieldHistory = farm_ref.get("time_history")
	if history != _wf_history:
		_reset_waterfall()
		_wf_history = history
	if history != null:
		history.drawn_graph = _last_biome

	# The past: nothing live is read, placed or recorded; the recorded face stands in.
	if history != null and history.is_past():
		_show_past_face(history)
		_update_waterfall()
		return
	_live.visible = true
	_face.clear()

	var ksig := _ledger_sig()
	if ksig != _known_sig:
		_known_sig = ksig
		for b in _bubbles:
			_apply_known_glow(b)

	var t1 := Time.get_ticks_usec()
	# ONE reading per register (docs/GLYPH_LANGUAGE.md), taken before anything is placed: the
	# layout and every mark below read the same record.
	for b in _bubbles:
		_update_attention_visual(b, bname)
		_read_bubble(b, vc)
	_apply_force_layout(biome, vc, dt)
	if history != null:
		_record_field(history)
	var t2 := Time.get_ticks_usec()
	for b in _bubbles:
		_update_bank_badge(b, bname)
		var rec: Dictionary = b.get("reading", {})
		if rec.is_empty():
			_hide_cage(b)
			continue
		# The dot, the ball, the cage and the dial all take (r, theta, phi, ask) from the
		# record, never from the snapshot again. theta = polar angle (0 -> |0> north pole,
		# pi -> |1> south), phi = phase, r = purity (1 = pure state on the surface). Bloch z
		# (population axis) -> world Y (up), so the poles line up with the |0>/|1> emoji.
		# A register on the shelf (unattended or empty) shows no state at all: no dot, no cage.
		var graphed := bool(b.get("in_graph", false))
		if is_instance_valid(b.dot):
			b.dot.visible = graphed and bool(b.get("revealed", false))
		if not graphed:
			_hide_cage(b)
			continue
		var rb := float(rec.get("r", 1.0))
		var th := float(rec.get("theta", 0.0))
		var ph := float(rec.get("phi", 0.0))
		b.dot.position = b.pos + _bloch_vector(rec) * R
		_smooth_bloch(b, th, ph, rb, dt)
		_update_cage(b)
		if b.dot.scale.x > 1.01:   # decay the pick-flash
			b.dot.scale = b.dot.scale.lerp(Vector3.ONE, min(1.0, dt * 6.0))
		# record the trajectory so the state's precession leaves a visible fading arc
		# (only while time flows and the orb is revealed — a paused/hidden register
		# must not accumulate a ghost trail)
		if _time_scale > 0.0 and _bubble_shown(b):
			var trl: Array = b.trail
			trl.append(b.dot.position)
			if trl.size() > 110:
				trl.pop_front()
	# Camera-circle breathes so the cursor is never a static stroke you can miss.
	_sel_pulse += dt * 5.2
	_queue_reticle_redraw()
	var t3 := Time.get_ticks_usec()
	_update_edges(vc)
	var t4 := Time.get_ticks_usec()
	_update_vectors()
	var t5 := Time.get_ticks_usec()
	_draw_chain()
	var t6 := Time.get_ticks_usec()

	_lindblad_frame += 1
	if (_lindblad_frame % LINDBLAD_STRIDE) == 0:
		_rebuild_lindblad_glyphs()
	var t7 := Time.get_ticks_usec()
	_update_waterfall()
	_cost_us["force"] += t2 - t1
	_cost_us["force_max"] = maxi(int(_cost_us["force_max"]), t2 - t1)
	FrameCostLedger.add_us("viz_field3d_force", t2 - t1)
	FrameCostLedger.add_us("viz_field3d_bubbles", t3 - t2)
	FrameCostLedger.add_us("viz_field3d_edges", t4 - t3)
	FrameCostLedger.add_us("viz_field3d_vectors", t5 - t4)
	FrameCostLedger.add_us("viz_field3d_chain", t6 - t5)
	FrameCostLedger.add_us("viz_field3d_lindblad", t7 - t6)


## This frame's readings into the farm's record: one row per attended register of the drawn
## graph. An unattended register writes no row, so it is dark at this time.
func _record_field(history: FieldHistory) -> void:
	var now: float = farm_ref.session_clock_s
	if not history.due(_last_biome, now):
		return
	var pairs := _stamped_pairs()
	var rows := {}
	for i in range(_bubbles.size()):
		var b: Dictionary = _bubbles[i]
		var rec: Dictionary = b.get("reading", {})
		if rec.is_empty() or not _is_plot_attended(b.grid_pos):
			continue
		var pos: Vector3 = b.pos
		var bloch := _bloch_vector(rec)
		rows[str(b.reg)] = {
			"lx": pos.x, "ly": pos.y, "lz": pos.z,
			"p0": float(rec.get("p0", 0.5)),
			"x": bloch.x, "y": bloch.y, "z": bloch.z,
			"north": pairs[i].north, "south": pairs[i].south,
			"twin": pairs[i].twin, "twins": pairs[i].twins,
			"lit": _lit_in_reading(b),
		}
	history.record(_last_biome, now, rows)


## Every live node as its pair of poles, in `_bubbles` order. Twins are counted over every
## register: attending one must not rename another, and two nodes of one register are one.
func _stamped_pairs() -> Array:
	var by_reg := {}   # register id -> its pair
	var pairs: Array = []
	for b in _bubbles:
		if not by_reg.has(b.reg):
			by_reg[b.reg] = {"north": str(b.get("north_e", "")), "south": str(b.get("south_e", ""))}
		pairs.append(by_reg[b.reg])
	FieldHistory.stamp_twins(by_reg.values())
	# one dictionary per node: a caller writes a node's place and light into its own entry
	return pairs.map(func(pair: Dictionary) -> Dictionary: return pair.duplicate())


## The past behind the present: one reader of the farm's FieldHistory. Every tick, live or past,
## it joins each node's last drawn point to its orb; in the past only the depth moves.
func _update_waterfall() -> void:
	if _wf_history == null or not is_instance_valid(_waterfall):
		return
	var began := Time.get_ticks_usec()
	var heads := _stamped_pairs()
	for i in range(heads.size()):
		heads[i]["pos"] = _bubbles[i].pos
		heads[i]["lit"] = _is_plot_attended(_bubbles[i].grid_pos)
		heads[i]["grid_pos"] = _bubbles[i].grid_pos
	_waterfall.update(_wf_history, float(farm_ref.session_clock_s), _pivot, _cam, heads)
	var used := Time.get_ticks_usec() - began
	_cost_us["waterfall"] += used
	_cost_us["waterfall_max"] = maxi(int(_cost_us["waterfall_max"]), used)


func _reset_waterfall() -> void:
	_wf_history = null
	if is_instance_valid(_waterfall):
		_waterfall.reset()


## The plot of a recorded row whose register no plot holds now.
const NO_PLOT := Vector2i(-1, -1)


## Hide the live graph and lay out what the record showed at the playhead: every recorded
## row, and dark every live register with no row. A row is its pair of poles, not its place in
## the register list (a Cull packs that list), so a row whose register has left the graph is
## painted too, on no plot. The live bubbles are not touched, so they are as they were when the
## playhead comes back to now.
func _show_past_face(history: FieldHistory) -> void:
	_live.visible = false
	var rows := history.rows_at(_last_biome, history.playhead_s)
	_face.clear()
	var unplaced := {}   # row key -> the recorded register id
	for key in rows:
		unplaced[FieldWaterfall.key_of(rows[key])] = key
	var pairs := _stamped_pairs()
	for i in range(_bubbles.size()):
		var b: Dictionary = _bubbles[i]
		var row_key := FieldWaterfall.key_of(pairs[i])
		if unplaced.has(row_key):
			_face.append(_face_entry(unplaced[row_key], rows[unplaced[row_key]], b.grid_pos))
			unplaced.erase(row_key)
		else:
			_face.append({"reg": int(b.reg), "grid_pos": b.grid_pos, "row": {}, "at": b.pos})
	for key in unplaced.values():
		_face.append(_face_entry(key, rows[key], NO_PLOT))
	_sel_pulse += get_process_delta_time() * 5.2
	_queue_reticle_redraw()


func _face_entry(key: String, row: Dictionary, grid_pos: Vector2i) -> Dictionary:
	return {"reg": int(key), "grid_pos": grid_pos, "row": row, "at": Vector3(row.lx, row.ly, row.lz)}


func past_face() -> Array:
	return _face


## Where a plot is on screen now: its recorded place in the past, its live node otherwise.
func _plot_world_pos(b: Dictionary) -> Vector3:
	for entry in _face:
		if entry.grid_pos == b.grid_pos:
			return _pivot.global_transform * (entry.at as Vector3)
	return b.mesh.global_position


## The recorded face, in the reticle. A register that was dark at the playhead draws dark
## with "?": never a live state, mark or badge in its place.
func _paint_past_face() -> void:
	var font := _sel_reticle.get_theme_default_font()
	var focused := _selected_plot()
	var focus_pos = focused.get("grid_pos", null)
	for entry in _face:
		var centre: Vector3 = _pivot.global_transform * (entry.at as Vector3)
		if _cam.is_position_behind(centre):
			continue
		var screen := _cam.unproject_position(centre)
		var edge := _cam.unproject_position(centre + _cam.global_transform.basis.x.normalized() * R)
		var rad := maxf(12.0, screen.distance_to(edge))
		var row: Dictionary = entry.row
		var color := FACE_DARK
		if not row.is_empty():
			color = FACE_SOUTH.lerp(FACE_NORTH, float(row.p0))
		_sel_reticle.draw_circle(screen, rad, Color(0.07, 0.09, 0.14, 0.72))
		_sel_reticle.draw_arc(screen, rad, 0.0, TAU, 40, color, 1.8, true)
		if selected_plot_positions.has(entry.grid_pos):
			_sel_reticle.draw_arc(screen, rad + 9.0, 0.0, TAU, 40, CHECK_CYAN, 2.4, true)
		var is_focus: bool = focus_pos != null and entry.grid_pos == focus_pos
		if is_focus:
			_sel_reticle.draw_arc(screen, rad + 5.0, 0.0, TAU, 40, Color.GOLD, 2.0, true)
		if row.is_empty():
			_sel_reticle.draw_string(font, screen + Vector2(-5, 6), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, color)
			continue
		var tip := _cam.unproject_position(centre
				+ _pivot.global_transform.basis * Vector3(row.x, row.y, row.z) * R)
		_sel_reticle.draw_line(screen, tip, color, 2.0, true)
		_sel_reticle.draw_circle(tip, 3.5, Color.WHITE)
		for north in [true, false]:
			var tex := _emoji_tex(str(row.north if north else row.south))
			if tex:
				var pole := screen + Vector2(0, (-1 if north else 1) * (rad + 13.0))
				_sel_reticle.draw_texture_rect(tex, Rect2(pole - Vector2.ONE * 10.0, Vector2.ONE * 20.0), false)
		if is_focus:
			_sel_reticle.draw_string(font, screen + Vector2(rad + 8.0, 6.0), "%.0f%% N" % (float(row.p0) * 100.0),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)


# --- Bloch radius ball + the cage ----------------------------------------------
# The translucent ball is the state's |r| (open systems shrink it as dissipation acts).
# A LIT register wears the cage: three thin great-circle rings of radius R, one per
# display plane (XY, YZ, ZX; world Y is the Bloch z / population axis), fixed to the
# bubble in world space so they foreshorten as the camera moves. Each ring carries ONE
# bar: the Bloch vector projected onto that ring's plane. Bar direction = the vector's
# direction in the plane, bar length = the projected radius (centre outward, at most the
# ring). Ring and bar alpha = `ask`, the binary entropy of the reading: brighter the more
# uncertain. The vector comes from the register's GlyphReading record, once (_bloch_vector).
# The focused or checked qubit swaps its three rings for ONE camera-facing dial (see
# _paint_camera_reticle). The ring and bar meshes are built once and shared; a tick
# rewrites only the three bar transforms and one material colour per bubble.

func _build_cage_meshes() -> void:
	var ring_pts := PackedVector3Array()
	for i in CAGE_SEGMENTS + 1:
		var a := TAU * float(i) / float(CAGE_SEGMENTS)
		ring_pts.append(Vector3(cos(a), sin(a), 0.0))
	_cage_ring_mesh = _line_strip_mesh(ring_pts)
	_cage_bar_mesh = _line_strip_mesh(PackedVector3Array([Vector3.ZERO, Vector3.RIGHT]))


func _line_strip_mesh(pts: PackedVector3Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pts
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_LINE_STRIP, arrays)
	return m


## The three rings and three bars of one bubble, under one Node3D at the bubble's
## position. Ring i lies in CAGE_PLANES[i]; the shared unit circle is scaled to R and
## turned once, here, and never touched again.
func _spawn_cage(pos: Vector3) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.visible = false
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.albedo_color = Color(_glow.r, _glow.g, _glow.b, CAGE_ALPHA_MIN)
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.albedo_color = Color(1.0, 0.95, 0.6, CAGE_ALPHA_MIN)
	var rings: Array = []
	var bars: Array = []
	for plane in CAGE_PLANES:
		var ring := MeshInstance3D.new()
		ring.mesh = _cage_ring_mesh
		ring.material_override = rmat
		# the unit circle lies in local XY: turn it into the plane named, scaled to R
		var axes := _plane_axes(plane)
		var normal: Vector3 = axes[0].cross(axes[1])
		ring.transform = Transform3D(Basis(axes[0] * R, axes[1] * R, normal * R), Vector3.ZERO)
		root.add_child(ring)
		rings.append(ring)
		var bar := MeshInstance3D.new()
		bar.mesh = _cage_bar_mesh
		bar.material_override = bmat
		bar.visible = false
		root.add_child(bar)
		bars.append(bar)
	root.set_meta("rings", rings)
	root.set_meta("bars", bars)
	root.set_meta("ring_mat", rmat)
	root.set_meta("bar_mat", bmat)
	_live.add_child(root)
	return root


## The two world axes that span a cage plane (first = angle 0, second = angle pi/2).
## World X, Y (up = Bloch z), Z; XY drops Z, YZ drops X, ZX drops Y (the equator).
func _plane_axes(plane: String) -> Array:
	match plane:
		"XY":
			return [Vector3.RIGHT, Vector3.UP]
		"YZ":
			return [Vector3.UP, Vector3.BACK]
		_:
			return [Vector3.BACK, Vector3.RIGHT]


## The Bloch vector of a GlyphReading record in display axes, unit-ball units
## (length r). The ONE place a field mark turns r, theta, phi into a direction.
func _bloch_vector(rec: Dictionary) -> Vector3:
	if not bool(rec.get("lit", false)):
		return Vector3.ZERO
	var th := float(rec.get("theta", 0.0))
	var ph := float(rec.get("phi", 0.0))
	var st := sin(th)
	return Vector3(st * cos(ph), cos(th), st * sin(ph)) * float(rec.get("r", 0.0))


## The vector's projection onto one cage plane: {angle (rad, in the plane's axes),
## length (unit-ball units, <= r <= 1)}.
func _plane_projection(v: Vector3, plane: String) -> Dictionary:
	var axes := _plane_axes(plane)
	var a: float = v.dot(axes[0])
	var b: float = v.dot(axes[1])
	return {"angle": atan2(b, a), "length": Vector2(a, b).length()}


func _hide_cage(b: Dictionary) -> void:
	var cage = b.get("cage")
	if cage != null and is_instance_valid(cage):
		cage.visible = false


## Show the cage on a lit, unfocused, unchecked bubble and point its three bars; hide it
## otherwise (a shelf plot has none; the focused and checked wear the dial instead).
func _update_cage(b: Dictionary) -> void:
	var cage = b.get("cage")
	if cage == null or not is_instance_valid(cage):
		return
	var rec: Dictionary = b.get("reading", {})
	var wears_dial: bool = _dial_kind(b) != ""
	var drawn: bool = bool(b.get("lit", false)) and bool(rec.get("lit", false)) and not wears_dial
	cage.visible = drawn
	if not drawn:
		return
	var rmat: StandardMaterial3D = cage.get_meta("ring_mat")
	var bmat: StandardMaterial3D = cage.get_meta("bar_mat")
	var alpha := CAGE_ALPHA_MIN + CAGE_ALPHA_SPAN * clampf(float(rec.get("ask", 0.0)), 0.0, 1.0)
	rmat.albedo_color.a = alpha
	bmat.albedo_color.a = minf(1.0, alpha + 0.1)
	var v := _bloch_vector(rec)
	var bars: Array = cage.get_meta("bars")
	for i in CAGE_PLANES.size():
		var bar: MeshInstance3D = bars[i]
		var axes := _plane_axes(CAGE_PLANES[i])
		var a: float = v.dot(axes[0])
		var c: float = v.dot(axes[1])
		var mag := Vector2(a, c).length()
		bar.visible = mag >= CAGE_MIN_BAR
		if not bar.visible:
			continue
		# the unit segment's x axis becomes the projected vector, scaled to the ring radius
		var along: Vector3 = (axes[0] * a + axes[1] * c).normalized()
		var normal: Vector3 = axes[0].cross(axes[1])
		bar.transform = Transform3D(Basis(along * (mag * R), normal.cross(along), normal), Vector3.ZERO)


## "focus", "checked" or "" for this bubble: which dial (if any) replaces its cage.
func _dial_kind(b: Dictionary) -> String:
	var focused := _selected_plot()
	if not focused.is_empty() and focused.get("grid_pos") == b.get("grid_pos"):
		return "focus"
	if selected_plot_positions.has(b.get("grid_pos", Vector2i(-1, -1))):
		return "checked"
	return ""


## Does this dial and its bar glow? The focused one always; the checked ones while
## multi-select is live (toggle on, or Shift held: UIContextController pushes it).
func _dial_glows(kind: String) -> bool:
	return kind == "focus" or (kind == "checked" and _multi_live)


## UIContextController owns the multi-live question (VerbGrammar.is_multi_live and its
## stuck-Shift guard) and pushes the answer here; the field never reads Input itself.
func set_multi_live(on: bool) -> void:
	if on == _multi_live:
		return
	_multi_live = on
	_queue_reticle_redraw()


## Smooth (r, theta, phi) for display only and scale the ball to p * r. Stores
## b["bloch_vis"] (smoothed local Bloch vector, unit-ball units) for the dial's bar.
func _smooth_bloch(b: Dictionary, th: float, ph: float, rb: float, dt: float) -> void:
	var k := 1.0 - exp(-LIGHT_SMOOTH * dt)
	if not b.has("r_s") or not _bubble_shown(b):
		b["r_s"] = rb; b["th_s"] = th; b["ph_s"] = ph   # snap on first sight / while hidden
	else:
		b["r_s"] = lerpf(float(b.r_s), rb, k)
		b["th_s"] = lerp_angle(float(b.th_s), th, k)
		b["ph_s"] = lerp_angle(float(b.ph_s), ph, k)
	var r_s: float = clampf(float(b.r_s), 0.0, 1.0)
	# body size <- p * r (the layout reads the same smoothed number: what is drawn is what is packed)
	var p_now := float((b.get("reading", {}) as Dictionary).get("p", 1.0))
	if not b.has("p_s") or not _bubble_shown(b):
		b["p_s"] = p_now
	else:
		b["p_s"] = lerpf(float(b.p_s), p_now, k)
	b["size_s"] = FFL.body_size(clampf(float(b.p_s), 0.0, 1.0), r_s)
	var s_th := sin(float(b.th_s))
	var phs: float = float(b.ph_s)
	b["bloch_vis"] = Vector3(s_th * cos(phs), cos(float(b.th_s)), s_th * sin(phs)) * r_s
	var mesh = b.get("mesh")
	if mesh != null and is_instance_valid(mesh):
		# Fog keeps the full constant ground; p * r is physics the player must explore.
		mesh.scale = Vector3.ONE * (maxf(float(b.size_s), MIN_BALL_SCALE) if _bubble_shown(b) else 1.0)


## Draw each register's live state vector (centre → the real Bloch point) plus a fading
## trail of its recent trajectory — so the moving picture IS the physics simulation.
func _update_vectors() -> void:
	if _vectors == null or not (_vectors.mesh is ImmediateMesh):
		return
	var vm: ImmediateMesh = _vectors.mesh
	vm.clear_surfaces()
	if _bubbles.is_empty():
		return
	# deep-physics web: vectors + trails draw only under the B microscope (the state
	# DOT itself stays always-on — it's the primary "physics is alive" signal)
	if not show_inspection_layers:
		return
	vm.surface_begin(Mesh.PRIMITIVE_LINES)
	for b in _bubbles:
		if not is_instance_valid(b.dot):
			continue
		# reveal gate: an unattended register draws no web
		if not _in_graph(b):
			continue
		# state vector: faint at the centre, bright cyan at the tip
		vm.surface_set_color(Color(0.55, 0.6, 0.7, 0.35))
		vm.surface_add_vertex(b.pos)
		vm.surface_set_color(CYAN)
		vm.surface_add_vertex(b.dot.position)
		# trajectory trail: recent state points, fading with age
		var tr: Array = b.trail
		for k in range(1, tr.size()):
			var a := float(k) / float(tr.size())
			var col := Color(CYAN.r, CYAN.g, CYAN.b, a * 0.55)
			vm.surface_set_color(col)
			vm.surface_add_vertex(tr[k - 1])
			vm.surface_set_color(col)
			vm.surface_add_vertex(tr[k])
	vm.surface_end()


## The one reading of a register (docs/GLYPH_LANGUAGE.md): the snapshot, the pole pair, and the
## three fields only the layout uses, all in one GlyphReading record, stored on the bubble.
##   ties         mutual information with each other register, bits (stride cache)
##   target       the biome's forecast attractor (stride cache)
##   news         against what this field last showed of the register: `shown_p0`, which
##                catches up with the reading over NEWS_MEMORY_S of sim time (first sight shows
##                the reading as it is, so a register nobody has watched change is settled)
func _read_bubble(b: Dictionary, vc) -> void:
	var snap = vc.get_snapshot(b.reg)
	if typeof(snap) != TYPE_DICTIONARY or snap.is_empty():
		b["reading"] = {}
		return
	if not b.has("shown_p0"):
		var m := float(snap.get("p0", 0.5)) + float(snap.get("p1", 0.5))
		b["shown_p0"] = clampf(float(snap.get("p0", 0.5)) / m, 0.0, 1.0) if m > 1e-9 else 0.5
	var rec: Dictionary = GlyphReading.of(snap, [str(b.get("north_e", "")), str(b.get("south_e", ""))], {
		"last_shown_p0": b["shown_p0"],
		"ties": _ties_by_reg.get(int(b.reg), {}),
		"target": _target_by_reg.get(int(b.reg), {}),
	})
	b["reading"] = rec


## Is this register a node of the graph? Lit (attended: a probe is bound, struck or not) and read.
func _lit_in_reading(b: Dictionary) -> bool:
	return bool(b.get("lit", false)) and bool((b.get("reading", {}) as Dictionary).get("lit", false))


## Draw channels (MI web, metro lines, vectors, flow arrows) join only registers that are in
## the graph: nothing is drawn from a register that sits on the shelf.
func _in_graph(b: Dictionary) -> bool:
	return _bubble_shown(b) and bool(b.get("in_graph", false))


## Re-read the slow inputs of the layout: every pair's mutual information (bits) and the
## biome's forecast attractor. Both are native calls, so they run on the sample stride and on
## a change of who is lit, never per frame. The batcher's cache is the source when it fills
## one; a rig lane without lookahead leaves it empty, so the live state is scored once per
## sample (QuantumComputer.refresh_cached_mi, the same call a gate makes).
func _sample_inputs(biome, vc) -> void:
	_sample_due = false
	var t_sample := Time.get_ticks_usec()
	var qc = biome.get("quantum_computer")
	var from_cache: bool = vc.has_method("has_mutual_information") and vc.has_mutual_information()
	if not from_cache and qc != null and qc.has_method("refresh_cached_mi") and _bubbles.size() > 1:
		qc.refresh_cached_mi()
	_ties_by_reg.clear()
	for i in range(_bubbles.size()):
		for j in range(i + 1, _bubbles.size()):
			var ra := int(_bubbles[i].reg)
			var rb := int(_bubbles[j].reg)
			var mi := 0.0
			if from_cache:
				mi = float(vc.get_mutual_information(ra, rb))
			elif qc != null and qc.has_method("get_cached_mutual_information"):
				mi = float(qc.get_cached_mutual_information(ra, rb))
			if mi > GlyphReading.RESOLUTION:
				if not _ties_by_reg.has(ra):
					_ties_by_reg[ra] = {}
				if not _ties_by_reg.has(rb):
					_ties_by_reg[rb] = {}
				_ties_by_reg[ra][rb] = mi
				_ties_by_reg[rb][ra] = mi
	_target_by_reg.clear()
	if biome.has_method("get_attractor_state"):
		var att: Dictionary = biome.get_attractor_state()
		for b in _bubbles:
			var tgt := {}
			for e in [str(b.get("north_e", "")), str(b.get("south_e", ""))]:
				if e != "" and att.get(e, null) is float:
					tgt[e] = att[e]
			_target_by_reg[int(b.reg)] = tgt
	_cost_us["samples"] += 1
	_cost_us["sample_us"] += Time.get_ticks_usec() - t_sample


## Sim seconds the simulation has advanced since the last call: the batcher's per-biome sim
## clock, summed where each step is taken (play, fast-forward and time skips alike). Paused time
## advances no evolution, so it adds nothing. A field with no simulation under it (the standalone cognifold) has only its own
## frame time, scaled by the flow scale.
func _sim_seconds(biome, dt: float) -> float:
	var batcher = farm_ref.get("biome_evolution_batcher") if farm_ref != null else null
	if batcher == null or not batcher.has_method("get_biome_sim_seconds"):
		return dt * clampf(_time_scale, 0.0, 1.0)
	var now: float = batcher.get_biome_sim_seconds(_last_biome)
	var seen := _evo_seen
	_evo_seen = now
	if seen < 0.0:
		return 0.0
	return maxf(now - seen, 0.0)


## The force graph (FieldForceLayout.gd; docs/design/FIELD_AS_PROJECTION.md section 5).
## Lit registers are the graph's nodes and are placed by the force step; every other plot, unattended
## or empty, sits on the shelf at its own slot, drawn as the fog ball it is and nowhere near a
## position that would imply a measurement. The step runs on the field's own clock
## (FFL.STEP_S at a time), so the same readings give the same positions at any frame rate.
func _apply_force_layout(biome, vc, dt: float) -> void:
	var seed_name := _last_biome
	var joined := false
	var left := false
	for b in _bubbles:
		var want := _lit_in_reading(b)
		var was := bool(b.get("in_graph", false))
		if want and not was:
			b["in_graph"] = true
			b["trail"] = []
			var rec: Dictionary = b.reading
			b["p_s"] = float(rec.get("p", 1.0))
			b["size_s"] = FFL.body_size(float(rec.get("p", 1.0)), float(rec.get("r", 1.0)))
			b.pos = FFL.seed_position(seed_name, int(b.reg), R)
			joined = true
		elif was and not want:
			b["in_graph"] = false
			b["trail"] = []
			var mesh = b.get("mesh")
			if mesh != null and is_instance_valid(mesh):
				mesh.scale = Vector3.ONE   # the shelf ball is the constant fog ground
			left = true
		if not bool(b.in_graph):
			var shelf := FFL.shelf_position(int(b.get("slot", 0)), int(b.get("shelf_n", 1)))
			if not b.pos.is_equal_approx(shelf):
				b.pos = shelf
				_reposition_bubble_visuals(b)
	for plot in _plots:
		if plot.has("reg"):
			continue
		var lbl = plot.get("mesh")
		if lbl != null and is_instance_valid(lbl):
			var shelf2 := FFL.shelf_position(int(plot.get("slot", 0)), int(plot.get("shelf_n", 1)))
			if not lbl.position.is_equal_approx(shelf2):
				lbl.position = shelf2

	# the simulation's clock: whole fixed steps only, never the frame's dt. Paused time advances no
	# evolution, so it adds none and the graph holds still; a time skip taken while paused still counts.
	var sim_s := _sim_seconds(biome, dt)
	var due := FFL.steps_due(_sim_acc, sim_s, MAX_STEPS_PER_FRAME)
	var steps: int = due[0]
	_sim_acc = due[1]
	_sim_clock_s += float(steps) * FFL.STEP_S
	_sim_steps += steps
	if joined or left or (steps > 0 and (_sim_steps % SAMPLE_STEPS) < steps):
		_sample_due = true
	if _sample_due:
		_sample_inputs(biome, vc)
		_metro_dirty = true
		_mi_dirty = true

	if steps == 0 and not joined:
		return
	var nodes: Array = []
	var pos: Dictionary = {}
	for b in _bubbles:
		if not bool(b.in_graph):
			continue
		var rec2: Dictionary = b.reading
		var tgt = rec2.get("target", null)
		nodes.append({
			"id": int(b.reg),
			"size": float(b.get("size_s", 1.0)),
			"centre": float(tgt) if tgt != null else CENTRE_UNKNOWN,
			"ties": rec2.get("ties", {}),
			"news": float(rec2.get("news", 0.0)),
			"phase": float(rec2.get("phi", 0.0)),
			"bubble": b,
		})
		pos[int(b.reg)] = b.pos
	if nodes.is_empty():
		return
	var moved := 0.0
	if joined:
		# a register just came into the graph: the whole graph finds its rest at once
		FFL.settle(nodes, pos, R, seed_name)
		moved = 1.0
	else:
		for _k in range(steps):
			moved = maxf(moved, FFL.step(nodes, pos, R, seed_name))
	if moved > MOVE_EPS:
		for nd in nodes:
			var bb: Dictionary = nd["bubble"]
			bb.pos = pos[nd["id"]]
			_reposition_bubble_visuals(bb)
		if moved > 0.005:
			_metro_dirty = true
			_mi_dirty = true
	# what the field has shown catches up with the reading, one fixed step at a time
	var catch_up := 1.0 - exp(-FFL.STEP_S / NEWS_MEMORY_S)
	for _k in range(steps):
		for nd in nodes:
			var b2: Dictionary = nd["bubble"]
			b2["shown_p0"] = lerpf(float(b2["shown_p0"]), float(b2.reading.get("p0", 0.5)), catch_up)


## Move every fixed-offset visual (the Bloch ball, equator ring, axis line, ripeness ring,
## pole sprites) to the orb's current live position. The inner state dot keeps updating from
## b.pos in the main _process loop, same as before.
func _reposition_bubble_visuals(b: Dictionary) -> void:
	var pos: Vector3 = b.pos
	for k in ["mesh", "halo", "cage"]:
		var node = b.get(k)
		if node != null and is_instance_valid(node):
			node.position = pos
	var np = b.get("np")
	if np != null and is_instance_valid(np):
		np.position = pos + Vector3(0, R + 0.12, 0)
	var spr = b.get("spr")
	if spr != null and is_instance_valid(spr):
		spr.position = pos + Vector3(0, -(R + 0.12), 0)
	# the register's descend satellite rides with its orb (it used to stay parked at the
	# spawn-time anchor while the orb drifted away from it)
	var dir := pos.normalized() if pos.length() > 0.01 else Vector3(0, 1, 0)
	for dp in _descend_portals:
		if int(dp.register_id) == int(b.reg):
			var dpos := pos + dir * 0.42
			for k in ["mesh", "ring", "sprite"]:
				var node = dp.get(k)
				if node != null and is_instance_valid(node):
					node.position = dpos
			dp.pos = dpos
	var slot_lbl = b.get("slot_lbl")
	if slot_lbl != null and is_instance_valid(slot_lbl):
		slot_lbl.position = pos
	var held_mark = b.get("held_mark")
	if held_mark != null and is_instance_valid(held_mark):
		held_mark.position = pos + Vector3(0, -(R + 0.22), 0)


## Rebuild the manifold edges from live mutual information: a line between two orbs whose
## registers are correlated, brightness ∝ MI. Product (uncorrelated) states draw nothing.
## get_mutual_information is O(n²) over registers, so the correlation set is recomputed only
## every MI_STRIDE frames; the cached
## segments still redraw every frame so orbit/drift stays smooth.
func _update_edges(vc) -> void:
	_mi_frame += 1
	if _mi_dirty or (_mi_frame % MI_STRIDE) == 0:
		# live MI is a deep-physics web — recomputed and drawn only under the B
		# microscope (metro lines below stay: they're the permanent transit map)
		_mi_segs = _recompute_mi_segs(vc) if show_inspection_layers else []
		_mi_dirty = false
	if _edges != null and _edges.mesh is ImmediateMesh:
		_draw_segs(_edges.mesh, _mi_segs)

	_metro_frame += 1
	if _metro_dirty or (_metro_frame % METRO_STRIDE) == 0:
		_metro_segs = _recompute_metro_segs(vc)
		_metro_dirty = false
	if _metro_mesh != null and _metro_mesh.mesh is ImmediateMesh:
		_draw_segs(_metro_mesh.mesh, _metro_segs)


func _draw_segs(mesh: ImmediateMesh, segs: Array) -> void:
	mesh.clear_surfaces()
	if segs.is_empty():
		return
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for s in segs:
		var col: Color = s[2]
		mesh.surface_set_color(col)
		mesh.surface_add_vertex(s[0])
		mesh.surface_set_color(col)
		mesh.surface_add_vertex(s[1])
	mesh.surface_end()


## A pair of edges between the SAME two orbs (one MI, one H-coupling) would otherwise render
## as one indistinguishable overlapping line. Push each line class onto its own small parallel
## "track", perpendicular to the edge.
func _perp_offset(a: Vector3, b: Vector3) -> Vector3:
	var dir := (b - a).normalized()
	if dir.length() < 0.001:
		return Vector3.ZERO
	var reference := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	return dir.cross(reference).normalized() * LINE_TRACK_OFFSET


## Recompute the correlation segments as [posA, posB, color] (positions in the orbs' stable
## pivot-local space, so the cache stays valid between strides while orbs hold position).
func _recompute_mi_segs(vc) -> Array:
	var segs: Array = []
	if not vc.has_method("get_mutual_information") or _bubbles.size() < 2:
		return segs
	for i in range(_bubbles.size()):
		for j in range(i + 1, _bubbles.size()):
			# reveal gate: edges only between orbs the player has actually attended
			if not _in_graph(_bubbles[i]) or not _in_graph(_bubbles[j]):
				continue
			var mi := float(vc.get_mutual_information(_bubbles[i].reg, _bubbles[j].reg))
			if mi > 0.02:
				# crisp, clean correlation line (Mini-Metro line, not a glow) — light
				# steel-blue, more opaque the stronger the correlation
				var a := clampf(mi * 3.0, 0.3, 0.95)
				var pa: Vector3 = _bubbles[i].pos
				var pb: Vector3 = _bubbles[j].pos
				var off := _perp_offset(pa, pb)
				segs.append([pa + off, pb + off, Color(0.62, 0.82, 0.95, a)])
	return segs


## Has the player actually attended this register? The one question every reveal-gated
## channel asks (MI edges, metro lines, Lindblad arrows, state vectors, trails, descend
## satellites, the rig surface). Reads the stored flag, NOT `mesh.visible` — since the
## owner ruling of 2026-08-11 an unattended orb still draws its ball, so mesh visibility
## no longer answers this question and asking it there silently opened every gate.
func _bubble_shown(b: Dictionary) -> bool:
	return is_instance_valid(b.get("mesh")) and bool(b.get("revealed", false))


## Static Hamiltonian-coupling edges — the biome's PERMANENT wiring (icons.json), not a live
## measurement. Read from viz_cache.get_hamiltonian_couplings(emoji).
##
## One strand per coupling: orb-centre to orb-centre, qubit-pair aggregated.
## IconRegistry copies couplings onto BOTH pole atoms, so emoji-pair metro
## drew two parallel threads between the same orbs (the harvest leftover).
## Intra-orb north↔south is the measurement axis — not a second metro.
## Fog endpoints are omitted (`pos_by_reg` only holds revealed bubbles), so
## reap cannot leave a mangled half-web. Bell gold is `_chain_mesh`, not this.
func _recompute_metro_segs(vc) -> Array:
	var segs: Array = []
	if not vc.has_method("get_hamiltonian_couplings") or not vc.has_method("get_qubit") or _bubbles.is_empty():
		return segs
	var pos_by_reg: Dictionary = {}
	for b in _bubbles:
		if _in_graph(b):   # reveal gate: no transit lines into unattended ground
			pos_by_reg[int(b.reg)] = b.pos

	var strength_by_pair: Dictionary = {}  # "qA|qB" (sorted) -> max |J|
	var ends_by_pair: Dictionary = {}      # same key -> [Vector3, Vector3]
	for emoji in vc.get_emojis():
		var src_e := str(emoji)
		var q_src: int = int(vc.get_qubit(src_e))
		if q_src < 0 or not pos_by_reg.has(q_src):
			continue
		var src_pos: Vector3 = pos_by_reg[q_src]
		var couplings: Dictionary = vc.get_hamiltonian_couplings(emoji)
		for target_emoji in couplings:
			var tgt_e := str(target_emoji)
			var q_tgt: int = int(vc.get_qubit(tgt_e))
			if q_tgt < 0 or q_tgt == q_src or not pos_by_reg.has(q_tgt):
				continue
			var mag := _coupling_magnitude(couplings[target_emoji])
			if mag < 0.001:
				continue
			var tgt_pos: Vector3 = pos_by_reg[q_tgt]
			var key := "%d|%d" % [q_src, q_tgt] if q_src < q_tgt else "%d|%d" % [q_tgt, q_src]
			if mag > float(strength_by_pair.get(key, 0.0)):
				strength_by_pair[key] = mag
			if not ends_by_pair.has(key):
				ends_by_pair[key] = [src_pos, tgt_pos]

	if strength_by_pair.is_empty():
		return segs
	var mags: Array = strength_by_pair.values()
	mags.sort()
	var j_ref: float = maxf(float(mags[mags.size() / 2]), 1e-6)

	var theme: Dictionary = BVT.get_theme(_last_biome)
	var palette: Array = theme.get("line_palette", [Color(0.9, 0.78, 0.45)])
	var idx := 0
	for key in strength_by_pair:
		var rel: float = float(strength_by_pair[key]) / j_ref
		var alpha := clampf(0.35 + 0.5 * tanh(rel), 0.35, 0.85)
		var col: Color = palette[idx % palette.size()]
		col.a = alpha
		var ends: Array = ends_by_pair[key]
		var pa: Vector3 = ends[0]
		var pb: Vector3 = ends[1]
		var off := _perp_offset(pa, pb)
		segs.append([pa - off, pb - off, col])
		idx += 1
	return segs


## An emoji's anchor point for coupling lines: its pole sprite position —
## north above the orb, south below, the same analytic offsets _spawn and
## _reposition_bubble_visuals keep the sprites glued to (never the sprite
## node itself: _pole_sprite returns null on a texture miss). Falls back to
## the orb centre when the cache predates get_pole. Returns null (not
## Vector3) when the emoji's register is unrevealed or unknown.
func _emoji_pole_pos(vc, emoji: String, pos_by_reg: Dictionary, has_pole: bool):
	var q: int = vc.get_qubit(emoji)
	if q < 0 or not pos_by_reg.has(q):
		return null
	var base: Vector3 = pos_by_reg[q]
	if not has_pole:
		return base
	match vc.get_pole(emoji):
		0: return base + Vector3(0, R + 0.12, 0)
		1: return base + Vector3(0, -(R + 0.12), 0)
		_: return base


func _coupling_magnitude(value) -> float:
	if value is float or value is int:
		return absf(float(value))
	if value is Vector2:
		return value.length()
	if value is Array and value.size() == 2:
		# JSON complex coupling [re, im] arrives as a raw Array — it scored
		# 0.0 here, silently hiding every
		# complex-valued line.
		return Vector2(float(value[0]), float(value[1])).length()
	if value is String and value.is_valid_float():
		return absf(value.to_float())
	return 0.0


# ------------------------------------------------------ Lindblad flow arrows
## Directional pump/drain glyphs, genuinely local — unlike H-coupling/MI, these are NOT edges
## between two different registers. A pump drives population toward a register's OWN north
## pole (energy flowing in from outside); a drain pulls it out at the register's OWN south
## pole (population leaving). viz_cache.get_lindblad_outgoing() looks like the right read
## contract but is confirmed dead plumbing (BiomeBase._seed_viz_couplings deliberately never
## populates it) — so this bypasses viz_cache and reads the same live BasePlot infra flags
## BiomeEvolutionBatcher._biome_has_persistent_lindblad_channels already reads directly.
func _rebuild_lindblad_glyphs() -> void:
	_clear_lindblad_glyphs()
	if farm_ref == null or not is_instance_valid(farm_ref) or not ("grid" in farm_ref) or farm_ref.grid == null:
		return
	var grid = farm_ref.grid
	for b in _bubbles:
		if not _in_graph(b):   # reveal gate: no flow arrows on unattended registers
			continue
		var plot = grid.get_plot(b.grid_pos)
		if plot == null:
			continue
		var pos: Vector3 = b.pos
		if bool(plot.lindblad_pump_active):
			# arrow sits just outside the north pole sprite, apex pointing DOWN into it
			_spawn_lindblad_glyph(pos + Vector3(0, R + 0.42, 0), pos + Vector3(0, R + 0.24, 0), PUMP_COLOR, int(b.reg))
		if bool(plot.lindblad_drain_active):
			# arrow sits just outside the south pole sprite, apex pointing further away from it
			_spawn_lindblad_glyph(pos - Vector3(0, R + 0.24, 0), pos - Vector3(0, R + 0.42, 0), DRAIN_COLOR, int(b.reg))


func _spawn_lindblad_glyph(tail: Vector3, tip: Vector3, color: Color, register_id: int) -> void:
	var dir := (tip - tail).normalized()
	if dir.length() < 0.001:
		return

	var shaft := MeshInstance3D.new()
	var scm := CylinderMesh.new()
	scm.top_radius = 0.012; scm.bottom_radius = 0.012
	scm.height = tail.distance_to(tip) * 0.6
	scm.radial_segments = 8
	shaft.mesh = scm
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.albedo_color = color
	shaft.material_override = smat
	shaft.position = tail.lerp(tip, 0.3)
	_live.add_child(shaft)

	var head := MeshInstance3D.new()
	var hcm := CylinderMesh.new()
	hcm.top_radius = 0.0; hcm.bottom_radius = 0.055; hcm.height = 0.16
	hcm.radial_segments = 10
	head.mesh = hcm
	var hmat := StandardMaterial3D.new()
	hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hmat.albedo_color = color
	hmat.emission_enabled = true
	hmat.emission = color
	hmat.emission_energy_multiplier = 1.3
	head.material_override = hmat
	head.position = tip
	# CylinderMesh's apex (top_radius=0) faces local +Y by default; flip to face `dir`.
	if dir.y < 0:
		head.rotation_degrees = Vector3(180, 0, 0)
	_live.add_child(head)

	_lindblad_glyphs.append({"shaft": shaft, "head": head, "register_id": register_id})


func _clear_lindblad_glyphs() -> void:
	for g in _lindblad_glyphs:
		for k in ["shaft", "head"]:
			if g.get(k) != null and is_instance_valid(g[k]):
				g[k].queue_free()
	_lindblad_glyphs.clear()


## Multiply the zoom by `factor` (>1 = zoom in), clamped to [CAM_DIST_MIN, CAM_DIST_MAX]
## of the base camera distance. Returns the resulting distance scale.
func zoom_by(factor: float) -> float:
	if factor <= 0.0 or _cam == null:
		return _cam_dist_scale
	_cam_dist_scale = clampf(_cam_dist_scale / factor, CAM_DIST_MIN, CAM_DIST_MAX)
	_cam.position = CAM_BASE_POS * _cam_dist_scale + _orbit_anchor
	_cam.look_at(CAM_LOOK_AT + _orbit_anchor, Vector3.UP)
	_update_camera_framing()
	return _cam_dist_scale


## Two-finger pinch. Raw touch is tracked in _input (it runs before GUI routing and
## sees every finger); the emulated mouse from finger 0 is suppressed in _gui_input
## while a pinch is live, and a gesture that began on an orb is cancelled so it can
## neither chain nor tap on release. Single-finger paths are untouched.
func _input(ev: InputEvent) -> void:
	if ev is InputEventMagnifyGesture:
		if is_visible_in_tree() and get_global_rect().has_point(get_global_mouse_position()):
			zoom_by(ev.factor)
		return
	if ev is InputEventScreenTouch:
		var local: Vector2 = ev.position - global_position
		if ev.pressed:
			if not is_visible_in_tree() or not get_global_rect().has_point(ev.position):
				return
			_touch_pos[ev.index] = local
			if _touch_pos.size() == 2:
				_pinch_blocking = true
				_chain_mode = false
				_chain = []
				_end_chain()
				_press_moved = true
				_dragging = false
				_pinch_prev_span = _pinch_span()
		else:
			_touch_pos.erase(ev.index)
			_pinch_prev_span = _pinch_span() if _touch_pos.size() == 2 else 0.0
			if _touch_pos.is_empty():
				_pinch_blocking = false
	elif ev is InputEventScreenDrag and _touch_pos.has(ev.index):
		_touch_pos[ev.index] = ev.position - global_position
		if _touch_pos.size() == 2 and _pinch_prev_span > 1.0:
			var span := _pinch_span()
			if span > 1.0:
				zoom_by(span / _pinch_prev_span)
				_pinch_prev_span = span
			get_viewport().set_input_as_handled()


func is_pinching() -> bool:
	return _pinch_blocking


func _pinch_span() -> float:
	var pts: Array = _touch_pos.values()
	return (pts[0] as Vector2).distance_to(pts[1] as Vector2) if pts.size() == 2 else 0.0


## The first meaningful orbit drag is a campaign fact (wayfinding: "look around").
## Recorded once per field as the "orbit" gate; touch drags arrive as emulated mouse.
const ORBIT_LESSON_PX: float = 60.0
var _orbit_travel: float = 0.0
var _orbit_noted: bool = false


func _note_orbit() -> void:
	var qm = InstrumentLocator.resolve_quest_manager(self, farm_ref)
	if qm != null and qm.has_method("record_quantum_action"):
		qm.record_quantum_action("orbit", {})


func _gui_input(ev: InputEvent) -> void:
	if _pinch_blocking and (ev is InputEventMouseButton or ev is InputEventMouseMotion):
		# Touch emulates a mouse from finger 0; during/after a pinch that must not
		# orbit, chain, or tap-pick.
		accept_event()
		return
	if ev is InputEventMouseButton and ev.pressed and not ev.is_echo():
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_by(1.0 / WHEEL_ZOOM_STEP)
			return
		if ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_by(WHEEL_ZOOM_STEP)
			return
	if ev is InputEventMouse:
		_pointer_pos = ev.position
	# ONE pointer, three gestures, disambiguated by where the press lands and whether it moves:
	#   • press+release on a plot, no drag → TAP → node_clicked(grid_pos) → handle_bubble_tap
	#   • press on an orb, drag across 2+ orbs → CHAIN → chain_swiped([grid_pos…]) → bell/cluster
	#   • press off the orbs, drag → ORBIT the camera (never dispatches a game action)
	# A right-click dispatches through the gather path in FarmView.
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_press_pos = ev.position
			_press_msec = Time.get_ticks_msec()
			_hold_fired = false
			_press_moved = false
			_dragging = false
			var hit := _plot_at(ev.position, _orb_hit_radius())
			_hold_armed = hit.has("reg")
			if hit.has("reg"):
				# press began ON an orb → this drag builds a gate chain, not an orbit
				_chain_mode = true
				_chain = [hit]
				_flash_orb(hit)
			else:
				_chain_mode = false
				_chain = []
		else:
			_hold_armed = false
			if _hold_fired:
				_hold_fired = false   # the hold already acted while the button was down
			elif _chain_mode and _chain.size() >= 2:
				_emit_chain()
			elif not _press_moved:
				_try_pick(ev.position, ev.button_index, ev.shift_pressed)
			_end_chain()
			_dragging = false
	elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_RIGHT and ev.pressed:
		_try_pick(ev.position, ev.button_index, ev.shift_pressed)
	elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_MIDDLE and ev.pressed:
		# Middle click = the Pause verb; FarmView dispatches it by action id. No plot involved.
		node_clicked.emit(GridSentinel.INVALID_POSITION, ev.button_index, false)
	elif ev is InputEventMouseMotion and ev.button_mask == 0:
		# Plain hover (no button held): the rail answers with a lift + hand cursor.
		_update_rail_hover(ev.position)
	elif ev is InputEventMouseMotion and (ev.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		if not _press_moved and ev.position.distance_to(_press_pos) > 7.0:
			_press_moved = true
			_hold_armed = false
		if _chain_mode:
			# extend the chain when the pointer crosses onto a NEW orb (dedup consecutive:
			# a node re-enters only if it isn't the current tail)
			var hit := _plot_at(ev.position, _orb_hit_radius())
			if hit.has("reg") and (_chain.is_empty() or int(hit.reg) != int((_chain.back() as Dictionary).reg)):
				_chain.append(hit)
				_flash_orb(hit)
		elif _press_moved:
			_dragging = true
			_orbit_travel += ev.relative.length()
			if _orbit_travel >= ORBIT_LESSON_PX and not _orbit_noted:
				_orbit_noted = true
				_note_orbit()
			_pivot.rotate_object_local(Vector3.UP, ev.relative.x * 0.008)
			_pivot.rotate_object_local(Vector3.RIGHT, ev.relative.y * 0.008)


## Resolution-relative screen-pixel hit radii (so picking survives high-DPI / 4K, where a
## fixed pixel radius would be far too small). Scale gently with the viewport height.
func _orb_hit_radius() -> float:
	return maxf(56.0, size.y * 0.07)


func _portal_hit_radius() -> float:
	return maxf(46.0, size.y * 0.055)


## Hover feedback for the portal rail only (a handful of orbs — cheap per-motion test).
## The lift matches the HUD chips' hover (modulate 1.35) and the cursor flips to the
## hand, so the pointer itself says "clickable".
func _update_rail_hover(screen_pos: Vector2) -> void:
	if _cam == null:
		return
	var hov := ""
	var best_d := _portal_hit_radius()
	for p in _portals:
		if not is_instance_valid(p.mesh) or _cam.is_position_behind(p.mesh.global_position):
			continue
		var d := _cam.unproject_position(p.mesh.global_position).distance_to(screen_pos)
		if d < best_d:
			best_d = d
			hov = str(p.name)
	if hov == _rail_hover_name:
		return
	_rail_hover_name = hov
	for p in _portals:
		var on := str(p.name) == hov
		if p.get("hue_ring") != null and is_instance_valid(p.hue_ring):
			p.hue_ring.scale = Vector3.ONE * (1.18 if on else 1.0)
		if p.get("sprite") != null and is_instance_valid(p.sprite):
			p.sprite.modulate = RAIL_HOVER_LIFT if on else Color.WHITE
		if p.get("label") != null and is_instance_valid(p.label):
			p.label.modulate = Color(1, 1, 1, 1) if on else PORTAL_LABEL_COLOR
	Input.set_default_cursor_shape(
		Input.CURSOR_POINTING_HAND if hov != "" else Input.CURSOR_ARROW)


func _notification(what: int) -> void:
	# Leaving the field entirely must hand the arrow back — a sticky hand cursor over
	# the HUD would promise clicks the HUD may not offer.
	if what == NOTIFICATION_MOUSE_EXIT and _rail_hover_name != "":
		_rail_hover_name = ""
		for p in _portals:
			if p.get("hue_ring") != null and is_instance_valid(p.hue_ring):
				p.hue_ring.scale = Vector3.ONE
			if p.get("sprite") != null and is_instance_valid(p.sprite):
				p.sprite.modulate = Color.WHITE
			if p.get("label") != null and is_instance_valid(p.label):
				p.label.modulate = PORTAL_LABEL_COLOR
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)


## Nearest plot within radius, including empty ground. Portal picks are resolved separately.
func _plot_at(screen_pos: Vector2, radius: float) -> Dictionary:
	if _cam == null:
		return {}
	var best := {}
	var best_d := radius
	for b in _plots:
		if not is_instance_valid(b.mesh):
			continue
		var wp := _plot_world_pos(b)
		if _cam.is_position_behind(wp):
			continue
		var d := _cam.unproject_position(wp).distance_to(screen_pos)
		if d < best_d:
			best_d = d
			best = b
	return best


## Harvest-loop juice (#60): squash-and-stretch the register's state dot — wide and
## flat at the punch, springing back through the same decay as the pick-flash. Purely
## cosmetic; FloatingRewardLayer drives it with FeedbackTuning's sizes.
func punch_register(_biome_name: String, register_id: int, strength: float,
		squash: float = 0.0) -> void:
	if strength <= 0.0:
		return
	for b in _bubbles:
		if int(b.reg) == register_id and b.get("dot") != null and is_instance_valid(b.dot):
			b.dot.scale = Vector3(1.0 + strength, maxf(0.3, 1.0 - squash * strength), 1.0 + strength)
			return


## Brief scale pop on an orb's state dot so it reads as "picked up" by the chain; the pop
## decays back to 1.0 in _process (same path as the tap pick-flash).
func _flash_orb(b: Dictionary) -> void:
	if b.get("dot") != null and is_instance_valid(b.dot):
		b.dot.scale = Vector3.ONE * 1.8


## Emit the gathered chain as an Array[Vector2i] of grid positions — the exact payload
## FarmView._on_chain_swiped expects: apply_chain_gate builds bell (2) / cluster (3+).
func _emit_chain() -> void:
	var positions: Array[Vector2i] = []
	for b in _chain:
		if (b as Dictionary).has("grid_pos"):
			positions.append(b.grid_pos)
	if positions.size() >= 2:
		chain_swiped.emit(positions)


func _end_chain() -> void:
	_chain_mode = false
	_chain = []
	if _chain_mesh != null and _chain_mesh.mesh is ImmediateMesh:
		(_chain_mesh.mesh as ImmediateMesh).clear_surfaces()


## Draw the live gold thread through the orbs the current chain-swipe has gathered (in the
## orbs' own pivot-local space, so it tracks them; orbit is frozen while chaining). Cleared
## when no chain is active.
func _draw_chain() -> void:
	if _chain_mesh == null or not (_chain_mesh.mesh is ImmediateMesh):
		return
	var cm: ImmediateMesh = _chain_mesh.mesh
	cm.clear_surfaces()
	if not _chain_mode or _chain.size() < 2:
		return
	# bright near-white gold so the live thread reads distinctly against the static gold
	# ripeness rings it passes through
	var gold := Color(1.0, 0.95, 0.72, 0.96)
	cm.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in range(1, _chain.size()):
		var a: Vector3 = (_chain[i - 1] as Dictionary).pos
		var b: Vector3 = (_chain[i] as Dictionary).pos
		cm.surface_set_color(gold)
		cm.surface_add_vertex(a)
		cm.surface_set_color(gold)
		cm.surface_add_vertex(b)
	cm.surface_end()


## Shared rail-dive: set the active biome, then speak the confirm tail. The old
## direct set_active_biome here switched SILENTLY — no "→ Village" toast, no Focus
## repoint, a pending destructive confirm left armed: byte-for-byte the wave-5
## defect the bar's biome_confirmed grammar was built to fix. The emit happens ONLY
## when the switch actually landed (a click that does nothing must say so —
## anti-gating).
func _dive_to_biome(nm: String) -> void:
	var abm = get_node_or_null("/root/ActiveBiomeManager")
	if abm == null or not abm.has_method("set_active_biome"):
		return
	var old := str(abm.get_active_biome()) if abm.has_method("get_active_biome") else ""
	# The ring key is read before the move: the ring is the one beside where you stand now.
	var key := ""
	if farm_ref != null and is_instance_valid(farm_ref) and farm_ref.has_method("parent_ring"):
		for entry in farm_ref.parent_ring():
			if str(entry.get("name", "")) == nm:
				key = str(entry.get("key", ""))
	var res: Dictionary = abm.set_active_biome(nm)
	if not bool(res.get("success", false)):
		_toast(str(res.get("message", "")))
	elif nm != old:
		biome_confirmed.emit(old, nm, key)
	biome_selected.emit(nm)


func _try_pick(screen_pos: Vector2, button: int, shift: bool = false) -> void:
	if _cam == null:
		return
	# Ascend first: the one fixed portal that leaves the current fractal child world.
	if _ascend_portal != null and is_instance_valid(_ascend_portal.mesh):
		var wpa: Vector3 = _ascend_portal.mesh.global_position
		if not _cam.is_position_behind(wpa) and _cam.unproject_position(wpa).distance_to(screen_pos) < _portal_hit_radius():
			if ascend_requested.get_connections().size() > 0:
				ascend_requested.emit()
			elif farm_ref != null and is_instance_valid(farm_ref) and ("instrument" in farm_ref) and farm_ref.instrument != null:
				# No game shell (the standalone instrument): act directly, nothing to speak to.
				var asc: Dictionary = farm_ref.instrument.action_ascend()
				if bool(asc.get("success", false)):
					biome_selected.emit(str(asc.get("biome_name", "")))
			_consume_tap()
			return
	# Sibling portals next: their rail lives in empty space, no orb overlap to arbitrate.
	var bestp = null
	var bestp_d := _portal_hit_radius()
	for p in _portals:
		if not is_instance_valid(p.mesh):
			continue
		var wpp: Vector3 = p.mesh.global_position
		if _cam.is_position_behind(wpp):
			continue
		var dp := _cam.unproject_position(wpp).distance_to(screen_pos)
		if dp < bestp_d:
			bestp_d = dp
			bestp = p
	if bestp != null:
		_dive_to_biome(str(bestp.name))
		_consume_tap()
		return
	# Plot vs descend satellite: the satellite sits only ~0.42 units off its orb, well inside
	# the orb's own hit radius, so strict ordering either steals the orb's outer half (the
	# old bug: every outer-edge click dove into a fractal world) or makes the satellite
	# unclickable. NEAREST-WINS between the two, and only VISIBLE satellites compete (they
	# render on the focused, revealed orb only).
	var best := _plot_at(screen_pos, _orb_hit_radius())
	var best_d := INF if best.is_empty() else _cam.unproject_position(best.mesh.global_position).distance_to(screen_pos)
	var bestd = null
	var bestd_d := _portal_hit_radius() * 0.75
	for dp2 in _descend_portals:
		if not is_instance_valid(dp2.mesh) or not dp2.mesh.is_visible_in_tree():
			continue
		var wpd: Vector3 = dp2.mesh.global_position
		if _cam.is_position_behind(wpd):
			continue
		var dd := _cam.unproject_position(wpd).distance_to(screen_pos)
		if dd < bestd_d:
			bestd_d = dd
			bestd = dp2
	if bestd != null and bestd_d < best_d:
		# Descend: Chart the icon in that register — real recursive depth. In the game the
		# key's authority (QII.chart_node) acts and speaks.
		if descend_requested.get_connections().size() > 0:
			descend_requested.emit(str(bestd.biome_name), int(bestd.register_id))
		elif farm_ref != null and is_instance_valid(farm_ref) and ("instrument" in farm_ref) and farm_ref.instrument != null:
			var desc: Dictionary = farm_ref.instrument.action_chart(str(bestd.biome_name), int(bestd.register_id))
			if bool(desc.get("success", false)):
				biome_selected.emit(str(desc.get("biome_name", "")))
		_consume_tap()
		return
	if not best.is_empty():
		# brief pick flash so the tap reads even before the game's own feedback lands
		if best.get("dot") != null and is_instance_valid(best.dot):
			best.dot.scale = Vector3.ONE * 2.2
		node_clicked.emit(best.grid_pos, button, shift)
		_consume_tap()
	else:
		# A genuine miss (nothing within hit radius of a real, non-drag tap) used to be a
		# silent no-op — live force dynamics continuously move every orb (correlated pulls,
		# state evolution), so a target that was reachable a moment ago can drift past the
		# click point with ZERO on-screen sign anything went wrong (worse still while the
		# renderer also had its own passive idle rotation, since removed — 2026-08-06,
		# "all motion should have meaning"). A player who doesn't notice then presses an
		# action chip, which fires
		# against whatever plot is still focused from their LAST successful tap — not the
		# one they just tried to reach (mouse-only campaign wave 6, earnest: repeated
		# no_tap_target on a plot that was tappable minutes earlier, then a chip-fired
		# incorporate landed on a different, already-known plot). This won't spam during
		# camera-orbit drags — _try_pick only runs on a real press+release, never a drag.
		_toast("Nothing there — the field keeps moving, aim again")


## True if a genuine 3D pick (ascend portal, sibling portal, plot, or descend satellite)
## exists at screen_pos — the same candidate set _try_pick checks, with no side effects.
## "2D is being deprecated" (owner ruling, 2026-08-06): any HUD Control whose fixed band
## structurally overlaps the field's live orbit space calls this before claiming a tap, so
## a real orb under a chip wins the dispute instead of the chip silently (or worse,
## misleadingly) eating it — see SelectionButtonRow._defers_to_field3d.
func has_pickable_target(screen_pos: Vector2) -> bool:
	if _cam == null:
		return false
	if _ascend_portal != null and is_instance_valid(_ascend_portal.mesh):
		var wpa: Vector3 = _ascend_portal.mesh.global_position
		if not _cam.is_position_behind(wpa) and _cam.unproject_position(wpa).distance_to(screen_pos) < _portal_hit_radius():
			return true
	for p in _portals:
		if not is_instance_valid(p.mesh):
			continue
		var wpp: Vector3 = p.mesh.global_position
		if _cam.is_position_behind(wpp):
			continue
		if _cam.unproject_position(wpp).distance_to(screen_pos) < _portal_hit_radius():
			return true
	if not _plot_at(screen_pos, _orb_hit_radius()).is_empty():
		return true
	for dp2 in _descend_portals:
		if not is_instance_valid(dp2.mesh) or not dp2.mesh.is_visible_in_tree():
			continue
		var wpd: Vector3 = dp2.mesh.global_position
		if _cam.is_position_behind(wpd):
			continue
		if _cam.unproject_position(wpd).distance_to(screen_pos) < _portal_hit_radius() * 0.75:
			return true
	return false


## Same intent as has_pickable_target() above, but with a much tighter hit radius --
## has_pickable_target()'s ~56px radius is the right generosity for a player aiming
## directly at a small on-screen orb from a sloppy point, but is much too generous for
## deciding whether a HUD row should defer a click: a row spans 300+px, and 56px is wide
## enough that an orb merely drifting into the same general neighborhood (not actually
## touching the row) still matched, silently eating ordinary, visually un-overlapped tab
## clicks (mouse-only campaign wave 13: an eagle orb resting ~22px above the Village tab's
## own rendered edge -- comfortably clear of it on screen -- was still enough to make the
## tab stop switching biomes). A tight radius only defers when a target is genuinely
## touching/near the exact click point, which is what "this row and that orb are visually
## ambiguous at this pixel" actually means.
func has_pickable_target_near(screen_pos: Vector2, radius: float) -> bool:
	if _cam == null:
		return false
	if _ascend_portal != null and is_instance_valid(_ascend_portal.mesh):
		var wpa: Vector3 = _ascend_portal.mesh.global_position
		if not _cam.is_position_behind(wpa) and _cam.unproject_position(wpa).distance_to(screen_pos) < radius:
			return true
	for p in _portals:
		if not is_instance_valid(p.mesh):
			continue
		var wpp: Vector3 = p.mesh.global_position
		if _cam.is_position_behind(wpp):
			continue
		if _cam.unproject_position(wpp).distance_to(screen_pos) < radius:
			return true
	if not _plot_at(screen_pos, minf(radius, _orb_hit_radius())).is_empty():
		return true
	for dp2 in _descend_portals:
		if not is_instance_valid(dp2.mesh) or not dp2.mesh.is_visible_in_tree():
			continue
		var wpd2: Vector3 = dp2.mesh.global_position
		if _cam.is_position_behind(wpd2):
			continue
		if _cam.unproject_position(wpd2).distance_to(screen_pos) < radius:
			return true
	return false


## Entry point for a HUD Control that just deferred its own tap to this field (see
## has_pickable_target above) — runs the exact same pick geometry a direct field tap
## would, just entered from outside _gui_input since the HUD control, not the field,
## was the one Godot's picking actually delivered the event to.
func receive_deferred_tap(screen_pos: Vector2, button: int, shift: bool = false) -> void:
	_try_pick(screen_pos, button, shift)


## Join the TouchInputManager tap-arbitration protocol: marking the tap consumed
## stops any later (deferred) handler — e.g. a hidden-but-listening rack — from dispatching
## the SAME click a second time against a different plot.
func _consume_tap() -> void:
	var tim = get_node_or_null("/root/TouchInputManager")
	if tim != null and tim.has_method("consume_current_tap"):
		tim.consume_current_tap()


## Screen position of a register's orb — FloatingRewardLayer uses this to anchor world-space
## reward fliers/bursts to the 3D orbs. Returns (-1,-1) when the register has no visible orb
## (the reward layer then falls back to a centred spawn).
func get_register_screen_position(_biome_name: String, register_id: int) -> Vector2:
	if _cam != null:
		for b in _bubbles:
			if int(b.reg) == register_id and is_instance_valid(b.mesh):
				if not _cam.is_position_behind(b.mesh.global_position):
					return _cam.unproject_position(b.mesh.global_position)
	return Vector2(-1, -1)


## dev-only: simulate a real tap on register `idx` by unprojecting its orb to screen and
## running the actual pick geometry (exercises unproject → nearest → node_clicked → the
## FarmView → handle_bubble_tap chain). Returns the grid_pos tapped, or (-9,-9) on failure.
func dev_tap_register(idx: int) -> Vector2i:
	if idx < 0 or idx >= _bubbles.size():
		return Vector2i(-9, -9)
	var b = _bubbles[idx]
	if not is_instance_valid(b.mesh) or _cam == null:
		return Vector2i(-9, -9)
	_try_pick(_cam.unproject_position(b.mesh.global_position), MOUSE_BUTTON_LEFT)
	return b.grid_pos


## dev-only: tap the orb's outer EDGE (offset toward its descend satellite) — the exact
## point the old satellite-first pick order stole from the orb. The centre-tap probe
## above could never catch that bug: the orb always wins at its own centre.
func dev_tap_register_edge(idx: int) -> Vector2i:
	if idx < 0 or idx >= _bubbles.size():
		return Vector2i(-9, -9)
	var b = _bubbles[idx]
	if not is_instance_valid(b.mesh) or _cam == null:
		return Vector2i(-9, -9)
	var centre := _cam.unproject_position(b.mesh.global_position)
	var dir3 := (b.pos as Vector3).normalized() if (b.pos as Vector3).length() > 0.01 else Vector3.UP
	var sat := _cam.unproject_position(b.mesh.global_position + dir3 * 0.42)
	var toward := (sat - centre).normalized() if sat.distance_to(centre) > 0.5 else Vector2.RIGHT
	_try_pick(centre + toward * (_orb_hit_radius() * 0.8), MOUSE_BUTTON_LEFT)
	return b.grid_pos


## ------------------------------------------------------ rig/harness surface
## The rig's per-bubble read, so automated drives (the act
## campaign, tap_to_farm probe) can enumerate + target orbs under the 3D field. `visible`
## mirrors the reveal-on-first-touch state — the
## 3D field used to report a blanket true here ("3D shows all registers"), which was true of
## the RENDER but not of the rig surface's honesty; fixed per task #405.
##
## Since the fog-ball ruling (2026-08-11) `visible` deliberately does NOT mean "on screen":
## an unattended register draws a dimmed, unlabelled ball and is fully tappable, so it reports
## visible=false (nothing about its STATE is on show) with a real `screen_pos` to aim at.
## `screen_pos` is the on-screen truth; `visible` is the attended truth. A mouse leg that
## filters its targets on `visible` will believe it cannot click the ground it can see —
## which is precisely how #513 read as "unrevealed plots have no mouse target".
##
func rig_bubble_state() -> Array:
	var out: Array = []
	for b in _bubbles:
		if not is_instance_valid(b.mesh):
			continue
		var sp := Vector2(-1, -1)
		if _cam != null and not _cam.is_position_behind(b.mesh.global_position):
			sp = _cam.unproject_position(b.mesh.global_position)
		out.append({
			"pos": [int(b.grid_pos.x), int(b.grid_pos.y)],
			"visible": _bubble_shown(b),
			"attended": _is_plot_attended(b.grid_pos),
			"biome": _last_biome,
			"register_id": int(b.reg),
			"axis": "%s%s" % [str(b.get("north_e", "")), str(b.get("south_e", ""))],
			"screen_pos": [int(sp.x), int(sp.y)],
			"lit": bool(b.get("lit", false)),
			"held_by_chart": bool(b.get("held_by_chart", false)),
			"held_mark_shown": b.get("held_mark") != null and is_instance_valid(b.get("held_mark")) and bool(b.get("held_mark").visible),
			"held_mark_glyph": str(b.get("held_mark_glyph", "")),
			"held_mark_class": str(b.get("held_mark").get_class()) if b.get("held_mark") != null and is_instance_valid(b.get("held_mark")) else "",
			"bank_badge": _rig_bank_badge(b),
			"cage": _rig_cage(b),
			"marks": _rig_marks(b),
			"layout": _rig_layout(b),
		})
	return out


## Rig read of where a bubble sits and why: its pivot-local position, its body size (ball scale as
## set on the node), whether it is a node of the graph or sits on the shelf, its shelf slot, and
## the four inputs the force step took from its reading (p, r, target, ties, news).
func _rig_layout(b: Dictionary) -> Dictionary:
	var rec: Dictionary = b.get("reading", {})
	var mesh = b.get("mesh")
	var ties := {}
	for partner in (rec.get("ties", {}) as Dictionary):
		ties[str(partner)] = rec["ties"][partner]
	var p: Vector3 = b.pos
	return {
		"pos": [p.x, p.y, p.z],
		"size": mesh.scale.x if (mesh != null and is_instance_valid(mesh)) else 0.0,
		"shelf": not bool(b.get("in_graph", false)),
		"slot": int(b.get("slot", -1)),
		"radius": R,
		"dot_r": ((b.dot.position - b.pos).length() if is_instance_valid(b.get("dot")) else 0.0),
		"body_floor": FFL.BODY_FLOOR,
		"inputs": {
			"p": rec.get("p", null), "r": rec.get("r", null), "target": rec.get("target", null),
			"news": rec.get("news", null), "ties": ties, "phi": rec.get("phi", null),
		} if bool(b.get("in_graph", false)) else {},
	}


## Rig read of the bank badge as drawn: how many sprites and labels of it are alive, and the
## totals it was built from (what the badge says, taken off the nodes' own count).
func _rig_bank_badge(b: Dictionary) -> Dictionary:
	var nodes := 0
	for n in b.get("bank_nodes", []):
		if n != null and is_instance_valid(n):
			nodes += 1
	return {"nodes": nodes, "sig": str(b.get("bank_sig", "{}"))}


## Rig read of what the cage DRAWS for one bubble, taken off the nodes and not off the
## data that fed them: the ring count, each bar's angle and length as set on its node
## (angle in the plane's own axes, length in unit-ball units), which dial replaces the
## cage, whether it glows, and the brightness (alpha) of the rings. `reading` is the
## GlyphReading r/theta/phi the marks were built from.
func _rig_cage(b: Dictionary) -> Dictionary:
	var rec: Dictionary = b.get("reading", {})
	var out := {
		"rings": 0, "bars": [], "dial": _dial_kind(b), "glow": false, "brightness": 0.0,
		"reading": {"r": rec.get("r", 0.0), "theta": rec.get("theta", 0.0), "phi": rec.get("phi", 0.0), "ask": rec.get("ask", 0.0)},
	}
	out["glow"] = _dial_glows(str(out["dial"]))
	var cage = b.get("cage")
	if cage == null or not is_instance_valid(cage) or not cage.visible:
		return out
	var rings: Array = cage.get_meta("rings")
	var bars: Array = cage.get_meta("bars")
	for i in CAGE_PLANES.size():
		if rings[i].visible:
			out["rings"] = int(out["rings"]) + 1
		var bar: MeshInstance3D = bars[i]
		if not bar.visible:
			continue
		var axes := _plane_axes(CAGE_PLANES[i])
		var x: Vector3 = bar.transform.basis.x / R
		out["bars"].append({
			"plane": CAGE_PLANES[i],
			"angle": atan2(x.dot(axes[1]), x.dot(axes[0])),
			"length": x.length(),
		})
	out["brightness"] = (cage.get_meta("ring_mat") as StandardMaterial3D).albedo_color.a
	return out


func _rig_plot_pos(plot: Dictionary) -> Array:
	var node = plot.get("mesh")
	if node == null or not is_instance_valid(node):
		return []
	var p: Vector3 = node.position
	return [p.x, p.y, p.z]


## Names of the nodes this bubble currently owns (the rig's way to ask "does the retired
## mark still exist?").
func _rig_marks(b: Dictionary) -> Array:
	var out: Array = []
	for k in b:
		var v = b[k]
		if v is Node and is_instance_valid(v):
			out.append(str(k))
	out.sort()
	return out


## Rig support: the rail as data — name, key, live screen center, placeholder flag —
## so a blind mouse seat can enumerate and click the biome doors. The rail is 3D
## meshes: the Control-walking `clickables` verb cannot see it by design, so this is
## the seat's ONLY enumeration of the mouse biome-switch affordance.
func rig_portals() -> Array:
	var out: Array = []
	for p in _portals:
		if not is_instance_valid(p.mesh):
			continue
		var sp := Vector2(-1, -1)
		if _cam != null and not _cam.is_position_behind(p.mesh.global_position):
			sp = _cam.unproject_position(p.mesh.global_position)
		out.append({
			"name": str(p.name),
			"key": str(p.get("key", "")),
			"screen_pos": [int(sp.x), int(sp.y)],
			"placeholder": bool(p.get("placeholder", false)),
		})
	return out


## Rig support: the fractal doors as data — the descend satellites a player can see
## right now (only the focused, revealed orb shows one) and the ascend portal (only
## inside a child world). Same visibility rule _try_pick uses, so a driver aiming here
## clicks exactly what a player could.
func rig_fractal_portals() -> Dictionary:
	var descend: Array = []
	for dp in _descend_portals:
		if not is_instance_valid(dp.mesh) or not dp.mesh.visible or _cam == null:
			continue
		if _cam.is_position_behind(dp.mesh.global_position):
			continue
		var sp := _cam.unproject_position(dp.mesh.global_position)
		descend.append({"biome": str(dp.biome_name), "register_id": int(dp.register_id),
				"screen_pos": [int(sp.x), int(sp.y)]})
	var ascend = null
	if _ascend_portal != null and is_instance_valid(_ascend_portal.mesh) and _cam != null \
			and not _cam.is_position_behind(_ascend_portal.mesh.global_position):
		var ap := _cam.unproject_position(_ascend_portal.mesh.global_position)
		ascend = [int(ap.x), int(ap.y)]
	return {"descend": descend, "ascend": ascend}


## What the field believes it is drawing, and — when it is drawing nothing — why.
##
## `rendering` is the biome whose registers are on screen; `wants` is the biome the
## ActiveBiomeManager says the player is standing in. They must match. A driver that
## only reads bubble_state cannot tell "the field is empty" from "the field is showing
## the wrong country," which is how #519 survived a whole mouse-only campaign.
func rig_field_status() -> Dictionary:
	var abm = get_node_or_null("/root/ActiveBiomeManager")
	var wants := str(abm.get_active_biome()) if (abm != null and abm.has_method("get_active_biome")) else ""
	var grid = _farm_grid()
	var seen: Array = []
	if grid != null and grid.has_method("get_all_biomes"):
		for k in grid.get_all_biomes().keys():
			seen.append(str(k))
	seen.sort()
	var plots: Array = []
	var focused := _selected_plot()
	for plot in _plots:
		var center := rig_screen_pos_for_grid(plot.grid_pos)
		plots.append({
			"pos": [plot.grid_pos.x, plot.grid_pos.y],
			"screen_pos": [center.x, center.y],
			"key": plot.slot_lbl.text if plot.has("reg") else plot.mesh.text,
			"occupied": plot.has("reg"),
			"focused": plot == focused,
			"checked": selected_plot_positions.has(plot.grid_pos),
			"dial": _dial_kind(plot),
			"glow": _dial_glows(_dial_kind(plot)),
			"shelf": not bool(plot.get("in_graph", false)),
			"slot": int(plot.get("slot", -1)),
			"world_pos": _rig_plot_pos(plot),
		})
	return {
		"rendering": _last_biome,
		"wants": wants,
		"agrees": _last_biome != "" and _last_biome == wants,
		"blocked": _field_blocked,
		"registers": _bubbles.size(),
		"plots": plots,
		"viewport": [size.x, size.y],
		"hit_radius": _orb_hit_radius(),
		# The world the field can actually see. A field wired to a dead farm still
		# renders happily — it just renders yesterday's world (#519).
		"grid_biomes": seen,
		"farm_is_live": _farm_is_live(),
		"multi_live": _multi_live,
		"cost": {
			"frames": int(_cost_us["frames"]),
			"tick_us_mean": float(_cost_us["tick"]) / float(maxi(int(_cost_us["frames"]), 1)),
			"layout_us_mean": float(_cost_us["force"]) / float(maxi(int(_cost_us["frames"]), 1)),
			"tick_us_max": int(_cost_us["tick_max"]),
			"layout_us_max": int(_cost_us["force_max"]),
			"samples": int(_cost_us["samples"]),
			"clock": {"sim_s": _sim_clock_s, "steps": _sim_steps, "pending_s": _sim_acc},
			"sample_us_mean": float(_cost_us["sample_us"]) / float(maxi(int(_cost_us["samples"]), 1)),
			"waterfall_us_mean": float(_cost_us["waterfall"]) / float(maxi(int(_cost_us["frames"]), 1)),
			"waterfall_us_max": int(_cost_us["waterfall_max"]),
		},
	}


## Rig read of the waterfall as drawn: where the view is in the record, the heads of the last
## tick beside the orbs they were drawn to, and the last build's report. {} with no record.
func rig_waterfall_state() -> Dictionary:
	if _wf_history == null or not is_instance_valid(_waterfall):
		return {}
	var past := _wf_history.is_past()
	var follows := _waterfall.transform.is_equal_approx(_pivot.transform)
	var orbs := {}   # plot -> the node on it; two nodes may hold one row
	for b in _bubbles:
		orbs[b.grid_pos] = [b.pos.x, b.pos.y, b.pos.z]
	var heads: Array = []
	for line in _waterfall.head_log:
		var head: Dictionary = (line as Dictionary).duplicate()
		var plot: Vector2i = head.grid_pos
		head.grid_pos = [plot.x, plot.y]
		if orbs.has(plot):
			head["orb"] = orbs[plot]
		heads.append(head)
	var axis: Vector3 = _waterfall.time_axis
	return {
		"graph": str(_waterfall.report.get("graph", "")),
		"past": past,
		"playhead_s": _wf_history.playhead_s,
		"now_s": float(farm_ref.session_clock_s),
		"camera_depth": _waterfall.camera_depth,
		"locked": not past and _waterfall.camera_depth == 0.0 and _live.visible and follows,
		"time_axis": [axis.x, axis.y, axis.z],
		"transform_is_pivot": follows,
		"live_visible": _live.visible,
		"surfaces": _waterfall.surface_count(),
		"heads": heads,
		"builds": _waterfall.builds,
		"build_us_last": _waterfall.build_us_last,
		"build_us_max": _waterfall.build_us_max,
		"report": _waterfall.report,
	}


## Is farm_ref still the farm the game is playing? A load swaps the Farm out from
## under every holder; a renderer that keeps the old one draws a world nobody is in.
func _farm_is_live() -> bool:
	if farm_ref == null or not is_instance_valid(farm_ref):
		return false
	var gsm = get_node_or_null("/root/GameStateManager")
	if gsm == null or not gsm.has_method("get_active_farm"):
		return true   # no authority to disagree with (standalone cognifold instrument)
	var live = gsm.get_active_farm()
	return live == null or live == farm_ref


## Attended = a probe is bound to the plot (the farm's own authority, not a field cache).
func _is_plot_attended(grid_pos: Vector2i) -> bool:
	if farm_ref == null or not is_instance_valid(farm_ref) or not farm_ref.has_method("get_plot"):
		return false
	var plot = farm_ref.get_plot(grid_pos)
	return plot != null and plot.terminal != null and bool(plot.terminal.is_bound)


## Rig tap support: the live screen position of the orb at a grid position (or (-1,-1) if it
## has no visible orb). The rig injects a synthetic mouse press+release at this point, which
## _gui_input picks up as a TAP → node_clicked → handle_bubble_tap, exactly like a real tap.
func rig_screen_pos_for_grid(grid_pos: Vector2i) -> Vector2:
	if _cam == null:
		return Vector2(-1, -1)
	for b in _plots:
		if b.has("grid_pos") and b.grid_pos == grid_pos and is_instance_valid(b.mesh):
			if not _cam.is_position_behind(b.mesh.global_position):
				return _cam.unproject_position(b.mesh.global_position)
	return Vector2(-1, -1)


## dev-only: simulate a chain-swipe across the given register indices (into _bubbles),
## emitting chain_swiped exactly as a real drag would → FarmView._on_chain_swiped →
## apply_chain_gate builds a bell (2) / cluster (3+) gate. Returns the grid positions
## chained, so the screenshot harness can log the dispatch.
func dev_chain(regs: Array) -> Array:
	var positions: Array[Vector2i] = []
	_chain = []
	for r in regs:
		var idx := int(r)
		if idx < 0 or idx >= _bubbles.size():
			continue
		var b = _bubbles[idx]
		_chain.append(b)
		_flash_orb(b)
		if b.has("grid_pos"):
			positions.append(b.grid_pos)
	_chain_mode = true   # keep the gold thread drawn for the capture
	if positions.size() >= 2:
		chain_swiped.emit(positions)
	return positions


## dev-only: simulate a click on portal `idx` (dives into that biome). Returns its name.
func dev_tap_portal(idx: int) -> String:
	if idx < 0 or idx >= _portals.size():
		return "<none>"
	var p = _portals[idx]
	if not is_instance_valid(p.mesh) or _cam == null:
		return "<none>"
	_try_pick(_cam.unproject_position(p.mesh.global_position), MOUSE_BUTTON_LEFT)
	return str(p.name)


## Screen-space targeting circle. Lives as a Control child of this container so it
## paints ON the camera view, never as a mesh on the Bloch ball.
class CameraReticle extends Control:
	var host = null

	func _ready() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		resized.connect(queue_redraw)

	func _draw() -> void:
		if host != null:
			host._paint_camera_reticle()


## Stroke the dial of each checked plot (cyan), then the focused qubit's (gold). The dial
## is the cage collapsed to ONE ring facing the camera: radius is the projected orb size
## plus padding so the stroke sits AROUND the globe instead of on it, and the bar on it is
## the Bloch vector projected onto the camera plane. The focused dial and its bar glow; the
## checked ones glow while multi-select is live (_multi_live). Fog plots still get a circle
## (the cursor, not a readout) but, being dark, no bar. Plots without a register get the
## small fog circle.
func _paint_camera_reticle() -> void:
	if _sel_reticle == null or _cam == null:
		return
	if not _face.is_empty():
		_paint_past_face()
		return
	var focused := _selected_plot()
	var focus_pos = focused.get("grid_pos", null)
	for b in _plots:
		if not b.has("reg"):
			_stroke_camera_circle(b, Color(_fog, 0.54), 1.2, 0.8)
		if selected_plot_positions.has(b.get("grid_pos", Vector2i(-1, -1))):
			var glow := _dial_glows("checked")
			_stroke_camera_circle(b, CHECK_CYAN, 2.4, 1.16, glow)
			if focus_pos == null or b.get("grid_pos") != focus_pos:
				_paint_selection_light(b, 1.16, glow)
	if focused.is_empty() or not is_instance_valid(focused.get("mesh")):
		return
	var pulse := 1.0 + 0.05 * (0.5 + 0.5 * sin(_sel_pulse))
	_stroke_camera_circle(focused, Color(1.0, 0.90, 0.32, 0.98), 3.4, 1.32 * pulse, true)
	_paint_selection_light(focused, 1.32 * pulse, true)


## The dial's bar: the Bloch vector projected onto the camera plane, drawn from the
## centre out along its direction for the projected length (at most the dial), with the
## selection light at its tip. A cross-section of the state. Lit registers only.
func _paint_selection_light(b: Dictionary, radius_scale: float, glow: bool = false) -> void:
	if not bool(b.get("lit", false)) or not b.has("bloch_vis"):
		return
	var mesh = b.get("mesh")
	var wp: Vector3 = mesh.global_position
	if _cam.is_position_behind(wp):
		return
	var v: Vector3 = _pivot.global_transform.basis * (b.bloch_vis as Vector3)
	var cb := _cam.global_transform.basis
	var px := v.dot(cb.x.normalized())
	var py := v.dot(cb.y.normalized())
	var plen := Vector2(px, py).length()
	if plen < 0.02:
		return
	var center := _cam.unproject_position(wp)
	var edge := _cam.unproject_position(wp + cb.x.normalized() * R)
	var radius := center.distance_to(edge) * radius_scale + 6.0
	var at := center + Vector2(px, -py) / plen * radius * minf(plen, 1.0)   # screen y points down
	var a := clampf(plen, 0.0, 1.0)
	var bar := Color(1.0, 0.95, 0.6, a)
	if glow:
		_sel_reticle.draw_line(center, at, Color(bar, 0.16 * a), 9.0, true)
		_sel_reticle.draw_line(center, at, Color(bar, 0.32 * a), 5.5, true)
		_sel_reticle.draw_circle(at, 9.0, Color(bar, 0.22 * a))
	_sel_reticle.draw_line(center, at, Color(0.04, 0.04, 0.07, 0.88 * a), 3.4, true)
	_sel_reticle.draw_line(center, at, bar, 1.8, true)
	_sel_reticle.draw_circle(at, 5.5, Color(0.04, 0.04, 0.07, 0.88 * a))
	_sel_reticle.draw_circle(at, 3.8, bar)


func _stroke_camera_circle(b: Dictionary, color: Color, width: float, radius_scale: float, glow: bool = false) -> void:
	var mesh = b.get("mesh")
	if mesh == null or not is_instance_valid(mesh):
		return
	var wp: Vector3 = mesh.global_position
	if _cam.is_position_behind(wp):
		return
	var center := _cam.unproject_position(wp)
	var right := _cam.global_transform.basis.x.normalized()
	var edge := _cam.unproject_position(wp + right * R)
	var radius := center.distance_to(edge) * radius_scale + 6.0
	if radius < 8.0:
		return
	var stroke := maxf(width, size.y * 0.0032)
	if glow:
		_sel_reticle.draw_arc(center, radius, 0.0, TAU, 72, Color(color, color.a * 0.14), stroke * 4.2, true)
		_sel_reticle.draw_arc(center, radius, 0.0, TAU, 72, Color(color, color.a * 0.30), stroke * 2.4, true)
	# Dark understroke so the stroke reads against the bright Bloch shell and the cage
	# rings behind it: the dial is a camera glyph, not another 3D ring.
	_sel_reticle.draw_arc(center, radius, 0.0, TAU, 72, Color(0.04, 0.04, 0.07, 0.88), stroke + 2.4, true)
	_sel_reticle.draw_arc(center, radius, 0.0, TAU, 72, color, stroke, true)
