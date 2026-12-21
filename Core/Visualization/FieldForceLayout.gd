extends RefCounted

## FieldForceLayout — where the lit registers of one biome sit in the 3D field.
##
## The layout is a projection of the reading, not a drawing (docs/design/FIELD_AS_PROJECTION.md
## section 5). Four fields of each register's GlyphReading place and size its mark, and nothing
## else does:
##
##   body size   <- p * r         how much of a pure, decided state the register is
##   centrality  <- target        the share of the biome's forecast attractor its leading pole
##                                carries (`target~`); what dominates sits in the middle
##   distance    <- ties          mutual information with each other register, in bits: every pair
##                                is joined by a spring whose rest length falls and stiffness rises
##                                with the tie, so a Bell pair sits together and independent
##                                registers are held apart at the untied rest length
##   agitation   <- news          how far the reading has moved from what the field last showed;
##                                a settled register sits still, a certainty breaking moves
##
## Pure and static, like GlyphReading: it takes plain numbers and returns plain numbers, draws
## no random numbers and reads no clock. The caller steps it on a fixed sim-clock step
## (STEP_S), so the same seed and the same readings give the same positions whatever the frame
## rate. One rule for every register of every biome: no per-biome or per-entity branch.
##
## Units: world units of the field (the orb radius R is passed in). A node is
##   {id: int, size: float 0..1 (ball scale = p * r), centre: float 0..1 (target share),
##    ties: {partner_id: bits}, news: float 0..1, phase: float (Bloch phi, radians)}.

## The layout's clock is the simulation's: one phrame is PHRAME_SIM_DT sim seconds and the layout
## takes STEPS_PER_PHRAME fixed steps of it. The field feeds it from the biome's evolution count,
## so pause, fast-forward and a time skip move the layout by exactly the sim time they moved the
## simulation by; never by the frame's dt.
const _PC = preload("res://Core/Config/PhysicsConfig.gd")
const STEPS_PER_PHRAME := 3
const STEP_S := _PC.PHRAME_SIM_DT / float(STEPS_PER_PHRAME)

## The body never shrinks below this fraction of R (its ball scale). The state dot lies inside the
## cage's unit ball (radius R, |bloch| = r <= 1), so a floor of half the cage keeps the body the
## same object as its cage; body size is p * r, monotone, clamped to [BODY_FLOOR, 1].
const BODY_FLOOR := 0.5

## Mutual information that ties two registers fully, bits: one bit is a full tie (a Bell pair,
## two bits, is past it and sits together too).
const MI_FULL := 1.0

## Spring to the middle: force per unit distance, times the register's target share.
const K_CENTRE := 0.9
## Mutual repulsion: force at one unit of distance, falling as 1/d^2 (capped by REPEL_CAP).
const K_REPEL := 0.5
const REPEL_CAP := 6.0
## Tie spring: every pair of registers is joined by one, tied or not. Force per unit of stretch
## for a Bell pair; a pair that shares nothing keeps TIE_FLOOR of it, and the stiffness rises
## linearly with the tie's share of a Bell pair's information (tie_stiffness). K_TIE is bounded by
## the step: MOBILITY * (summed stiffness on a node) must stay under 2 or the step swings back
## and forth by MAX_MOVE.
const K_TIE := 5.0
const TIE_FLOOR := 0.4
## Agitation: force per unit of news.
const K_AGITATE := 0.6

## Gap between two balls' surfaces at which a Bell pair rests, in orb radii (the cage ring
## of one ball just clears the next).
const PACK_GAP_R := 1.0
## A tie of no information rests this much further than a Bell pair, in orb radii.
const TIE_SPAN_R := 4.0
## Hard floor under every pair: balls never overlap, whatever the forces say.
const HARD_GAP_R := 0.25

## Overdamped step: displacement = force * MOBILITY, at most MAX_MOVE per step.
const MOBILITY := 0.08
const MAX_MOVE := 0.2

## Placing a register: iterations to rest (stops early once nothing moves more than REST_EPS).
const SETTLE_STEPS := 600
const REST_EPS := 0.0004

## The shelf (unattended and empty plots): one slot per plot index, in a row below the graph.
const SHELF_PITCH := 0.9
const SHELF_Y := -2.3


## Where slot `slot` of `count` sits on the shelf (pivot-local). The slot depends on the plot's
## index and the plot count only: never on which plots are lit.
static func shelf_position(slot: int, count: int) -> Vector3:
	return Vector3((float(slot) - float(count - 1) * 0.5) * SHELF_PITCH, SHELF_Y, 0.0)


## A deterministic unit direction for (seed, id): hash of the biome name and the register id.
static func seed_dir(seed_name: String, id: int) -> Vector3:
	var h := ("%s:%d" % [seed_name, id]).hash()
	var a := float(h & 0xFFFF) / 65535.0 * TAU
	var z := float((h >> 16) & 0xFFFF) / 65535.0 * 2.0 - 1.0
	var s := sqrt(maxf(0.0, 1.0 - z * z))
	return Vector3(s * cos(a), z, s * sin(a))


## Where a register first appears: a short way from the middle along its seed direction.
static func seed_position(seed_name: String, id: int, radius: float) -> Vector3:
	return seed_dir(seed_name, id) * radius * 1.5


## Stiffness of the spring between two registers tied by `bits`: K_TIE * TIE_FLOOR for a pair
## that shares nothing, rising linearly to K_TIE for a full tie. Never zero: independent
## registers are held apart at the untied rest length, not left where repulsion puts them.
static func tie_stiffness(bits: float) -> float:
	var share := clampf(bits / MI_FULL, 0.0, 1.0)
	return K_TIE * (TIE_FLOOR + (1.0 - TIE_FLOOR) * share)


## Rest length of a tie of `bits`, between two balls of body radii ra and rb.
static func rest_length(bits: float, ra: float, rb: float, radius: float) -> float:
	var share := clampf(bits / MI_FULL, 0.0, 1.0)
	return ra + rb + radius * (PACK_GAP_R + (1.0 - share) * TIE_SPAN_R)


## One fixed step. `pos` is {id: Vector3} and is updated in place; every node must have an entry.
## Returns the largest displacement made this step.
static func step(nodes: Array, pos: Dictionary, radius: float, seed_name: String) -> float:
	var n := nodes.size()
	if n == 0:
		return 0.0
	var force: Array = []
	force.resize(n)
	var body: Array = []
	body.resize(n)
	for i in range(n):
		var nd: Dictionary = nodes[i]
		body[i] = maxf(float(nd["size"]), 0.04) * radius
		var x: Vector3 = pos[nd["id"]]
		var f: Vector3 = -x * (K_CENTRE * clampf(float(nd["centre"]), 0.0, 1.0))
		var news := clampf(float(nd["news"]), 0.0, 1.0)
		if news > 0.0:
			var a := atan2(seed_dir(seed_name, int(nd["id"])).z, seed_dir(seed_name, int(nd["id"])).x)
			var ph := float(nd["phase"])
			f += Vector3(cos(ph + a), 0.5 * sin(2.0 * ph + a), sin(ph + a)) * (K_AGITATE * news)
		force[i] = f
	for i in range(n):
		var ni: Dictionary = nodes[i]
		var xi: Vector3 = pos[ni["id"]]
		for j in range(i + 1, n):
			var nj: Dictionary = nodes[j]
			var d: Vector3 = xi - Vector3(pos[nj["id"]])
			var dist := d.length()
			var dir := d / dist if dist > 1e-6 else seed_dir(seed_name, int(ni["id"]) * 31 + int(nj["id"]))
			var mag := minf(K_REPEL / maxf(dist * dist, 1e-4), REPEL_CAP)
			var tie := maxf(float(ni["ties"].get(nj["id"], 0.0)), float(nj["ties"].get(ni["id"], 0.0)))
			mag -= tie_stiffness(tie) * (dist - rest_length(tie, body[i], body[j], radius))
			force[i] += dir * mag
			force[j] -= dir * mag
	# The centre of mass is pinned: the mean force is taken out, so the graph rests relative to it
	# instead of being shoved off the pivot and put back every step.
	var mean_f := Vector3.ZERO
	for i in range(n):
		mean_f += force[i]
	mean_f /= float(n)
	var moved := 0.0
	for i in range(n):
		var dx: Vector3 = (force[i] - mean_f) * MOBILITY
		if dx.length() > MAX_MOVE:
			dx = dx.normalized() * MAX_MOVE
		pos[nodes[i]["id"]] = Vector3(pos[nodes[i]["id"]]) + dx
		moved = maxf(moved, dx.length())
	# Balls never overlap: push a too-close pair apart, half each.
	for _pass in range(2):
		for i in range(n):
			for j in range(i + 1, n):
				var d2: Vector3 = Vector3(pos[nodes[i]["id"]]) - Vector3(pos[nodes[j]["id"]])
				var floor_d: float = body[i] + body[j] + radius * HARD_GAP_R
				var dist2 := d2.length()
				if dist2 < floor_d:
					var dir2 := d2 / dist2 if dist2 > 1e-6 else seed_dir(seed_name, int(nodes[i]["id"]) * 31 + int(nodes[j]["id"]))
					var push := dir2 * ((floor_d - dist2) * 0.5)
					pos[nodes[i]["id"]] = Vector3(pos[nodes[i]["id"]]) + push
					pos[nodes[j]["id"]] = Vector3(pos[nodes[j]["id"]]) - push
	# Centre of mass pinned at the origin (the pivot spin must not swing the cloud).
	var com := Vector3.ZERO
	for i in range(n):
		com += Vector3(pos[nodes[i]["id"]])
	com /= float(n)
	for i in range(n):
		pos[nodes[i]["id"]] = Vector3(pos[nodes[i]["id"]]) - com
	return moved


## Run steps until the graph rests (or `steps` run out). Returns the steps taken.
static func settle(nodes: Array, pos: Dictionary, radius: float, seed_name: String,
		steps: int = SETTLE_STEPS) -> int:
	for k in range(steps):
		if step(nodes, pos, radius, seed_name) < REST_EPS:
			return k + 1
	return steps


## Body size (ball scale) from p and r: monotone in both, clamped to [BODY_FLOOR, 1].
static func body_size(p: float, r: float) -> float:
	return clampf(p * r, BODY_FLOOR, 1.0)


## How many whole steps are due after `sim_s` more sim seconds are added to the carried `acc`,
## at most `max_steps`; the unspent time is carried forward, never dropped. Returns
## [steps, acc_left]. A split time skip spends exactly what one skip does.
static func steps_due(acc: float, sim_s: float, max_steps: int) -> Array:
	acc += sim_s
	var n := mini(int(acc / STEP_S + 1e-9), max_steps)
	# n rounds up when acc / STEP_S is within 1e-9 below a whole number, leaving a residue of about
	# -1e-15: float rounding, not time owed backwards. The carry is never negative.
	return [n, maxf(acc - float(n) * STEP_S, 0.0)]


## Smallest gap between two balls' surfaces, in world units (negative = overlap). For the tests
## and the rig.
static func min_clearance(nodes: Array, pos: Dictionary, radius: float) -> float:
	var best := INF
	for i in range(nodes.size()):
		for j in range(i + 1, nodes.size()):
			var d: float = (Vector3(pos[nodes[i]["id"]]) - Vector3(pos[nodes[j]["id"]])).length()
			best = minf(best, d - (maxf(float(nodes[i]["size"]), 0.04) + maxf(float(nodes[j]["size"]), 0.04)) * radius)
	return best
