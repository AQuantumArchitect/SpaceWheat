"""Verb unlocks are compiled (stage 1b, machinery).

A verb's unlock is a row of campaign.json `verb_unlocks`, keyed by action id,
compiled into campaign_runtime.json and read by UIProgression.verb_unlocked /
is_verb_active. VERB_UNLOCK_STEP is gone. These tests prove the unlock points
equal the pre-change table for every verb the hat table carries, and that the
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


# The Captain's Cull left a hat that used to unlock at a story flag; it carries that flag now
# (the hat is worn from the first frame, Cull is not).
FLAGGED = {"cull"}

# RULED CHANGES to the pre-1b oracle (stage 2, step 2b.1). Chart and Up are the one way in:
# the random draw (`discover_biome`) became `chart` and the compass (`forecast_biome_discovery`)
# became `ascend` ("Up"). Neither has a verb-unlock row (ruling O9): a place's own door is
# Chart's gate and Up is free, so both are live from the first tutorial step.
RULED_CHANGES = {"discover_biome": "chart", "forecast_biome_discovery": "ascend"}

# RULED CHANGES to the same oracle (stage 2, step 2d). Cull is its own verb now: the old
# `remove_biome` row (a biome, at the first story door) is the `cull` row with the same flags.
# `remove_icon` (Icon-hat Trim) retired: Cull takes its work. Icon-hat R is `incorporate_icon`,
# its own row on the step the old `inject_icon` row sat on (Add Icon moved to the Captain as
# Grow, which keeps the `inject_icon` row and its step).
RENAMED = {"remove_biome": "cull"}
# Stage 3: the Ace's F is Play (`play_forward`); at the present it still runs the paid skip.
# Its row keeps the old `fast_forward` step. Back (`play_back`) has no row, like Pause.
SAME_STEP = {"fast_forward": "play_forward"}
RETIRED = {"remove_icon"}
NEW_ROWS = {"incorporate_icon": "inject_icon"}
# Stage 7b.2 reordered the lessons: superposition moved from step 3 to 2 and entanglement from 4
# to 3, so the verbs that waited on those lessons wait on the same lessons at their new numbers.
RENUMBERED = {"hadamard": (3, 2), "build_gate": (4, 3), "gauge_flip": (4, 3)}


def test_every_verb_unlocks_where_the_old_table_did(probe):
    walked = {row["action"]: row for row in probe["unlock"]}
    old = {SAME_STEP.get(action, action): step for action, step in ORACLE["min_step"].items()}
    for action, (was, now) in RENUMBERED.items():
        assert old[action] == was, action
        old[action] = now
    # Every verb the old table could name is still in the walk, except the two ruled changes;
    # the new verbs are Pause and the two the ruled changes became.
    assert set(old) - set(walked) == set(RULED_CHANGES) | set(RENAMED) | RETIRED, sorted(set(old) - set(walked))
    assert set(walked) - set(old) == {"pause", "play_back"} | set(RULED_CHANGES.values()) | set(RENAMED.values()) | set(NEW_ROWS)
    for action, row in walked.items():
        if action in FLAGGED:
            continue
        if action in RULED_CHANGES.values():
            assert all(row["live"].values()), f"{action} has no unlock row (O9) but is locked at some step"
            continue
        min_step = old[NEW_ROWS[action]] if action in NEW_ROWS else old.get(action, 0)
        for step, live in row["live"].items():
            want = int(step) >= min_step
            assert live is want, f"{action} at tutorial step {step}: live={live}, the old table said {want}"


def test_cull_unlocks_at_the_flags_that_opened_the_captain_and_chart_and_up_have_no_row(probe):
    walked = {row["action"]: row for row in probe["unlock"]}
    assert FLAGGED <= set(walked)
    # The old hat table: the Captain hat opened at woodlot_door or spring_door.
    flags = ORACLE["hat_flags"]["captain"]
    assert sorted(flags) == ["spring_door", "woodlot_door"]
    for action in FLAGGED:
        row = walked[action]
        assert not any(row["live"].values()), f"{action} is live before any story door"
        assert all(row["live_woodlot_door"].values()) and all(row["live_spring_door"].values()), action
    runtime = json.loads((ROOT / "Core/Quests/data/campaign_runtime.json").read_text(encoding="utf-8"))
    for action in FLAGGED:
        assert sorted(runtime["verb_unlocks"][action]["flags"]) == sorted(flags)
    for action in list(RULED_CHANGES) + list(RULED_CHANGES.values()):
        assert action not in runtime["verb_unlocks"], f"{action} must have no verb-unlock row (O9)"
        assert action not in S.load()["verb_unlocks"], action
    for action in list(RENAMED) + sorted(RETIRED):
        assert action not in runtime["verb_unlocks"], f"{action} retired in step 2d"
        assert action not in S.load()["verb_unlocks"], action
    assert runtime["verb_unlocks"]["incorporate_icon"] == runtime["verb_unlocks"]["inject_icon"]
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
    assert runtime["verb_unlocks"]["hadamard"] == {"step": 2}
    assert build.compile_verb_unlocks(sp) == runtime["verb_unlocks"]


def test_a_flag_gated_verb_is_live_only_after_one_of_its_flags(probe):
    # The shipped table carries flag rows too (Cull waits on the first
    # story door); this test runs the rule in the probe on a synthetic row for a verb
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
