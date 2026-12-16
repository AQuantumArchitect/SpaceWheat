extends RefCounted

## GlyphReading — the one per-register record every screen projects.
##
## Pure and static like GlyphLanguage.gd (docs/GLYPH_LANGUAGE.md): no state, no
## random draws, no node access. It takes plain values (a snapshot dict, a pole
## pair, a few options), so it is testable without a boot, and it never measures
## or changes a quantum state. All the maths is GlyphLanguage's; this module only
## decides which of its functions a reading feeds and what the record is called.
##
## The snapshot is what QuantumVizCache.get_snapshot(qubit) returns:
##   p0, p1, r_xy, r_bloch, phi, theta, purity     (or {} when the cache is empty)
##
## A record is one of two shapes.
##
## Dark (doc §3 dark, §6 `?`): nothing measures this register, so it carries no
## number at all. Unmeasured is dark, never zero.
##   lit    false
##   poles  [north, south]
##   kind   "dark"
##   text   the pole pair with `?`, GlyphLanguage.dark (`🔥❄?`)
##
## Lit:
##   lit      true
##   poles    [north, south]                                       §2 glyphs are poles
##   pole     the pole with the larger probability; a tie goes north   §3 ket
##   p0       the north marginal, so a surface can store what it showed
##   p        that pole's probability                                  §3 population `[.76]👥`
##   r        Bloch length, snapshot r_bloch (r as a fallback)         §3 Bloch vector
##   theta    Bloch polar angle                                        §3 Bloch vector
##   phi      Bloch phase                                              §3 Bloch vector
##   ask      GlyphLanguage.ask_probability(p), bits                   §3 bra, §8 asks
##   news     1 - e^(-D), D = relative entropy of the reading now from  §8 what comes up
##            what this surface last showed; 1 when it never showed one
##   ties     {partner_id: mutual information in bits}, only above the  §8 what is tied
##            language's resolution (0.01); absent partners are not tied
##   target   forecast probability of `pole` from the biome attractor;  §6 `x~`
##            present only when opts.target holds `pole`
##   kind     "measured" or "forecast" (opts.forecast)                  §6
##   text     GlyphLanguage.population(pole, p); a forecast writes the  §6, §9 `[.4~]`
##            tilde inside the brackets
##
## §6: one forecast input makes the result a forecast and one dark input makes it
## dark. A record is built from one snapshot, so the inputs are: no snapshot or
## lit=false (dark wins), else opts.forecast (forecast), else measured.

const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")

const KIND_MEASURED := "measured"
const KIND_FORECAST := "forecast"
const KIND_DARK := "dark"

## The language's resolution, doc §6 (GlyphLanguage.fmt_number rounds to it).
const RESOLUTION := 0.01

## Every field a lit record can carry, and the three a dark one keeps.
const FIELDS := ["lit", "poles", "pole", "p", "p0", "r", "theta", "phi", "ask", "news",
	"ties", "target", "kind", "text"]
const DARK_FIELDS := ["lit", "poles", "kind", "text"]

## A block (up to three registers read together, a cube; doc §12) is read as up to
## eight corner records. A lit corner carries these; the dark block is ONE record
## with the first four and no number.
const BLOCK_FIELDS := ["lit", "corner", "index", "p", "kind", "text"]
const BLOCK_DARK_FIELDS := ["lit", "corner", "poles", "kind", "text"]
const BLOCK_MAX_QUBITS := 3
const BLOCK_MAX_CORNERS := 8


## opts (all optional):
##   lit              bool, default true when the snapshot is present
##   last_shown_p0    the north marginal this surface last showed; absent = never
##                    shown (news = 1)
##   ties             {partner_id: mutual information in bits}
##   target           {emoji: forecast probability} from the biome attractor
##   forecast         bool: the snapshot is itself a lookahead forecast
static func of(snapshot: Dictionary, poles: Array, opts: Dictionary = {}) -> Dictionary:
	var north := str(poles[0]) if poles.size() > 0 else ""
	var south := str(poles[1]) if poles.size() > 1 else ""
	var lit: bool = bool(opts.get("lit", not snapshot.is_empty()))
	if not lit or not _has_probabilities(snapshot):
		return _dark(north, south)

	var p0 := float(snapshot.get("p0"))
	var p1 := float(snapshot.get("p1"))
	var mass := p0 + p1
	var p_north := clampf(p0 / mass, 0.0, 1.0) if mass > 1e-9 else 0.5
	var north_wins := p_north >= 1.0 - p_north
	var pole := north if north_wins else south
	var p := p_north if north_wins else 1.0 - p_north
	var forecast: bool = bool(opts.get("forecast", false))

	var rec := {
		"lit": true,
		"poles": [north, south],
		"pole": pole,
		"p": p,
		"p0": p_north,
		"r": float(snapshot.get("r_bloch", snapshot.get("r", 0.0))),
		"theta": float(snapshot.get("theta", PI / 2.0)),
		"phi": float(snapshot.get("phi", 0.0)),
		"ask": GlyphLanguage.ask_probability(p),
		"news": _news(p_north, opts),
		"ties": _ties_above_resolution(opts.get("ties", {})),
		"kind": KIND_FORECAST if forecast else KIND_MEASURED,
	}
	var target = opts.get("target", null)
	if target is Dictionary:
		var t = _target_for(target, pole)
		if t != null:
			rec["target"] = t
	var text := GlyphLanguage.population(pole, p)
	if forecast:
		# §9 writes a forecast inside the brackets: `[.4~]⚙`. GlyphLanguage has no
		# forecast helper, so the mark is composed here, not added there.
		text = text.replace("]", "~]")
	rec["text"] = text
	return rec


static func _dark(north: String, south: String) -> Dictionary:
	return {
		"lit": false,
		"poles": [north, south],
		"kind": KIND_DARK,
		"text": GlyphLanguage.dark(north + south),
	}


static func _has_probabilities(snapshot: Dictionary) -> bool:
	for k in ["p0", "p1"]:
		if not snapshot.has(k) or not _is_number(snapshot[k]):
			return false
	return true


## News is relative entropy on the north marginal (what GlyphLanguage.relative_entropy
## takes), against the north marginal this surface last showed. Never shown:
## D = infinity, news = 1.
static func _news(p0_now: float, opts: Dictionary) -> float:
	if not opts.has("last_shown_p0") or not _is_number(opts["last_shown_p0"]):
		return 1.0
	var q := clampf(float(opts["last_shown_p0"]), 0.0, 1.0)
	return GlyphLanguage.mention_probability(GlyphLanguage.relative_entropy(p0_now, q))


static func _is_number(v) -> bool:
	if not (v is float or v is int):
		return false
	var f := float(v)
	return not (is_nan(f) or is_inf(f))


static func _ties_above_resolution(ties) -> Dictionary:
	var out := {}
	if not (ties is Dictionary):
		return out
	for partner in ties:
		var mi = ties[partner]
		if _is_number(mi) and float(mi) > RESOLUTION:
			out[partner] = mi
	return out


static func _target_for(target: Dictionary, pole: String):
	var v = target.get(pole, null)
	if v == null:
		var want := GlyphLanguage.canonical(pole)
		for k in target:
			if GlyphLanguage.canonical(str(k)) == want:
				v = target[k]
				break
	if v != null and _is_number(v):
		return float(v)
	return null


## The corners of a block: up to eight records, most probable first (§12).
##   registers  1 to 3 registers, in block order (the order the joint was summed in).
##              Each is a pole pair [north, south], or {poles: [north, south],
##              lit: bool}; a register that nothing measures is lit = false.
##   joint      2^k joint populations in QuantumComputer.get_block_populations
##              order: the first register is the most significant bit, and bit 0
##              is the north pole. An empty array means the diagonal is
##              unavailable.
##   opts       forecast: bool, the joint is a lookahead forecast (written `[.41~]`)
##              limit: how many corners to return, at most 8 (default 8)
##
## §6: one dark input makes the result dark. If any register is unlit, the joint is
## missing, or any number is not a number, the answer is ONE record, kind "dark",
## with no number: every register's pole pair with `?`, joined (`👥🍞? 🌾🐑?`).
## Otherwise a forecast joint makes every corner a forecast.
##
## A corner population is `[.41]|🌾🐺☀⟩`: the number first, as in `[.76]🌾`.
static func block(registers: Array, joint: Array, opts: Dictionary = {}) -> Array:
	var pairs: Array = []
	var all_lit := true
	for r in registers:
		var poles: Array = []
		if r is Dictionary:
			poles = r.get("poles", [])
			if not bool(r.get("lit", true)):
				all_lit = false
		elif r is Array:
			poles = r
		var north := str(poles[0]) if poles.size() > 0 else ""
		var south := str(poles[1]) if poles.size() > 1 else ""
		pairs.append([north, south])
	var k := pairs.size()
	var ok := all_lit and k >= 1 and k <= BLOCK_MAX_QUBITS and joint.size() == (1 << k)
	if ok:
		for v in joint:
			if not _is_number(v):
				ok = false
				break
	if not ok:
		var darks: PackedStringArray = []
		for pr in pairs:
			darks.append(GlyphLanguage.dark(str(pr[0]) + str(pr[1])))
		return [{
			"lit": false,
			"corner": [],
			"poles": pairs,
			"kind": KIND_DARK,
			"text": " ".join(darks),
		}]
	var forecast: bool = bool(opts.get("forecast", false))
	var rows: Array = []
	for i in range(joint.size()):
		var corner: Array = []
		for j in range(k):
			# register j's bit: the first register is the most significant
			var bit := (i >> (k - 1 - j)) & 1
			corner.append(pairs[j][bit])
		var p := clampf(float(joint[i]), 0.0, 1.0)
		rows.append({
			"lit": true,
			"corner": corner,
			"index": i,
			"p": p,
			"kind": KIND_FORECAST if forecast else KIND_MEASURED,
			"text": GlyphLanguage.corner_population(corner, p, forecast),
		})
	rows.sort_custom(func(a, b) -> bool:
		if a["p"] != b["p"]:
			return a["p"] > b["p"]
		return a["index"] < b["index"]
	)
	var limit := clampi(int(opts.get("limit", BLOCK_MAX_CORNERS)), 1, BLOCK_MAX_CORNERS)
	return rows.slice(0, limit)
