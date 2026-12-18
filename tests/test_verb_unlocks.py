"""Verb unlocks are compiled (stage 1b, machinery).

A verb's unlock is a row of campaign.json `verb_unlocks`, keyed by action id,
compiled into campaign_runtime.json and read by UIProgression.verb_unlocked /
is_verb_active. VERB_UNLOCK_STEP is gone. These tests check the retained unlock points,
the new transport and shaping slots, and that the
validator refuses an unlock that names a step, flag or verb that does not exist.

tests/verb_machinery_probe.gd walks the ToolConfig table headless (no boot).
"""
import copy
import json
import os
import shutil
import subprocess
import sys

import pytest

from conftest import ROOT, read_source

sys.path.insert(0, str(ROOT / "tools" / "campaign"))
import build  # noqa: E402
import spec as S  # noqa: E402
import validate  # noqa: E402

ORACLE = json.loads((ROOT / "tests" / "fixtures" / "verb_unlock_oracle_pre_1b.json").read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    tmp = tmp_path_factory.mktemp("verb_probe")
    env = dict(os.environ, APPDATA=str(tmp), XDG_DATA_HOME=str(tmp), SW_PROBE_USER_DIR_PREFIX=str(tmp))
    r = subprocess.run(["godot", "--headless", "--script", "tests/verb_machinery_probe.gd"],
                       cwd=ROOT, capture_output=True, text=True, encoding="utf-8", timeout=300, env=env)
    out = r.stdout + r.stderr
    assert r.returncode == 0, out[-3000:]
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out[-3000:]
    rows = {}
    for line in r.stdout.splitlines():
        if line.startswith("VM "):
            row = json.loads(line[3:])
            rows.setdefault(row["check"], []).append(row)
    return rows


def test_verb_unlock_step_table_is_retired():
    assert "VERB_UNLOCK_STEP" not in read_source("UI/Core/UIProgression.gd")
    assert "VERB_LOCKED_FOR_ACT0" not in read_source("UI/Core/UIProgression.gd")


def test_verb_unlocks_preserve_the_opening_and_after_tutorial_boundary(probe):
    walked = {row["action"]: row for row in probe["unlock"]}
    old = ORACLE["min_step"]
    assert set(old) - set(walked) == {"remove_biome"}
    assert set(walked) - set(old) == {"pause", "regress", "incorporate_icon"}
    last = max(int(s["tutorial_step"]) for s in S.tutorial_steps(S.load()))
    for action, row in walked.items():
        before = old.get(action, old["inject_icon"] if action == "incorporate_icon" else 0)
        minimum = last + 1 if before == 90 else before
        assert str(last + 1) in row["live"]
        for step, live in row["live"].items():
            assert live is (int(step) >= minimum), (action, step, minimum, live)


def test_chart_and_up_are_free_of_story_gates_and_cull_is_a_register_action(probe):
    walked = {row["action"]: row for row in probe["unlock"]}
    for action, key in (("discover_biome", "R"), ("forecast_biome_discovery", "E")):
        row = walked[action]
        assert (row["hat"], row["mode"], row["key"]) == ("captain", "tending", key)
        for states in ("live", "live_woodlot_door", "live_spring_door"):
            assert all(row[states].values()), (action, states)
    for action, key in (("remove_icon", "Q"), ("inject_icon", "R")):
        row = walked[action]
        assert (row["hat"], row["mode"], row["key"]) == ("captain", "shaping", key)
    runtime = json.loads((ROOT / "Core/Quests/data/campaign_runtime.json").read_text(encoding="utf-8"))
    # The hat itself is worn from the first frame: no beat opens it.
    assert "captain" not in runtime["unlocks"]["hats"]
    assert "captain" in S.load()["hat_gates"]["start"] and "ace" in S.load()["hat_gates"]["start"]


def test_reap_waits_on_the_capstone_step_and_the_rest_of_the_table_is_data(probe):
    sp = S.load()
    assert sp["verb_unlocks"]["reap"] == {"step": 5}
    runtime = json.loads((ROOT / "Core/Quests/data/campaign_runtime.json").read_text(encoding="utf-8"))
    # "after_tutorial" compiles to one past the last tutorial step.
    last = max(int(s["tutorial_step"]) for s in S.tutorial_steps(sp))
    assert runtime["verb_unlocks"]["rotate_up"] == {"step": last + 1}
    assert runtime["verb_unlocks"]["hadamard"] == {"step": 3}
    assert build.compile_verb_unlocks(sp) == runtime["verb_unlocks"]


def test_a_flag_gated_verb_is_live_only_after_one_of_its_flags(probe):
    # Exercise the flag rule on a synthetic row for a verb
    # the shipped table gates by step, and checks the compiler carries flags through.
    sp = copy.deepcopy(S.load())
    sp["verb_unlocks"]["pop"] = {"flags": ["woodlot_door"]}
    assert build.compile_verb_unlocks(sp)["pop"] == {"flags": ["woodlot_door"]}
    gate = probe["flag_gate"][0]
    assert gate["flag_only"] == [False, True]
    assert gate["both"] == [False, False, True]


def test_validator_refuses_unlocks_that_name_nothing_real():
    sp = S.load()
    index = S.beats_by_id(sp)

    def errors_for(row_name, row):
        bad = copy.deepcopy(sp)
        bad["verb_unlocks"][row_name] = row
        R = validate.Report()
        validate.check_verb_unlocks(bad, R, index)
        return R.errors

    assert validate.validate(sp).errors == []
    assert errors_for("pop", {"step": 17}), "a tutorial step that does not exist"
    assert errors_for("pop", {"flags": ["no_such_flag"]}), "a flag that does not exist"
    assert errors_for("no_such_verb", {"step": 0}), "a verb no hat carries"
    assert errors_for("pop", {}), "a row names a step or flags"
    assert not errors_for("pop", {"step": "after_tutorial"})
    assert not errors_for("pop", {"flags": ["woodlot_door"]})


def test_validator_takes_start_hats_and_gate_hats_from_data():
    src = read_source("tools/campaign/validate.py")
    for literal in ("START_HATS", "GATE_HAT", "PRED_HAT"):
        assert literal not in src
    sp = S.load()
    start, gate_hat, predicate_hat = validate.hat_gates(sp)
    assert start == set(sp["hat_gates"]["start"]) and "ace" in start
    assert gate_hat["measure"] == sp["hat_gates"]["gate_hat"]["measure"]
    assert validate.hats_needed({"type": "gate_sequence_contains", "gate": "bell"}, gate_hat, predicate_hat) == {"operator"}
