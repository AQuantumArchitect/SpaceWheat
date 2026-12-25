class_name SpineRecipe
extends RefCounted

## Compile a walk from quest/flag fields. The answer is a function of
## auto_accept / auto_claim, state_predicates, reward pair, and PredicateGloss
## targets — not of a second authored `walk:` table and not of hint prose.
##
## Hive `🍄/🧪/hive/spine_recipe.py` is the same compiler for dump/pytest.

const PredicateGloss = preload("res://Core/Quests/PredicateGloss.gd")
const ToolConfig = preload("res://Core/GameState/ToolConfig.gd")


const UNSIGNED_KEYS := [MenuRegistry.STEP_NEXT_KEY, "R", "G"]   # a branch offer: page, row, Accept
const ARC_KEYS := [MenuRegistry.STEP_NEXT_KEY, "G"]             # a held charge is read there
const FLAGS_PATH := "res://Core/Quests/data/story_flags.json"
const MARKET_KEYS := [MenuRegistry.STEP_NEXT_KEY, "R", "G"]
const PLOT_KEYS := ["G", "H", "J", "K", "L", ";"]
const STRICT_IDS := [
	"arc_handover", "village_stirs", "new_voices", "woodlot_door",
	"woodlot_wakes", "lumber_flows", "spring_door", "mill_wakes",
	"timber_rhythm",
]


## Hat and verb keys are ToolConfig's, asked by verb name ("the hat that carries
## Gather", "the key Gather sits on"): no hat and no key is spelled here. Menu keys
## (UNSIGNED_KEYS, MARKET_KEYS) are not hats.
static func hat_of(action: String) -> String:
	return ToolConfig.hat_key(ToolConfig.hat_for_action(action))


static func key_of(action: String) -> String:
	return str(ToolConfig.verb_slot(action).get("key", ""))


static func farm_keys() -> PackedStringArray:
	var keys: PackedStringArray = []
	_append(keys, hat_of("pop"))
	for action in ["pop", "measure", "play_forward"]:
		_append(keys, key_of(action))
	return keys


static func discover_keys() -> PackedStringArray:
	return PackedStringArray([hat_of("chart"), key_of("chart")])


static func taught_pair(quest: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	for k in ["reward_north", "reward_south", "reward_icon_north", "reward_icon_south"]:
		var g := str(quest.get(k, "")).strip_edges()
		if g != "" and g not in out:
			out.append(g)
	return out


static func is_delivery(quest: Dictionary) -> bool:
	if str(quest.get("resource", "")).strip_edges() != "" and int(quest.get("quantity", 0)) > 0:
		return true
	var t = quest.get("type")
	if t is String:
		var s := str(t).to_upper()
		return s == "DELIVERY" or s == "DELIVER"
	return int(t) == QuestTypes.Type.DELIVERY and str(quest.get("resource", "")) != ""


static func _is_story_charge(quest: Dictionary) -> bool:
	if int(quest.get("market_offer_id", -1)) >= 0:
		return false
	var cat := str(quest.get("category", ""))
	return cat == "TUTORIAL" or cat == "ARC" or str(quest.get("source", "")) == Quest.SOURCE_STORY


## A beat that is one branch of a choice waits for the player's Accept.
static func _is_branch_beat(flag_id: String) -> bool:
	if flag_id == "":
		return false
	var flags = JSON.parse_string(FileAccess.get_file_as_string(FLAGS_PATH))
	if flags is Array:
		for f in flags:
			if f is Dictionary and str(f.get("id", "")) == flag_id:
				return str(f.get("branch_group", "")) != ""
	return false


static func auto_accept_of(quest: Dictionary) -> bool:
	if quest.get("auto_accept") is bool:
		return bool(quest.get("auto_accept"))
	if is_delivery(quest):
		return false
	return _is_story_charge(quest) and not _is_branch_beat(str(quest.get("source_flag", "")))


static func auto_claim_of(quest: Dictionary) -> bool:
	if quest.get("auto_claim") is bool:
		return bool(quest.get("auto_claim"))
	if is_delivery(quest):
		return false
	var preds = quest.get("state_predicates", [])
	return _is_story_charge(quest) and preds is Array and not preds.is_empty()


static func kind(quest: Dictionary) -> String:
	if is_delivery(quest):
		return "delivery"
	var preds: Array = quest.get("state_predicates", []) if quest.get("state_predicates") is Array else []
	if preds.is_empty():
		return "handshake"
	var types: PackedStringArray = []
	for p in preds:
		if p is Dictionary:
			var t := str(p.get("type", ""))
			if t != "" and t not in types:
				types.append(t)
	if types.size() == 1:
		return _kind_for_pred(preds[0])
	var kinds: PackedStringArray = []
	for p in preds:
		if p is Dictionary:
			var k := _kind_for_pred(p)
			if k not in kinds:
				kinds.append(k)
	return "mixed" if kinds.size() > 1 else (kinds[0] if kinds.size() == 1 else "handshake")


static func _kind_for_pred(pred: Dictionary) -> String:
	var t := str(pred.get("type", ""))
	match t:
		"standing_gte":
			return "standing"
		"atom_in_biome", "atom_count_gte":
			return "plant"
		"biome_evolving":
			var b := str(pred.get("biome", ""))
			return "discover" if b != "" and b not in charted_at_boot() else "travel"
		"active_biome_is":
			return "travel"
		"biome_explored":
			return "gate"
		"icon_incorporated":
			return "berry"
		"home_biome_has_emoji":
			return "plant"
		"gate_sequence_contains", "gate_order", "lesson_receipt":
			return "gate"
		"berry_consumed_count_gte", "berry_total_phase_gte":
			return "berry"
		"biome_state_gte", "biome_attractor_emoji_gte", "coherence_at_least":
			return "steer"
		"story_flag_set", "story_flag_any":
			return "parent"
	return t if t != "" else "unknown"


## The places a fresh run holds charted: the root of the world tree, alone
## (WorldTree.from_campaign charts only the row with no parent). Every other
## place, free or not, is charted by the player from the graph above it.
static func charted_at_boot() -> Array:
	var out: Array = []
	for row in CampaignRuntime.tree_rows():
		if row is Dictionary and str(row.get("parent", "")) == "":
			out.append(str(row.get("name", "")))
	return out


static func work_keys(quest: Dictionary, ctx: Dictionary = {}) -> PackedStringArray:
	var keys: PackedStringArray = []
	var charted: Array = ctx.get("charted", charted_at_boot())
	if is_delivery(quest) or kind(quest) == "standing":
		_append_all(keys, MARKET_KEYS)
		_append_all(keys, farm_keys())
		_append_all(keys, PLOT_KEYS)
	if not is_delivery(quest):
		_append_all(keys, ARC_KEYS if auto_accept_of(quest) else UNSIGNED_KEYS)
	var preds: Array = quest.get("state_predicates", []) if quest.get("state_predicates") is Array else []
	for p in preds:
		if not (p is Dictionary):
			continue
		_append_pred_keys(keys, p, charted)
	if keys.is_empty() and kind(quest) == "handshake":
		_append_all(keys, UNSIGNED_KEYS)
	return keys


static func _append_pred_keys(keys: PackedStringArray, pred: Dictionary, charted: Array) -> void:
	var t := str(pred.get("type", ""))
	if t == "biome_evolving":
		var b := str(pred.get("biome", ""))
		if b != "" and b not in charted:
			_append_all(keys, discover_keys())
			_append_all(keys, farm_keys())
			return
	var tgt := PredicateGloss.target(pred)
	var k := str(tgt.get("key", ""))
	if k != "":
		_append(keys, k)
	match t:
		"gate_sequence_contains", "lesson_receipt":
			var g := str(pred.get("gate", "")).to_lower()
			var rec := str(pred.get("receipt", ""))
			if g == "attend" or g == "batch_attend":
				_append(keys, key_of("attend"))
			elif g == "measure" or g == "bell_collapse" or rec == "superpose_warmth":
				_append(keys, key_of("measure"))
				_append(keys, key_of("pop"))
			elif g == "pop" or rec == "superpose_warmth":
				_append(keys, key_of("pop"))
			elif g == "hadamard":
				_append(keys, key_of("hadamard"))
			elif g == "inject_icon":
				_append(keys, key_of("inject_icon"))
			elif g == "reap":
				_append(keys, hat_of("reap"))
			_append_all(keys, farm_keys() if g in ["attend", "measure", "pop", "reap", "batch_attend", "bell_collapse"] else PackedStringArray())
		"atom_in_biome", "atom_count_gte":
			_append(keys, hat_of("inject_icon"))
			_append(keys, key_of("inject_icon"))
		"standing_gte":
			_append_all(keys, MARKET_KEYS)
		"berry_consumed_count_gte", "berry_total_phase_gte":
			_append(keys, hat_of("incorporate_icon"))
			_append(keys, key_of("toggle_berry_track"))
			_append(keys, key_of("incorporate_icon"))
		"active_biome_is", "biome_explored", "biome_state_gte", "biome_attractor_emoji_gte", "biome_evolving":
			_append_all(keys, farm_keys())


static func _append(keys: PackedStringArray, k: String) -> void:
	var u := k.to_upper()
	if u != "" and u not in keys:
		keys.append(u)


static func _append_all(keys: PackedStringArray, more: PackedStringArray) -> void:
	for k in more:
		_append(keys, str(k))


static func allowed_keys(quest: Dictionary, ctx: Dictionary = {}) -> PackedStringArray:
	return work_keys(quest, ctx)


static func compile_quest(quest: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	return {
		"kind": kind(quest),
		"auto_accept": auto_accept_of(quest),
		"auto_claim": auto_claim_of(quest),
		"pair": taught_pair(quest),
		"keys": allowed_keys(quest, ctx),
		"predicates": quest.get("state_predicates", []),
	}
