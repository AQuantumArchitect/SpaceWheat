"""Icon tutorial checks for learning, planting, and resource guidance."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FLAGS = ROOT / "Core" / "Quests" / "data" / "story_flags.json"
PROG = ROOT / "UI" / "Core" / "UIProgression.gd"
PICKER = ROOT / "UI" / "Core" / "Submenus" / "IconInjectionSubmenu.gd"
INST = ROOT / "Core" / "Instrumentation" / "QuantumInstrument.gd"
INTRO = ROOT / "Core" / "Story" / "IntroVoice.gd"
BIOMES = ROOT / "Core" / "Biomes" / "data" / "biomes.json"
COST = ROOT / "Core" / "GameMechanics" / "EconomyConstants.gd"


def src(p: Path) -> str:
    return p.read_text(encoding="utf-8")


def body(path: Path, name: str) -> str:
    parts = src(path).split("func %s(" % name)
    assert len(parts) > 1, "%s() is gone from %s" % (name, path.name)
    return parts[1].split("\nfunc ")[0].split("\nstatic func ")[0]


def test_new_voices_asks_for_one_plant_in_any_biome() -> None:
    flags = json.loads(src(FLAGS))
    quest = next(f["arc_quest"] for f in flags if f["id"] == "new_voices")
    assert quest["state_predicates"] == [
        {"type": "gate_sequence_contains", "gate": "inject_icon", "count": 1}
    ]
    hint = quest["hint"]
    assert "5🌱" in hint
    assert "Icon [5]" in hint and "empty plot" in hint and "[R]" in hint


def test_village_natives_wind_not_hammer() -> None:
    biomes = json.loads(src(BIOMES))
    items = biomes.get("biomes", biomes) if isinstance(biomes, dict) else biomes
    village = next(b for b in items if b.get("name") == "Village")
    emojis = set(village.get("emojis") or [])
    assert "💨" in emojis
    assert "🔨" not in emojis
    assert "👥" in emojis


def test_picker_orders_icons_by_biome_affinity_before_paging() -> None:
    menu = body(PICKER, "generate_submenu")
    assert menu.index("_sort_by_affinity(options, biome)") < menu.index("BaseSubmenu.paginate(")
    sort = body(PICKER, "_sort_by_affinity")
    assert "BiomeAlignmentCalculator.calculate_affinity(icon, biome)" in sort
    assert 'return BaseSubmenu.sort_by_field(options, "affinity", true)' in sort


def test_icon_r_incorporate_when_tracked_ripe_unbound() -> None:
    """w317: toast ripe Incorporate, chip Plant because unbound."""
    icon = src(ROOT / "Core" / "UI" / "IconChipResolvers.gd")
    assert "register_early" in icon
    assert "incorporate_icon" in icon


def test_trim_checks_wolf_cost_before_unbinding_the_register() -> None:
    cost = body(COST, "get_icon_removal_cost")
    assert '{"🐺": ICON_REMOVAL_WOLF_COST}' in cost
    trim = body(INST, "action_remove_icon")
    check = trim.index('preflight_action_cost("remove_icon", removal_context)')
    unbind = trim.index("_unbind_terminals_for_register(")
    assert 'if not cost_gate.get("ok", true):' in trim[check:unbind]
    assert '"error": "insufficient_resources"' in trim[check:unbind]


def test_plant_walk_routes_shortfalls_before_planting() -> None:
    walk = body(PROG, "_plant_walk_line")
    sprouts = walk.index("return _sprout_gather_line()")
    south = walk.index("if not _in_icon_submenu() and _plant_south_short():")
    guide = walk.index("planting_step(pred, q)")
    assert sprouts < south < guide
    assert "_supply_walk_line(_plant_south_current())" in walk[south:guide]
    assert "return south_walk" in walk[south:guide]
    short = body(PROG, "_plant_south_short")
    assert "CampaignRuntime.supply_trades(south).is_empty()" in short
    assert "_supply_short(south, EconomyConstants.ICON_INJECTION_SOUTH_COST)" in short


def test_unsigned_plant_offer_precedes_unsigned_discovery() -> None:
    offer = body(PROG, "_unsigned_plant_offer")
    assert "qm.get_story_offers()" in offer
    assert "_is_plant_ask(q) and _preds_still_open(q)" in offer
    banner = body(PROG, "_banner_quest")
    assert banner.index("_unsigned_plant_offer()") < banner.index("return plant") < banner.index(
        "_unsigned_discover_offer()"
    )
    objective = body(PROG, "objective_text")
    assert "var best := _banner_quest()" in objective
    assert "if _is_plant_ask(best):\n\t\treturn _plant_walk_line()" in objective


def test_inject_reuses_blank_register_at_cap() -> None:
    # w288 sitting: Village G empty at nq=6, Plant picker mute.
    qi = src(ROOT / "Core" / "Instrumentation" / "QuantumInstrument.gd")
    pair = qi.split("func action_inject_icon_pair(")[1].split("\nfunc ")[0]
    assert "_blank_register_id" in pair
    assert "relabel_axis" in pair
    blank = qi.split("func _blank_register_id(")[1].split("\nfunc ")[0]
    assert "_register_is_bound" in blank
    builder = src(ROOT / "Core" / "Environment" / "Components" / "BiomeQuantumSystemBuilder.gd")
    assert "func relabel_axis(" in builder


def test_icon_r_blank_axis_falls_through_to_plant() -> None:
    # w282 dump: Village G gathered-empty, banner Plant 🪵 vs chip Track first.
    resolvers = src(ROOT / "Core" / "UI" / "IconChipResolvers.gd")
    r = resolvers.split("static func resolve_r(")[1].split("\nstatic func ")[0]
    assert "register_bound" in r
    assert "focused_axis" in r
    assert 'str(ax.get("north", "")) == ""' in r
    assert "return {}" in r


def test_intro_voice_suppresses_plant_toast_when_short_on_sprouts() -> None:
    offer = body(INTRO, "_offer_is_plant")
    assert 'quest.get("state_predicates", [])' in offer
    assert '!= "gate_sequence_contains"' in offer
    assert 'if g == "inject_icon" or g == "plant":\n\t\t\treturn true' in offer
    toast = body(INTRO, "toast_for_offer")
    assert "if _offer_is_plant(quest) and _sprouts_are_short():\n\t\treturn {}" in toast


def test_first_millwright_lesson_seats_the_word_in_demos_for_free() -> None:
    grant = body(ROOT / "Core" / "Quests" / "QuestManager.gd", "_grant_icon_rewards")
    first_learn = grant.split("if was_new:", 1)[1].split("\n\t\telse:", 1)[0]
    assert 'if faction_name == "Millwright\'s Union"' in first_learn
    assert "seat_farm.instrument.seat_icon_in_demos(str(north), str(south))" in first_learn
    seat = body(INST, "seat_icon_in_demos")
    assert 'const HOME := "TheDemos"' in seat
    assert "_resolve_biome(HOME)" in seat
    assert '"already_seated": true' in seat
    assert "biome.expand_quantum_system(north_emoji, south_emoji)" in seat
    assert "biome.relabel_axis(" in seat
    assert "_reveal_injected_register(HOME, qid)" in seat
    assert "preflight_action_cost" not in seat
    assert "commit_action_cost" not in seat


def test_market_delivery_does_not_pay_unadvertised_born_pole() -> None:
    """Delivering Forest 🌱 on 💀🌱 minted wallet 💀 the stall never named."""
    lat = src(ROOT / "Core" / "Markets" / "MarketLattice.gd")
    syn = body(ROOT / "Core" / "Markets" / "MarketLattice.gd", "synthesize_and_exercise")
    assert "exercise_immediate(c, false)" in syn
    assert "func exercise(contract_id: int, pay_wallet: bool = true)" in lat
    complete = body(ROOT / "Core" / "Quests" / "QuestManager.gd", "complete_quest")
    assert "classical_reward" not in complete
    assert "_grant_resource_rewards" in complete
