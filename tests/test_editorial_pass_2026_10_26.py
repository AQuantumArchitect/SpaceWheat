"""Editorial pass 2026-10-26: what the player reads is written for the player.

  * lessons have titles; the banner names a lesson by its title, not its body
  * math_note (designer notes) is not rendered on the Arc card or inspect
  * the travel line and Demos prose use spaced biome names
  * offers describe the gate they are checked by (no stale numbers)
  * spiral_breaks requires the strike it preaches (strike_known gate)
  * Mass Attend ignores marks left in another country
  * the Guide's focus test is false before any plot was picked
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "campaign"))
import spec as campaign_spec  # noqa: E402

HK = campaign_spec.hat_keys()


def src(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _demos():
    raw = campaign_spec.load()
    return campaign_spec.resolve(raw["campaigns"], raw["params"])[0]


def _beats():
    out = {}
    for a in _demos()["acts"]:
        for ch in a["chapters"]:
            for b in ch.get("beats", []):
                out[b["id"]] = b
    return out


def test_lessons_have_titles_and_the_banner_uses_them():
    steps = json.loads(src("Core/Quests/data/tutorial_arc.json"))["steps"]
    for s in steps:
        assert str(s.get("display_name", "")).strip(), s["tutorial_teaches"]
        assert len(s["display_name"]) <= 24
    titles = [s["display_name"] for s in steps]
    assert "First Harvest" not in titles, "collides with the Act-0 beat"
    guide = src("Core/Campaign/Guide.gd").split("static func _title(")[1].split("\nstatic func ")[0]
    assert "IntroVoice.quest_title(q)" in guide
    assert 'split(" — ")' not in guide


def test_designer_notes_are_not_player_text():
    intro = src("Core/Story/IntroVoice.gd")
    assert '"physics": str(quest.get("math_note"' not in intro
    board = src("UI/Overlays/QuestBoard.gd").split("func _held_inspect_text(")[1].split("\nfunc ")[0]
    assert "math_note" not in board
    # The Arc inspect too (overnight wave 4: a lost-lamb read the Spiral Breaks
    # gate formula, code paths and all, in the Arc's inspect panel).
    arc = src("UI/Overlays/ControlsOverlay.gd").split("func _arc_inspect_text(")[1].split("\nfunc ")[0]
    assert 'get("math_note"' not in arc


def test_no_code_names_in_demos_prose_or_travel_line():
    code = re.compile(r"StarterForest|FreshwaterSpring|BloodLedger|TheDemos")
    for b in _beats().values():
        assert not code.search(b.get("beat", "")), b["id"]
        o = b.get("offer") or {}
        assert not code.search(o.get("body", "") + o.get("hint", "")), b["id"]
    guide = src("Core/Campaign/Guide.gd")
    assert "static func biome_label(" in guide
    assert '["to " + biome_label(biome), tree.rail_key(node_id)]' in guide


def test_offers_do_not_quote_stale_standing_numbers():
    b = _beats()
    for bid in ("woodlot_contact", "spring_contact", "village_stirs"):
        assert not re.search(r"\b0\.\d+", b[bid]["offer"]["body"]), bid
    # Read raw: the body must say the parameter, not the number it resolves to.
    raw = {x["id"]: x for _c, _a, _ch, x in campaign_spec.iter_beats(campaign_spec.load(), resolved=False)}
    assert "{$hub.enclave_signature}" in raw["edge_of_the_enclave"]["offer"]["body"]
    assert "gap" not in b["pond_depths"]["offer"]["body"]
    assert "8%" not in b["mill_wakes"]["offer"]["body"]
    assert b["mill_master"].get("offer"), "a bar with no ask"


def test_spiral_breaks_requires_the_strike_it_teaches():
    b = _beats()["spiral_breaks"]
    kinds = {(o["type"], o.get("gate")) for o in b["objective"]}
    assert ("gate_sequence_contains", "strike_known") in kinds
    probe = src("Core/Actions/ProbeActions.gd").split("static func action_measure(")[1].split("\nstatic func ")[0]
    assert '"known": known' in probe
    inst = src("Core/Instrumentation/QuantumInstrument.gd")
    assert '_notify_quest_projection("strike_known"' in inst
    guide = src("Core/Campaign/Guide.gd")
    assert 'if gate == "strike_known":' in guide and "static func _strike_known(" in guide



def test_spiral_breaks_hint_spells_the_strike_route():
    """#102: the strike is an Ace verb on the farm, not an Icon verb. The
    hint walks Esc → the Captain, [E] Up to the Demos (the root, the place that holds
    the Forest and the Village) → the Ace → [R]. The Demos is no longer on a key: it is
    the parent, and Up is the way to it."""
    hint = _beats()["spiral_breaks"]["offer"]["hint"]
    strike = hint.split("Then", 1)[0]
    assert "Icon [%s]" % HK["icon"] not in strike
    for step in ("Esc", "Captain [%s] then [E] Up to the Demos" % HK["captain"],
                 "Ace [%s]" % HK["ace"], "[R]: strike"):
        assert step in strike, step
    tres = src("Scenarios/demos_normal.tres")
    assert 'unlocked_biomes = Array[String]([])' in tres, "the scenario names no charted places; the tree's boot rows do"


def test_strike_known_is_the_glow_check():
    """#102: strike_known is the glow's own test (#115): ICON tier of the player's
    vocabulary, which is what ProbeActions.word_known wraps."""
    probe = src("Core/Actions/ProbeActions.gd")
    assert "known = known_tier == TIER_ICON" in probe
    assert "static func word_known(" in probe and "== TIER_ICON" in probe.split("static func word_known(")[1]
    assert "static func _strike_known(" in src("Core/Campaign/Guide.gd")


def test_mass_attend_ignores_marks_from_another_country():
    qii = src("UI/Core/QuantumInstrumentInput.gd").split("func batch_positions(")[1].split("\nfunc ")[0]
    assert "_selection_here()" in qii
    sel = src("UI/Core/QuantumInstrumentInput.gd").split("func _selection_here(")[1].split("\nfunc ")[0]
    assert ".filter(" in sel and "== here" in sel
    guide = src("Core/Campaign/Guide.gd")
    assert "_any_mark_here(inst.checked_plots)" in guide.split("static func _survey(")[1].split("\nstatic func ")[0]


def test_guide_focus_is_false_before_any_pick():
    live = src("Core/Campaign/Guide.gd").split("static func _live_col(")[1].split("\nstatic func ")[0]
    assert "last_selected_position" in live and "current_biome" in live


def test_no_player_text_says_shift_f_reaps():
    for rel in ("Core/Quests/PredicateGloss.gd", "Core/Actions/ProbeActions.gd",
                "UI/Overlays/ControlsOverlay.gd", "docs/HOW_TO_PLAY.md"):
        for line in src(rel).splitlines():
            if line.strip().startswith("#"):
                continue
            # Reap is a held Shift+Q on the Captain: no clause ties it to an F chord.
            if re.search(r"Shift\+F[^;.,]*reap|reap[^;.,]*Shift\+F", line, re.I):
                raise AssertionError("%s: %s" % (rel, line.strip()[:90]))


def test_offered_beats_do_not_claim_the_deed_before_it_is_done():
    """`beat` is read at open; a payoff belongs in `done` (read on claim)."""
    b = _beats()
    for bid in ("first_breath", "spiral_breaks", "forest_listener", "forest_communion", "mill_wakes",
                "mill_master", "village_identity", "island_stops_asking", "ledger_opens", "island_free"):
        assert str(b[bid].get("done", "")).strip(), bid
    flags = {f["id"]: f for f in json.loads(src("Core/Quests/data/story_flags.json"))}
    assert "The Demos are free" in flags["island_free"]["arc_quest"]["done_beat"]
    assert "The Demos are free" not in flags["island_free"]["arc_beat"]
    eng = src("Core/Story/StoryEngine.gd")
    assert "done_beat_read" in eng and '"done_beat"' in eng
    assert "_on_done_beat_read" in src("Core/Story/PlayerEventBridge.gd")


def test_berry_counts_in_prose_match_the_gates():
    b = _beats()
    assert "Four" in b["forest_listener"]["done"] and "four" in b["forest_listener"]["offer"]["body"]
    assert "once more" in b["forest_evolving"]["offer"]["body"]


def test_gather_decides_fees_before_the_trip():
    """Act-5 loop: Forest said 'buy 🧺 in the Village', the Village said 'go to the
    Forest' because the fee was only checked on arrival."""
    g = src("Core/Campaign/Guide.gd").split("static func _gather(")[1].split("\nstatic func ")[0]
    fees = g.index('for fee in ["🧺", "👥"]')
    assert fees < g.index("var t := _travel(where, q)")


def test_attend_and_play_forward_never_share_a_key():
    """Fourth pass: with lantern_door on the banner, Ace F in the Starter Forest kept
    Fast-Fwd, so "gather 🦅, Attend [F]" never attended. Stage 1b retires the rule: Attend
    is the Captain's F and Play (Fast-Fwd at the present) is the Ace's F, so no state can make one stand in for
    the other, and the keep-Fast-Fwd predicate is gone."""
    prog = (ROOT / "UI" / "Core" / "UIProgression.gd").read_text(encoding="utf-8")
    assert "fast_fwd_key_keeps_fast_fwd" not in prog
    tools = src("Core/GameState/ToolConfig.gd")
    ace = tools.split("FRAME_ACE: {")[1].split("FRAME_OPERATOR:")[0]
    assert '"attend"' not in ace and '"play_forward"' in ace


def test_hint_first_sentence_cap_is_enforced():
    """validate.py errors on a main-campaign hint whose first sentence is over 70."""
    import importlib, sys
    sys.path.insert(0, str(ROOT / "tools" / "campaign"))
    V = importlib.import_module("validate")
    S = importlib.import_module("spec")
    spec = S.load()
    R = V.Report()
    V.check_hints(spec, R)
    assert not R.errors, R.errors
    V.HINT_FIRST_SENTENCE_MAX, cap = 10, V.HINT_FIRST_SENTENCE_MAX
    try:
        R2 = V.Report()
        V.check_hints(spec, R2)
        assert R2.errors
    finally:
        V.HINT_FIRST_SENTENCE_MAX = cap


def test_legacy_plant_banner_skips_keys_the_wallet_cannot_pay():
    """Fourth pass: after lantern_teaching the unsigned Village-paths banner asked
    "[Q] plant 🦅" with no 🩸 for its south pole, forever. The legacy picker now
    skips a key the player cannot afford."""
    prog = (ROOT / "UI" / "Core" / "UIProgression.gd").read_text(encoding="utf-8")
    live = prog.split("static func _live_atom_plant_line")[1].split("\nstatic func ")[0]
    assert "_plant_affordable(farm, biome, atom)" in live
    assert "static func _plant_affordable" in prog
    aff = prog.split("static func _plant_affordable")[1].split("\nstatic func ")[0]
    assert "_get_injection_cost" in aff and "_wallet" in aff


def test_incorporation_writes_only_the_players_vocabulary():
    """Incorporate (and the faction pump it triggers) never seats or alters the
    player's words on a faction's behalf. discover_icon is the player's own
    ledger; _pump_for_icon only pumps FactionDensityMatrix, the lexicon and the
    market lattice."""
    farm = src("Core/Farm.gd")
    pump = farm.split("func _pump_for_icon")[1].split("\nfunc ")[0]
    for forbidden in ("known_icons", "incorporated_icons", "discover_icon",
                      "mark_icon_incorporated", "active_icon_slots"):
        assert forbidden not in pump, forbidden
    assert "faction_density.pump(" in pump
    qi = src("Core/Instrumentation/QuantumInstrument.gd")
    inc = qi.split("func action_incorporate")[1].split("\nfunc ")[0]
    assert "gsm.player_progress.discover_icon(north, south)" in inc
    assert "faction_density" not in inc and "Millwright" not in inc
