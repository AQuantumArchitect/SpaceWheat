"""Stage 1b machinery: one chord rule, pause on verbs, verbs name their plane, the
pointer on any hat, no hard-coded hat names outside the tables.

tests/verb_machinery_probe.gd walks the ToolConfig tables (no boot);
tests/verb_dispatch_probe.gd boots the real game headless and dispatches keys and
taps through QuantumInstrumentInput.
"""
import json
import os
import re
import shutil
import subprocess

import pytest

from conftest import ROOT, read_source


def _run(script, extra_env, tmp, args=()):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    env = dict(os.environ, APPDATA=str(tmp), XDG_DATA_HOME=str(tmp), SW_PROBE_USER_DIR_PREFIX=str(tmp), **extra_env)
    r = subprocess.run(["godot", "--headless", "--audio-driver", "Dummy", *args, "--script", script],
                       cwd=ROOT, capture_output=True, text=True, encoding="utf-8", timeout=600, env=env)
    out = r.stdout + r.stderr
    assert r.returncode == 0, out[-3000:]
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out[-3000:]
    rows = {}
    for line in r.stdout.splitlines():
        for tag in ("VM ", "VD "):
            if line.startswith(tag):
                row = json.loads(line[len(tag):])
                rows.setdefault(row["check"], []).append(row)
    return rows


@pytest.fixture(scope="module")
def tables(tmp_path_factory):
    return _run("tests/verb_machinery_probe.gd", {}, tmp_path_factory.mktemp("vm"))


@pytest.fixture(scope="module")
def live(tmp_path_factory):
    return _run("tests/verb_dispatch_probe.gd", {"RIG_UNLOCK_ALL": "1"}, tmp_path_factory.mktemp("vd"))


# ---------------------------------------------------------------- 1. one chord rule

def test_every_key_of_every_hat_reads_its_chord_from_its_own_entry(tables):
    rows = tables["chords"][0]["rows"]
    # Eight hats including the read-only Demos story mode.
    assert len(rows) == 16 * 4 * 3
    assert len({(r["hat"], r["mode"], r["key"], r["chord"]) for r in rows}) == len(rows)
    assert all(not r["verb"] for r in rows if r["hat"] == "demos")
    for row in rows:
        assert row["verb"] == row["want"], row
        assert row["chip"] == row["want"], row  # the chip is produced by the same rule


def test_ctrl_shift_dispatch_runs_only_where_the_entry_names_a_verb(live):
    c = live["chords"][0]
    assert c["captain"] == "captain" and c["ace"] == "ace"
    rows = c["rows"]
    # Reap is Ctrl+Shift+Q on the Captain; no other key of either hat has a Ctrl+Shift verb.
    assert rows["captain ctrl+shift+Q"] == ["reap"]
    for key in ("E", "R", "F"):
        assert rows["captain ctrl+shift+" + key] == [], f"Captain Ctrl+Shift+{key} has no verb and must do nothing"
    for key in ("Q", "E", "R", "F"):
        assert rows["ace ctrl+shift+" + key] == [], f"Ace Ctrl+Shift+{key} has no verb and must do nothing"
    # Shift runs the entry's shift verb: Mass Attend (swept, nothing marked), Mass Gather and Mass Strike
    # (over marked plots). Entries with no shift verb do nothing.
    assert c["registers"] >= c["marked"] > 0
    assert rows["captain shift+F"] == ["attend"] * c["registers"]
    assert rows["captain shift+Q"] == ["pop"] * c["marked"]
    assert rows["ace shift+R"] == ["measure"] * c["marked"]
    assert rows["captain shift+E"] == [] and rows["captain shift+R"] == []
    assert rows["ace shift+Q"] == [] and rows["ace shift+E"] == [] and rows["ace shift+F"] == []


def test_no_test_for_one_specific_chord_is_left():
    grammar = read_source("UI/Core/VerbGrammar.gd")
    assert "is_reap_chord" not in grammar and "REAP_KEYCODE" not in grammar
    qii = read_source("UI/Core/QuantumInstrumentInput.gd")
    assert "_mass_attend" not in qii
    dispatch = qii.split("func _dispatch_action_key(", 1)[1].split("\nfunc ", 1)[0]
    assert "ToolConfig.chord_of(shift, ctrl)" in dispatch
    assert '"ace"' not in qii and "FRAME_ACE" not in qii
    code = "\n".join(line.split("#", 1)[0] for line in dispatch.splitlines())
    assert "ctrl_shift_action" not in code, "the chord's verb is read through ToolConfig.chord_verb"


# ---------------------------------------------------------------- 3. pause belongs to verbs

def test_pause_is_the_ace_e_verb_and_fast_forward_resumes(live, tables):
    p = live["pause"][0]
    assert p["start_paused"] is False
    # E holds on every press. F resumes.
    assert [p["ace_E_once"], p["ace_E_twice"], p["ace_E_thrice"], p["ace_F_after_pause"]] == [True, True, True, False]
    assert p["ace_performed"][:3] == ["pause", "pause", "pause"]
    assert p["ace_performed"][3:] == ["fast_forward"]  # plain Fast-Fwd: F no longer attends
    look = tables["lookups"][0]
    assert look["carrier_pause"] == look["carrier_ff"] == "ace"


def test_history_transport_is_free_and_strike_stays_locked(live):
    h = live["history"][0]
    assert h["faster"] < h["back"] < 0
    assert h["held"] and h["unchanged"]
    assert h["accelerated"] > h["replay"] > 0
    assert h["verbs"] == ["fast_forward", "fast_forward"]


def test_no_other_hat_touches_the_pause_flag(live):
    for what, untouched in live["pause"][0]["other_hats_leave_it"].items():
        assert untouched is True, f"{what} changed the pause flag"


def test_real_e_and_f_key_events_pause_only_on_the_hat_that_carries_pause(live, tables):
    p = live["pause"][0]
    carrier = p["raw_carrier"]
    assert carrier == tables["lookups"][0]["carrier_pause"], "the carrier is read from the table"
    raw = p["raw_keys"]
    others = {k: v for k, v in raw.items() if not k.startswith(carrier + " ")}
    assert len(others) == 7 * 2 * 2, others  # seven other hats, E and F, both start states
    for what, paused in others.items():
        start = what.endswith("start=true")
        assert paused is start, f"{what}: a real key event changed the pause flag on a hat without the verb"
    # On the carrier: E holds, F resumes (a real key event, both ways).
    assert p["raw_carrier_E_pauses"] is True and p["raw_carrier_E_stays_paused"] is True
    assert p["raw_carrier_F_resumes"] is False


def test_the_raw_key_peek_is_gone_and_pauses_sim_is_deleted():
    shell = read_source("UI/PlayerShell.gd")
    assert "_time_peek" not in shell and "hat_e_is_verb" not in shell
    assert "func pause_verb" in shell and "func play_on" in shell
    assert "pauses_sim" not in read_source("Core/GameState/ToolConfig.gd")
    assert "does_frame_pause_sim" not in read_source("Core/GameState/ToolConfig.gd")


# ---------------------------------------------------------------- 4. planes, 5. no hat names

def test_planes_come_from_the_hat_table(tables):
    planes = tables["planes"][0]["planes"]
    assert planes == {"spark": "dissipative", "icon": "", "merchant": "", "captain": "",
                      "ace": "probe", "demos": "", "operator": "coherent", "druid": "coherent"}
    assert tables["planes"][0]["none"] == ""
    src = read_source("Core/GameState/PlaneRegistry.gd")
    assert '"ace"' not in src and '"druid"' not in src


def test_hats_are_found_by_what_they_carry(tables):
    look = tables["lookups"][0]
    # The Captain is worn on the first frame and is the default hat.
    assert look["default"] == look["current"] == "captain"
    assert look["carrier_attend"] == look["carrier_reap"] == "captain"
    assert look["carrier_ff"] == look["carrier_pause"] == "ace"
    assert look["slot_reap"] == {"hat": "captain", "mode": "tending", "key": "Q", "chord": "ctrl+shift"}
    assert look["slot_nothing"] == {}


HAT_FREE = ["UI/Core/QuantumInstrumentInput.gd", "Core/Instrumentation/QuantumInstrument.gd", "UI/Core/UIProgression.gd",
            "Core/Campaign/Guide.gd", "Core/Quests/PredicateGloss.gd", "Core/Quests/SpineRecipe.gd",
            "UI/Managers/UIContextController.gd", "UI/Widgets/HintToast.gd", "UI/Widgets/ToolSelectionRow.gd",
            "Core/GameState/PlaneRegistry.gd", "UI/PlayerShell.gd", "UI/Overlays/ControlsOverlay.gd"]


@pytest.mark.parametrize("rel", HAT_FREE)
def test_no_ace_hat_is_named_in_code(rel):
    src = read_source(rel)
    code = "\n".join(line.split("#", 1)[0] for line in src.splitlines())
    assert not re.search(r'"ace"|FRAME_ACE', code), rel


def test_validator_names_no_hat_in_code():
    src = read_source("tools/campaign/validate.py")
    assert not re.search(r'"(ace|captain|icon|druid|operator|spark|merchant)"\s*[,}:]', src.split("def hats_needed")[0])


# ---------------------------------------------------------------- 6. the pointer on any hat

def test_the_pointer_taps_and_holds_on_every_hat_without_a_hat_switch(live, tables):
    hats = live["pointer"][0]["hats"]
    assert set(hats) == {"spark", "icon", "merchant", "captain", "ace", "operator", "druid", "demos"}
    for hat, row in hats.items():
        assert row["worn"] == hat, "the probe wore the hat it names and never switched"
        assert row["attended_after"] == row["attended_before"], (hat, row)
        if hat == "demos":
            assert not any(row[k] for k in ("tap1_ok", "tap2_ok", "tap3_ok", "hold_ok"))
            assert row["performed"] == []
            continue
        assert row["tap1"] == "select", hat
        assert row["tap2_ok"] and row["tap3_ok"] and row["hold_ok"], (hat, row)
        assert row["performed"] == ["attend", "measure", "pop"], (hat, row)
