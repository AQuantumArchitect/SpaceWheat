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
const FIELDS := ["lit", "poles", "pole", "p", "r", "theta", "phi", "ask", "news",
	"ties", "target", "kind", "text"]
const DARK_FIELDS := ["lit", "poles", "kind", "text"]


## opts (all optional):
##   lit              bool, default true when the snapshot is present
##   last_shown_p     what this surface last showed for the dominant pole's
##                    probability; absent = never shown
##   last_shown_pole  which pole that was; absent = the pole now, which cannot see a
##                    flip from north to south at the same strength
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
		"r": float(snapshot.get("r_bloch", snapshot.get("r", 0.0))),
		"theta": float(snapshot.get("theta", PI / 2.0)),
		"phi": float(snapshot.get("phi", 0.0)),
		"ask": GlyphLanguage.ask_probability(p),
		"news": _news(p_north, north, pole, opts),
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
		if not snapshot.has(k) or not GlyphLanguage._is_number(snapshot[k]):
			return false
	return true


## News is relative entropy on the north marginal (GlyphLanguage.relative_entropy
## takes north marginals), so the remembered dominant-pole probability is turned
## into a north marginal first. Never shown: D = infinity, news = 1.
static func _news(p_north_now: float, north: String, pole_now: String, opts: Dictionary) -> float:
	if not opts.has("last_shown_p") or not GlyphLanguage._is_number(opts["last_shown_p"]):
		return 1.0
	var q := clampf(float(opts["last_shown_p"]), 0.0, 1.0)
	if str(opts.get("last_shown_pole", pole_now)) != north:
		q = 1.0 - q
	return GlyphLanguage.mention_probability(GlyphLanguage.relative_entropy(p_north_now, q))


static func _ties_above_resolution(ties) -> Dictionary:
	var out := {}
	if not (ties is Dictionary):
		return out
	for partner in ties:
		var mi = ties[partner]
		if GlyphLanguage._is_number(mi) and float(mi) > RESOLUTION:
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
	if v != null and GlyphLanguage._is_number(v):
		return float(v)
	return null
