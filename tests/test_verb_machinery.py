"""Stage 1b machinery: one chord rule, pause on verbs, verbs name their plane, the
pointer on any hat, no hard-coded hat names outside the tables.

tests/verb_machinery_probe.gd walks the ToolConfig tables (no boot);
tests/verb_dispatch_probe.gd boots the real game headless and dispatches keys and
taps through QuantumInstrumentInput.
"""
import json
import os
import pathlib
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
    # 7 hats, 15 modes between them (the Captain tends and shapes), 4 keys, 3 chords: every one is walked.
    assert len(rows) == 15 * 4 * 3
    for row in rows:
        assert row["verb"] == row["want"], row
        assert row["chip"] == row["want"], row  # the chip is produced by the same rule


def test_hold_dispatch_runs_only_where_the_entry_names_a_verb(live):
    c = live["chords"][0]
    assert c["captain"] == "captain" and c["ace"] == "ace"
    rows = c["rows"]
    # Reap is a held Shift+Q on the Captain; no other key of either hat has a hold verb.
    assert rows["captain hold+shift+Q"] == ["reap"]
    # No hold verb on the entry: a hold is its Shift verb, and E and R have none.
    assert rows["captain hold+shift+E"] == [] and rows["captain hold+shift+R"] == []
    for key in ("Q", "E", "R", "F"):
        assert rows["ace hold+shift+" + key] == [], f"Ace hold Shift+{key} has no hold verb and is its Shift tap"
    # Shift runs the entry's shift verb: Mass Attend (swept, nothing marked), Mass Gather and Mass Strike
    # (over marked plots). Entries with no shift verb do nothing.
    # The Demos boots with three live registers: Mass Attend sweeps all of them, one mark gathers once.
    assert c["live_cells"] == 3, c
    assert rows["captain shift+F"] == ["attend"] * c["live_cells"] and rows["captain shift+Q"] == ["pop"]
    assert rows["ace shift+R"] == ["measure"]
    assert rows["captain shift+E"] == [] and rows["captain shift+R"] == []
    assert rows["ace shift+Q"] == [] and rows["ace shift+E"] == [] and rows["ace shift+F"] == []


def test_a_shift_tap_gathers_the_marked_batch_on_release_and_never_reaps(live):
    h = live["hold"][0]
    assert h["tap_after_down"] == [], "a key with a hold verb fires nothing on press"
    assert h["tap_after_echo"] == [], "key echoes fire nothing"
    assert h["tap_after_up"] == ["pop"], "released inside the hold time: the Shift verb, once, never Reap"


def test_a_shift_hold_reaps_once_and_never_gathers_the_batch(live):
    h = live["hold"][0]
    assert h["hold_before_threshold"] == [], "nothing fires before the hold time"
    assert h["hold_armed_key"] != "", "the chips are told which key is arming"
    assert h["hold_after_threshold"] == ["reap"], "the hold verb fires once, while the key is still down"
    assert h["hold_armed_key_after_fire"] == "", "after it fires the chips are back to normal"
    assert h["hold_after_echo"] == ["reap"], "key echoes fire nothing"
    assert h["hold_after_up"] == ["reap"], "the release after a fired hold does nothing"
    assert h["threshold"] == 0.5, "the hold time is the pointer's hold-to-gather time"


def test_plain_keys_and_shift_f_still_fire_on_press(live):
    h = live["hold"][0]
    assert h["plain_q_on_press"] == ["pop"]
    assert h["shift_f_on_press"] == ["attend"]


def test_ctrl_is_not_a_chord_key(live):
    h = live["hold"][0]
    assert h["ctrl_tap"] == h["tap_after_up"] == ["pop"], "Ctrl+Shift+Q taps exactly as Shift+Q does"
    assert h["ctrl_hold"] == ["reap"], "and holds exactly as Shift+Q does"


def test_a_hold_verb_the_player_has_not_unlocked_is_no_hold(live):
    r = live["hold_rules"][0]
    assert r["reap_live_when_locked"] is False, "the probe set Reap locked"
    assert r["locked_on_press"] == ["pop"], "locked Reap: Shift+Q is Mass Gather, on press"
    assert r["locked_armed"] == "", "nothing arms, so the chips show the tap verb"
    assert r["locked_after_held_release"] == ["pop"], "held or not, never a second verb"
    assert r["locked_refused"] is False, "a locked hold is never a Reap refusal"
    assert r["locked_chip_held"] == ["pop"] and r["locked_chip_refused"] is False, "the held chip is the Shift tap too"
    assert r["reap_live_when_unlocked"] is True
    assert r["unlocked_down"] == [], "unlocked: the key still waits for release"
    assert r["unlocked_tap"] == ["pop"], "unlocked tap is Mass Gather"
    assert r["unlocked_hold"] == ["reap"], "unlocked hold reaps"


def test_a_hold_counts_frame_time_not_the_wall_clock(live):
    r = live["hold_rules"][0]
    assert r["slow_gap_after_ticks"] == ["pop"], "half a second of wall time between frames is not a hold"
    assert r["slow_frame_press_and_release"] == ["pop"], "press and release in one slow frame are a tap"
    assert r["held_over_ticks"] == ["reap"], "a key still down over enough ticked frame time reaps, once"
    assert r["held_over_ticks_after_up"] == ["reap"], "and its release adds nothing"
    assert r["chip_slow_gap_after_ticks"] == [False], "the chip's pointer hold counts frame time too"
    assert r["chip_slow_frame_press_and_release"] == [False]
    assert r["chip_held_over_ticks"] == [True]


def test_a_menu_or_submenu_opening_ends_the_hold(live):
    r = live["hold_rules"][0]
    assert r["overlay_armed_before"] != ""
    assert r["overlay_open"] is True
    assert r["overlay_armed_after_open"] == "", "the chips stop showing the hold when a menu opens"
    assert r["overlay_at_threshold"] == [], "nothing fires underneath the menu"
    assert r["overlay_after_release_and_close"] == [], "and the release does nothing"
    assert r["submenu_armed_after_open"] == ""
    assert r["submenu_at_threshold_and_release"] == []


def test_a_hold_ends_when_its_chord_hat_or_mode_changes_under_it(live):
    h = live["hold"][0]
    assert h["shift_up_armed"] == "", "Shift let go: the chips stop showing the hold verb at once"
    assert h["shift_up_first"] == [], "Shift let go before the threshold: no Reap and no tap"
    assert h["hat_changed_armed"] == "", "a hat change drops the hold"
    assert h["hat_changed_mid_hold"] == [], "the hold does not land on a hat it was not armed on"
    assert h["multi_off_mid_hold"] == [], "latched MULTI turned off drops the hold"
    ctx = read_source("UI/Managers/UIContextController.gd")
    assert "hold_armed_live != _hold_armed_live" in ctx, "the chips rebuild when a hold arms, fires or is dropped"


def test_no_ctrl_shift_chord_is_left_anywhere_in_the_code():
    hits = []
    for top in ("Core", "UI", "tools", "docs/GAME_CODEX.md", "docs/HOW_TO_PLAY.md", "\U0001F344"):
        base = ROOT / top
        files = [base] if base.is_file() else [p for p in base.rglob("*") if p.is_file()]
        for p in files:
            if p.suffix not in (".gd", ".py", ".json", ".md", ".txt") or p == pathlib.Path(__file__):
                continue
            if "history" in p.parts or "notes" in p.parts:
                continue
            text = p.read_text(encoding="utf-8", errors="ignore").lower()
            if "ctrl_shift" in text or "ctrl+shift" in text:
                hits.append(str(p.relative_to(ROOT)))
    assert hits == [], hits


def test_no_test_for_one_specific_chord_is_left():
    grammar = read_source("UI/Core/VerbGrammar.gd")
    assert "is_reap_chord" not in grammar and "REAP_KEYCODE" not in grammar
    qii = read_source("UI/Core/QuantumInstrumentInput.gd")
    assert "_mass_attend" not in qii
    dispatch = qii.split("func _dispatch_action_key(", 1)[1].split("\nfunc ", 1)[0]
    assert "ToolConfig.chord_of(shift)" in dispatch
    assert '"ace"' not in qii and "FRAME_ACE" not in qii
    code = "\n".join(line.split("#", 1)[0] for line in dispatch.splitlines())
    assert "shift_hold_action" not in code, "the chord's verb is read through ToolConfig.chord_verb"


# ---------------------------------------------------------------- 3. pause belongs to verbs

def test_pause_is_the_ace_e_verb_and_play_resumes_for_free(live, tables):
    p = live["pause"][0]
    assert p["start_paused"] is False
    # E toggles: pause, play on, pause; F on a paused world only plays on, and costs nothing.
    assert [p["ace_E_once"], p["ace_E_twice"], p["ace_E_thrice"], p["ace_F_after_pause"]] == [True, False, True, False]
    assert p["ace_performed"][:3] == ["pause", "pause", "pause"]
    assert p["ace_performed"][3:] == ["play_forward"]  # plain Play: no skip, no attend
    assert p["bread_after_F"] == p["bread_before_F"] and p["bread_before_F"] > 0
    look = tables["lookups"][0]
    assert look["carrier_pause"] == look["carrier_ff"] == "ace"


def test_no_other_hat_touches_the_pause_flag(live):
    for what, untouched in live["pause"][0]["other_hats_leave_it"].items():
        assert untouched is True, f"{what} changed the pause flag"


def test_real_e_and_f_key_events_pause_only_on_the_hat_that_carries_pause(live, tables):
    p = live["pause"][0]
    carrier = p["raw_carrier"]
    assert carrier == tables["lookups"][0]["carrier_pause"], "the carrier is read from the table"
    raw = p["raw_keys"]
    others = {k: v for k, v in raw.items() if not k.startswith(carrier + " ")}
    assert len(others) == 6 * 2 * 2, others  # six other hats, E and F, both start states
    for what, paused in others.items():
        start = what.endswith("start=true")
        assert paused is start, f"{what}: a real key event changed the pause flag on a hat without the verb"
    # On the carrier: E toggles, F resumes (a real key event, both ways).
    assert p["raw_carrier_E_pauses"] is True and p["raw_carrier_E_toggles_back"] is False
    assert p["raw_carrier_F_resumes"] is False


def test_the_raw_key_peek_is_gone_and_pauses_sim_is_deleted():
    shell = read_source("UI/PlayerShell.gd")
    assert "_time_peek" not in shell and "hat_e_is_verb" not in shell
    assert "func pause_verb" in shell and "func play_on" not in shell
    assert "resumes_play" not in read_source("Core/GameState/ToolConfig.gd")
    assert "resumes_play" not in read_source("UI/Core/QuantumInstrumentInput.gd")
    assert "pauses_sim" not in read_source("Core/GameState/ToolConfig.gd")
    assert "does_frame_pause_sim" not in read_source("Core/GameState/ToolConfig.gd")


# ---------------------------------------------------------------- 4. planes, 5. no hat names

def test_planes_come_from_the_hat_table(tables):
    planes = tables["planes"][0]["planes"]
    assert planes == {"spark": "dissipative", "icon": "", "merchant": "", "captain": "",
                      "ace": "probe", "operator": "coherent", "druid": "coherent"}
    assert tables["planes"][0]["none"] == ""
    src = read_source("Core/GameState/PlaneRegistry.gd")
    assert '"ace"' not in src and '"druid"' not in src


def test_hats_are_found_by_what_they_carry(tables):
    look = tables["lookups"][0]
    # The Captain is worn on the first frame and is the default hat.
    assert look["default"] == look["current"] == "captain"
    assert look["carrier_attend"] == look["carrier_reap"] == "captain"
    assert look["carrier_ff"] == look["carrier_pause"] == "ace"
    assert look["slot_reap"] == {"hat": "captain", "mode": "tending", "key": "Q", "chord": "shift+hold"}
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
    assert set(hats) == {"spark", "icon", "merchant", "captain", "ace", "operator", "druid"}
    for hat, row in hats.items():
        assert row["worn"] == hat, "the probe wore the hat it names and never switched"
        assert row["tap1"] == "select", hat
        assert row["tap2_ok"] and row["tap3_ok"] and row["hold_ok"], (hat, row)
        assert row["performed"] == ["attend", "measure", "pop"], (hat, row)
        assert row["attended_after"] == 0, f"{hat}: the hold gathers and lets the plot go"
