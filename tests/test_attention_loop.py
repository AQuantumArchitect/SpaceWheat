"""Ace's attention loop (#75): a plot is attended or it is not. Attend binds a
probe, strike banks and leaves the plot attended, gather pays the bank, releases
the probe and never disturbs ρ; nothing attended = dormant (no evolution, no music).

tests/attention_loop_probe.gd boots a new game headless and walks the loop; the
pins below hold the one architectural rule Luke set (2026-11-14): music is
driven only by whether ρ is actually evolving. The pause button, the E peek,
dormancy and menus all halt evolution; MusicManager follows the batcher's one
signal (`evolution_running`) and reads nothing else.
"""
import json
import os
import re
import shutil
import subprocess

import pytest

from conftest import ROOT, read_source

PROBE = "tests/attention_loop_probe.gd"


@pytest.fixture(scope="module")
def checks(tmp_path_factory):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    tmp = tmp_path_factory.mktemp("attention_probe")
    env = dict(os.environ)
    env["APPDATA"] = str(tmp)
    env["XDG_DATA_HOME"] = str(tmp)
    env["SW_PROBE_USER_DIR_PREFIX"] = str(tmp)
    # --fixed-fps 10 = one 10 Hz physics tick per frame: 600 ticks are 60 s of play.
    result = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--fixed-fps", "10", "--script", PROBE],
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", timeout=600, env=env)
    out = result.stdout + result.stderr
    assert result.returncode == 0, out[-3000:]
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out[-3000:]
    rows = {}
    for line in result.stdout.splitlines():
        if line.startswith("ATTN "):
            row = json.loads(line[len("ATTN "):])
            rows[row["check"]] = row
    return rows


def test_new_game_nothing_attended_is_dormant_and_silent(checks):
    c = checks["boot"]
    assert c["attended"] == 0 and c["dormant"] is True
    assert c["steps"] == 0 and c["rho_same"] is True, "ρ moved across 60 s with nothing attended"
    assert c["running"] is False and c["music"] is False


def test_attend_wakes_evolution_and_music(checks):
    c = checks["attend"]
    assert c["ok"] and c["attended"] == 1
    assert c["steps"] > 0 and c["running"] is True
    assert c["music"] is True


def test_pause_button_stops_evolution_and_music_follows_evolution(checks):
    c = checks["pause"]
    assert c["paused"] is True
    assert c["steps"] == 0 and c["running"] is False
    assert c["heard"] == [False], "the batcher must report the halt itself"
    assert c["music_follows_signal"] is True
    assert c["music"] is False


def test_strike_banks_and_leaves_the_plot_attended(checks):
    c = checks["strike"]
    assert c["resumed_music"] is True, "unpausing resumes evolution and with it the music"
    assert c["ok"] and sum(c["banked"].values()) > 0
    assert c["term_attended"] is True and c["attended"] == 1 and c["dormant"] is False
    assert c["steps"] > 0 and c["running"] is True, "an attended world keeps evolving after a strike"
    assert c["music"] is True


def test_strike_again_banks_a_second_entry_on_the_same_plot(checks):
    c = checks["strike_again"]
    assert c["ok"] and c["entries"] == 2 and c["attended"] == 1


def test_gather_pays_the_bank_releases_the_probe_and_leaves_rho_bit_identical(checks):
    c = checks["gather"]
    assert c["ok"] and not c["noop"]
    for e, n in c["banked"].items():
        assert c["paid"].get(e, 0) == n
    assert c["rho_same"] is True
    assert c["terminal"] is False, "gather never leaves the probe bound"
    assert c["attended"] == 0 and c["dormant"] is True
    assert c["steps"] == 0 and c["music"] is False


def test_gather_on_an_empty_bank_releases_and_charges_nothing(checks):
    c = checks["empty_bank"]
    assert c["ok"] and not c["noop"]
    assert c["paid"] == {}
    assert c["rho_same"] is True
    assert c["terminal"] is False and c["attended"] == 0


def test_save_while_attended_loads_attended_with_its_bank(checks):
    c = checks["save_attended"]
    assert c["saved"] and c["loaded"]
    assert c["attended"] == 1 and c["dormant"] is False
    assert c["attended_plot"] is True and c["bank_kept"] is True


def test_save_while_dormant_loads_dormant_with_the_same_rho(checks):
    c = checks["save"]
    assert c["saved"] and c["loaded"]
    assert c["dormant_before"] is True and c["dormant"] is True and c["attended"] == 0
    assert c["steps"] == 0, "a loaded dormant world must not evolve"
    # Bit-identical up to the save file's JSON float encoding (~1e-17 measured).
    assert c["rho_close"] is True
    assert c["music"] is False


def test_reap_pays_every_bank_then_leaves_nothing_attended(checks):
    c = checks["reap"]
    assert c["ok"], c
    assert c["attended_before"] > 1 and c["banked_before"] > 0, c
    assert c["attended"] == 0 and c["plot_bound"] is False, "reap lets every probe go"
    assert c["dormant"] is True and c["steps"] == 0
    assert c["gain_keys"] > 0, "the reap paid"


# --- source pins: one cause, one effect ---------------------------------------

def test_music_reads_only_the_evolution_layer():
    src = read_source("Core/Audio/MusicManager.gd")
    code = "\n".join(l.split("#", 1)[0] for l in src.splitlines() if not l.lstrip().startswith("##"))
    assert "evolution_running.connect(" in code
    for forbidden in ("paused_changed", "PlayerShell", "player_shell", ".paused",
                      "get_attended_count", "is_attention_dormant",
                      "terminal_bound", "terminal_released", "terminal_measured"):
        assert forbidden not in code, f"MusicManager must not read {forbidden!r}"


def test_pause_reaches_music_only_through_the_batcher():
    for rel in ("UI/PlayerShell.gd", "UI/Widgets/ClockSpeedRow.gd"):
        assert "MusicManager" not in read_source(rel), rel
    farm = read_source("Core/Farm.gd")
    assert "biome_evolution_batcher.hold_evolution()" in farm


def test_gather_never_measures():
    src = read_source("Core/Actions/ProbeActions.gd")
    assert "_auto_measure_for_pop" not in src
    body = src[src.index("static func _prepare_pop_result("):src.index("## Q on a struck plot")]
    for call in ("_project_register(", "_drain_register("):
        assert call not in body, call
