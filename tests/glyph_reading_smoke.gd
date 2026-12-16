extends "res://tests/smoke_test_base.gd"

## glyph_reading_smoke.gd — drives Core/Story/GlyphReading.gd headless.
##
## Pure inputs only (no boot). Prints `READING_CASE <json>` rows so
## tests/test_glyph_reading.py can recompute the numbers independently.

const GlyphLanguage := preload("res://Core/Story/GlyphLanguage.gd")
const GlyphReading := preload("res://Core/Story/GlyphReading.gd")

const POLES := ["👥", "🍞"]
const NUMERIC := ["p", "r", "theta", "phi", "ask", "news", "target"]


func _snap(p0: float, r := 0.8, theta := 1.0, phi := 0.5) -> Dictionary:
	return {"p0": p0, "p1": 1.0 - p0, "r_xy": 0.1, "r_bloch": r, "phi": phi, "theta": theta, "purity": 0.9}


func _case(name: String, inputs: Dictionary, out: Dictionary) -> Dictionary:
	print("READING_CASE " + JSON.stringify({"name": name, "in": inputs, "out": out}))
	return out


func _init() -> void:
	print("\n=== Glyph reading smoke ===")

	# --- dark: no snapshot, or lit=false. Unmeasured is dark, never zero. ---
	var d1 := _case("dark_empty", {}, GlyphReading.of({}, POLES))
	var d2 := _case("dark_flag", {"p0": 0.7}, GlyphReading.of(_snap(0.7), POLES, {"lit": false}))
	var d3 := _case("dark_no_numbers", {}, GlyphReading.of({"p0": "x"}, POLES))
	for d in [d1, d2, d3]:
		_check(d["lit"] == false and d["kind"] == "dark", "dark record: lit false, kind dark")
		_check(d.keys().size() == GlyphReading.DARK_FIELDS.size(), "dark record carries only lit, poles, kind, text")
		for k in NUMERIC:
			_check(not d.has(k), "dark record has no %s" % k)
		_check(d["text"] == GlyphLanguage.dark("👥🍞"), "dark text is the pole pair with ?")
		_check(d["text"] == "👥🍞?", "dark text spelled out")
		_check(d["poles"] == POLES, "dark keeps the poles")
	# dark wins over forecast, and over a target and ties
	var dd := GlyphReading.of({}, POLES, {"forecast": true, "target": {"👥": 0.9}, "ties": {"x": 1.0}})
	_check(dd["kind"] == "dark" and not dd.has("ties") and not dd.has("target"), "one dark makes it dark")

	# --- pole and p ---
	var a := _case("north_wins", {"p0": 0.76}, GlyphReading.of(_snap(0.76), POLES))
	_check(a["pole"] == "👥" and is_equal_approx(a["p"], 0.76), "north wins at .76")
	var b := _case("south_wins", {"p0": 0.24}, GlyphReading.of(_snap(0.24), POLES))
	_check(b["pole"] == "🍞" and is_equal_approx(b["p"], 0.76), "south wins at .24 and p is its probability")
	var t := _case("tie", {"p0": 0.5, "p1": 0.5}, GlyphReading.of({"p0": 0.5, "p1": 0.5}, POLES))
	_check(t["pole"] == "👥" and is_equal_approx(t["p"], 0.5), "p0 == p1: ties go north")
	_check(a["lit"] == true and a["poles"] == POLES, "lit record carries lit and poles")
	_check(is_equal_approx(a["r"], 0.8) and is_equal_approx(a["theta"], 1.0) and is_equal_approx(a["phi"], 0.5), "r, theta, phi come from the snapshot")
	var fb := GlyphReading.of({"p0": 0.6, "p1": 0.4, "r": 0.33}, POLES)
	_check(is_equal_approx(fb["r"], 0.33), "r falls back to the snapshot's r")
	_check(a["kind"] == "measured", "default kind is measured")

	# --- ask is binary entropy ---
	var h5 := _case("ask_half", {"p0": 0.5}, GlyphReading.of(_snap(0.5), POLES))
	_check(is_equal_approx(h5["ask"], 1.0), "ask(.5) = 1 bit")
	_check(GlyphReading.of(_snap(1.0), POLES)["ask"] == 0.0, "ask(1) = 0")
	_check(GlyphReading.of(_snap(0.0), POLES)["ask"] == 0.0, "ask(0) = 0 (south settled)")
	_check(is_equal_approx(a["ask"], GlyphLanguage.ask_probability(0.76)), "ask is GlyphLanguage.ask_probability(p)")

	# --- news ---
	_check(a["news"] == 1.0, "never shown: everything is news")
	var same := _case("news_same", {"p0": 0.76, "last": 0.76}, GlyphReading.of(_snap(0.76), POLES, {"last_shown_p0": 0.76}))
	_check(same["news"] < 1e-9, "unchanged reading: news ~ 0")
	var flip := _case("news_flip", {"p0": 0.1, "last_p0": 0.9}, GlyphReading.of(_snap(0.1), POLES, {"last_shown_p0": 0.9}))
	var wobble := _case("news_wobble", {"p0": 0.6, "last_p0": 0.5}, GlyphReading.of(_snap(0.6), POLES, {"last_shown_p0": 0.5}))
	_check(flip["news"] > wobble["news"], "a certainty breaking (.9 to .1) is bigger news than a wobble (.5 to .6)")
	_check(is_equal_approx(wobble["news"], GlyphLanguage.mention_probability(GlyphLanguage.relative_entropy(0.6, 0.5))), "news is mention_probability of relative_entropy(p0 now, last_shown_p0)")
	var pole_flip := _case("news_pole_flip", {"p0": 0.1, "last_p0": 0.9}, GlyphReading.of(_snap(0.1), POLES, {"last_shown_p0": 0.9}))
	_check(pole_flip["pole"] == "🍞" and pole_flip["news"] > 0.8, ".9 north then .9 south: news near 1")
	_check(is_equal_approx(a["p0"], 0.76) and is_equal_approx(b["p0"], 0.24), "p0 is the north marginal")
	_check(GlyphReading.of(_snap(0.24), POLES, {"last_shown_p0": 0.24})["news"] < 1e-9, "south dominant, unchanged: no news")

	# --- forecast propagation ---
	var f := _case("forecast", {"p0": 0.4, "forecast": true}, GlyphReading.of(_snap(0.4), POLES, {"forecast": true}))
	_check(f["kind"] == "forecast", "forecast input makes a forecast")
	_check(GlyphReading.of(_snap(0.4), POLES, {"forecast": false})["kind"] == "measured", "forecast false stays measured")
	_check(f["text"] == "[.6~]🍞", "forecast text carries ~ inside the brackets")

	# --- target ---
	var tg := _case("target", {"p0": 0.76}, GlyphReading.of(_snap(0.76), POLES, {"target": {"👥": 0.5, "🍞": 0.5}}))
	_check(is_equal_approx(tg["target"], 0.5), "target is the forecast probability for pole")
	_check(not a.has("target"), "no target given: field absent")
	_check(not GlyphReading.of(_snap(0.76), POLES, {"target": {"🔥": 0.5}}).has("target"), "target without pole: field absent")
	_check(is_equal_approx(GlyphReading.of(_snap(0.76), POLES, {"target": {"🍞": 0.2}}).get("target", -1.0), -1.0), "target for the other pole is not used")

	# --- ties filtered at epsilon = 0.01 ---
	var ties := _case("ties", {}, GlyphReading.of(_snap(0.76), POLES, {"ties": {"q1": 0.5, "q2": 0.01, "q3": 0.0, "q4": 0.0101, "q5": 1.0}}))
	_check(ties["ties"].keys().size() == 3 and ties["ties"].has("q1") and ties["ties"].has("q4") and ties["ties"].has("q5"), "ties above 0.01 kept")
	_check(not ties["ties"].has("q2") and not ties["ties"].has("q3"), "ties at or below 0.01 dropped")
	_check(ties["ties"]["q1"] == 0.5, "kept ties unchanged")
	_check(a["ties"] == {}, "no ties given: empty dict")

	# --- text forms match GlyphLanguage exactly ---
	_check(a["text"] == GlyphLanguage.population("👥", 0.76), "measured text is GlyphLanguage.population")
	_check(a["text"] == "[.76]👥", "measured text spelled out")
	_check(b["text"] == GlyphLanguage.population("🍞", 0.76), "south text")
	_check(f["text"] == GlyphLanguage.population("🍞", 0.6).replace("]", "~]"), "forecast text is population with ~ before the bracket")
	_check(GlyphReading.of(_snap(1.0), POLES)["text"] == "[1]👥", "settled text")

	# --- fixed key sets ---
	for k in a.keys():
		_check(k in GlyphReading.FIELDS, "field %s is declared in FIELDS" % k)

	# --- a block: up to three registers read together (doc section 12) ---
	var regs := [["🌾", "🍄"], ["🐺", "🦌"], ["☀", "🌙"]]
	var joint := [0.1, 0.2, 0.02, 0.04, 0.41, 0.06, 0.09, 0.08]
	var bl := GlyphReading.block(regs, joint)
	print("READING_BLOCK " + JSON.stringify({"name": "three", "joint": joint, "out": bl}))
	_check(bl.size() == 8, "three registers: eight corners")
	_check(bl[0]["index"] == 4 and bl[0]["corner"] == ["🍄", "🐺", "☀"], "most probable first; corner 4 is (south, north, north)")
	_check(bl[0]["text"] == "[.41]|🍄🐺☀⟩", "a corner reads number first, then the ket")
	for i in range(bl.size() - 1):
		_check(bl[i]["p"] >= bl[i + 1]["p"], "sorted by p descending")
	_check(bl[0]["kind"] == "measured" and bl[0]["lit"] == true, "a measured block is measured")
	for c in bl:
		for k in c.keys():
			_check(k in GlyphReading.BLOCK_FIELDS, "block field %s is declared" % k)
	var lim := GlyphReading.block(regs, joint, {"limit": 3})
	_check(lim.size() == 3 and lim[0]["index"] == 4, "limit keeps the top corners")
	_check(GlyphReading.block(regs, joint, {"limit": 99}).size() == 8, "never more than eight")
	var fcb := GlyphReading.block(regs, joint, {"forecast": true})
	_check(fcb[0]["kind"] == "forecast" and fcb[0]["text"] == "[.41~]|🍄🐺☀⟩", "a forecast writes ~ inside the brackets")
	var two := GlyphReading.block([["👥", "🍞"], ["⚙", "💨"]], [0.5, 0.0, 0.25, 0.25])
	print("READING_BLOCK " + JSON.stringify({"name": "two", "joint": [0.5, 0.0, 0.25, 0.25], "out": two}))
	_check(two.size() == 4 and two[3]["text"] == "[0]|👥💨⟩", "two registers: a degenerate cube of four corners; an exact zero is [0], measured")
	var one := GlyphReading.block([["👥", "🍞"]], [0.76, 0.24])
	_check(one.size() == 2 and one[0]["text"] == "[.76]|👥⟩" and one[1]["text"] == "[.24]|🍞⟩", "one register: two corners")
	var dk := GlyphReading.block([{"poles": ["👥", "🍞"]}, {"poles": ["🌾", "🐑"], "lit": false}], joint.slice(0, 4))
	print("READING_BLOCK " + JSON.stringify({"name": "dark_one", "joint": [], "out": dk}))
	_check(dk.size() == 1 and dk[0]["kind"] == "dark" and dk[0]["lit"] == false, "one dark register makes the block dark: one record")
	_check(dk[0]["text"] == "👥🍞? 🌾🐑?", "dark text: each register's pole pair with ?, joined")
	_check(not dk[0].has("p") and not dk[0].has("index"), "the dark block carries no number")
	var dj := GlyphReading.block(regs, [])
	_check(dj.size() == 1 and dj[0]["kind"] == "dark" and not dj[0].has("p"), "no joint (diagonal unavailable): dark, never zeros")
	_check(GlyphReading.block(regs, [0.5, 0.5])[0]["kind"] == "dark", "a joint of the wrong size is dark")
	_check(GlyphReading.block(regs, [0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1, "x"])[0]["kind"] == "dark", "a joint with a non-number is dark")
	_check(GlyphReading.block([], [])[0]["kind"] == "dark", "no registers: dark")
	_check(GlyphReading.block([["a", "b"], ["c", "d"], ["e", "f"], ["g", "h"]], range(16))[0]["kind"] == "dark", "four registers is not a block")

	_finish("Glyph reading smoke")
