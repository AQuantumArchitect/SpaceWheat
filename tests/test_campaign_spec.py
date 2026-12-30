"""The campaign spec is the ONE authoring source for the story, and it must
always be playable through. No Godot needed.

  * the generated runtime files match the spec (edit the spec, then run
    `python3 tools/campaign/build.py` — never hand-edit the outputs)
  * the validator replays every campaign with the supply model: 0 errors
  * the shape the owner decided (2026-10-17) holds: three campaigns, the two
    post-game ones open after the Demos ending, Incorporate taught in Act 1,
    every story biome has a deliberate chart beat, every offered beat asks
    for ONE thing (its objective) and opens on its requires alone.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "campaign"))
import build  # noqa: E402
import spec as S  # noqa: E402
import validate  # noqa: E402


def test_generated_files_are_in_sync_with_the_spec():
    assert build.main(["--check"]) == 0, "run: python3 tools/campaign/build.py"


def test_every_campaign_can_be_played_through():
    report = validate.validate(S.load())
    assert not report.errors, "campaign validator:\n  " + "\n  ".join(report.errors)


def test_three_campaigns_postgame_after_the_demos_ending():
    sp = S.load()
    kinds = {c["id"]: (c.get("kind"), c.get("ending"), c.get("opens_after", "")) for c in sp["campaigns"]}
    assert kinds == {
        "demos": ("main", "island_free", ""),
        "lanternfall": ("postgame", "the_door_stays_open", "island_free"),
        "loom": ("postgame", "close_it_upstairs", "island_free"),
    }


def test_incorporate_is_taught_in_act_one():
    idx = S.beats_by_id(S.load())
    camp, act, _ch, beat = idx["first_breath"]
    assert camp["id"] == "demos" and int(act["act"]) == 1
    assert beat["requires"] == ["village_stirs"]


def test_offered_beats_open_on_requires_alone():
    """One objective per beat: an offered beat's flag predicates are its
    requires (plus a trigger only for player choices), never a second copy
    of the objective."""
    flags = json.loads((ROOT / "Core/Quests/data/story_flags.json").read_text(encoding="utf-8"))
    for f in flags:
        if not f.get("arc_quest"):
            continue
        extra = [p for p in f["predicates"] if p["type"] != "story_flag_set"]
        if extra:
            assert f.get("branch_group"), f"{f['id']}: opens on {extra} — only choice beats carry a trigger"


def test_chain_tested_recharts_lanternfall():
    """Slots fill; Lanternfall is culled for Shrine. the_chain_tested must
    Chart the coast again, not assume the ancestor load still stands."""
    spec = S.load()
    idx = S.beats_by_id(spec)
    _camp, _act, _ch, beat = idx["the_chain_tested"]
    assert S.door_charts(spec)["the_chain_tested"] == "Lanternfall"
    kinds = [p.get("type") for p in beat.get("objective", [])]
    biomes = [p.get("biome") for p in beat.get("objective", [])]
    assert "biome_evolving" in kinds
    assert "Lanternfall" in biomes


def test_story_biomes_have_a_chart_beat():
    """Every biome a story beat names is a row of the tree with a door beat (the tree
    is the one place a door is written)."""
    flags = json.loads((ROOT / "Core/Quests/data/story_flags.json").read_text(encoding="utf-8"))
    start = {"TheDemos", "Village", "StarterForest"}
    charted = set(S.door_charts(S.load()).values())
    named = set()
    for f in flags:
        for p in (f.get("predicates", []) + ((f.get("arc_quest") or {}).get("state_predicates") or [])):
            if p.get("type") == "biome_evolving":
                named.add(p["biome"])
    assert named - start <= charted, f"story biomes with no chart beat: {sorted(named - start - charted)}"


def test_no_unresolved_params_in_generated_text():
    for name in ("story_flags.json", "tutorial_arc.json", "campaign_runtime.json"):
        txt = (ROOT / "Core/Quests/data" / name).read_text(encoding="utf-8")
        assert "{$" not in txt and '"$' not in txt, f"{name} carries an unresolved $param"


def test_validator_catches_a_broken_campaign():
    """Guard the guard: the replay must fail on the classic walls."""
    import copy
    base = S.load()

    def broken(mutate):
        sp = copy.deepcopy(base)
        idx = {b["id"]: b for _c, _a, _ch, b in S.iter_beats(sp, resolved=False)}
        mutate(sp, idx)
        return validate.validate(sp).errors

    assert broken(lambda sp, i: i["mill_wakes"].__setitem__("requires", []))
    assert broken(lambda sp, i: sp["world_tree"]["nodes"].remove(
        next(r for r in sp["world_tree"]["nodes"] if r["name"] == "Woodlot")))
    assert broken(lambda sp, i: sp["resources"]["🪓"].__setitem__("trades", []))
    assert broken(lambda sp, i: sp["params"]["hub"].__setitem__("signature", 40))
    assert broken(lambda sp, i: sp["params"]["ladder"].__setitem__("timber_teaching", 0.9))


def _src(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


def test_old_saves_do_not_reopen_passed_doors_or_leak_postgame():
    """Review fixes (2026-10-17): a door whose child fired is resolved on any
    save version (pre-v6 saves have no completed_quests ledger); post-game
    beats fired under the old single-campaign order stay dormant (no offer,
    no chart) until the main ending."""
    qm = _src("Core/Quests/QuestManager.gd")
    door = qm.split("func _flag_door_is_resolved")[1].split("\nfunc ")[0]
    assert "_child_has_fired(flag_id)" in door
    assert "func flag_is_live" in qm and "opens_after" in qm
    restore = _src("Core/Story/StoryEngine.gd").split("func _restore_arc_quests_after_load")[1].split("\nfunc ")[0]
    assert "flag_door_is_resolved" in restore and "flag_is_live" in restore
    door = _src("Core/Farm.gd").split("func door_is_open")[1].split("\nfunc ")[0]
    assert "flag_is_live" in door and "flag_door_is_resolved" in door


def test_waiting_banner_prefers_the_critical_path():
    prog = _src("UI/Core/UIProgression.gd")
    waiting = prog.split("static func waiting_arc_offer")[1].split("\nstatic func ")[0]
    assert "blocking" in waiting, "an offer some unfired beat requires must outrank an optional leaf"
    assert "flag_door_is_resolved" in waiting


def test_chart_price_has_one_source():
    """The price of a Chart is the tree's row (WorldTree.price): the banner and the guide
    read it from there, and the campaign runtime no longer carries a price of its own."""
    prog = _src("UI/Core/UIProgression.gd")
    assert "_eagle_have() < 21.0" not in prog
    assert "world_tree.price(" in prog.split("static func _chart_cost")[1].split("\nstatic func ")[0]
    guide = _src("Core/Campaign/Guide.gd").split("static func _chart(")[1].split("\nstatic func ")[0]
    assert "tree.price(" in guide
    rt = _src("Core/Campaign/CampaignRuntime.gd")
    for retired in ("func chart_cost", "func chart_price", "func chart_resource", "func charts"):
        assert retired not in rt, retired


def test_the_ending_warns_that_the_post_game_is_in_development():
    """No gate, but the player is told (owner decision 2026-10-18)."""
    runtime = json.loads(_src("Core/Quests/data/campaign_runtime.json"))
    status = {c["id"]: c.get("status") for c in runtime["campaigns"]}
    assert status == {"demos": "complete", "lanternfall": "in_development", "loom": "in_development"}
    import shutil
    import subprocess
    import pytest
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    r = subprocess.run(["godot", "--headless", "--script", "tests/postgame_notice_smoke.gd"],
                       cwd=ROOT, capture_output=True, text=True, timeout=300)
    tail = (r.stdout + r.stderr)[-2000:]
    assert r.returncode == 0 and " 0 failed" in r.stdout, tail
    assert "SCRIPT ERROR" not in r.stdout + r.stderr, tail
