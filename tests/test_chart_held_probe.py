"""A charted icon stays attended (stage 2c): the chart holds a probe on the register of its
parent that the icon hangs from.

tests/chart_held_probe.gd boots the real game (demos_normal), charts the Forest and the
Village and an inside under the Forest, and reports the facts this file pins:

- every charted place that hangs from a register has a bound, held, plot-attached probe on it;
  the root, which hangs from nothing, has none;
- Gather pays a held probe's bank and leaves it bound, held and attached; with nothing banked
  it is a no-op named held_by_chart and does not let go;
- Reap with nothing but held probes attended refuses; with a player's probe it pays every bank
  (held ones too), releases the player's probe, keeps every held one, and its season set is the
  graph the player attended, not the graphs attended only by the chart;
- the world is not dormant after that Reap;
- charting a node whose hanging register is already attended marks that terminal, binds no second;
- save then load brings the holds back, and a player's probe stays the player's;
- the field draws a held mark on every held plot it shows and on no other
- closing an inside (Cull) lets its held probe go, and pays what it had banked first.

A missing Godot is a failure here, not a skip.
"""
import json
import os
import re
import shutil
import subprocess

import pytest

from conftest import ROOT, read_source

PROBE = "tests/chart_held_probe.gd"
TAGS = ("FRESH", "HELD", "GATHER", "GATHER_EMPTY", "REAP_HELD", "REAP", "DORMANT", "TWICE", "LOAD", "CULL")


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    assert shutil.which("godot") is not None, "godot is not on PATH: this test fails, it does not skip"
    tmp = tmp_path_factory.mktemp("chart_held_probe")
    env = dict(os.environ, APPDATA=str(tmp), XDG_DATA_HOME=str(tmp), SW_PROBE_USER_DIR_PREFIX=str(tmp))
    result = subprocess.run(["godot", "--headless", "--audio-driver", "Dummy", "--script", PROBE],
                            cwd=ROOT, capture_output=True, text=True, encoding="utf-8",
                            timeout=600, env=env)
    out = result.stdout + result.stderr
    lines = {}
    for line in out.splitlines():
        tag, _, payload = line.partition(" ")
        if tag in TAGS:
            lines[tag] = json.loads(payload)
    assert "SCRIPT ERROR" not in out, out[-4000:]
    assert result.returncode == 0, out[-4000:]
    missing = [t for t in TAGS if t not in lines]
    assert not missing, (missing, out[-3000:])
    return lines


def test_a_fresh_boot_holds_nothing(probe):
    assert probe["FRESH"] == {"bound": 0, "held": 0}, probe["FRESH"]


def test_every_charted_place_has_a_held_probe_on_its_hanging_register(probe):
    h = probe["HELD"]
    assert h["charted_non_root"] >= 2, h
    for row in h["rows"]:
        assert row["bound"] and row["held"] and row["attached"], row
    # one probe per charted place, and nothing else is bound: the root holds none
    assert h["held_total"] == h["charted_non_root"] == h["bound"], h


def test_gather_pays_a_held_probe_and_leaves_it_on(probe):
    g = probe["GATHER"]
    assert g["success"] and g["released"] is False, g
    assert g["paid"] > 0 and g["banked_after"] == 0, g
    assert g["bound"] and g["held"] and g["attached"], g


def test_gather_with_nothing_banked_does_not_let_a_held_probe_go(probe):
    e = probe["GATHER_EMPTY"]
    assert e["noop"] and e["already"] == "held_by_chart" and not e["released"], e
    assert e["still_bound"], e


def test_reap_with_only_held_probes_refuses_nothing_attended(probe):
    r = probe["REAP_HELD"]
    assert r["success"] is False and r["error"] == "no_active_biomes", r
    assert r["bound_same"], r


def test_reap_pays_every_bank_releases_the_players_probe_and_keeps_the_held_ones(probe):
    r = probe["REAP"]
    assert r["attended"] and r["success"], r
    assert r["held_same"] and r["held_total"] >= 2, r
    assert r["player_probe_released"] and r["player_plot_cleared"], r
    assert r["held_bank_paid"] and r["bank_left"] == 0, r
    assert r["released_count"] == 1, r
    assert r["bound_after"] == r["held_total"], r


def test_the_season_set_is_what_the_player_attended_not_what_the_chart_holds(probe):
    r = probe["REAP"]
    assert r["active"] == [r["village"]], r
    assert r["root"] not in r["active"], r


def test_the_world_is_not_dormant_after_reap(probe):
    assert probe["DORMANT"] == {"dormant": False}


def test_charting_an_attended_register_marks_that_terminal_and_binds_no_second(probe):
    t = probe["TWICE"]
    assert t["charted"] and t["was_player_probe"], t
    assert t["same_terminal"] and t["held"], t
    assert t["bound_post"] == t["bound_pre"], t


def test_save_and_load_bring_the_holds_back_and_a_players_probe_stays_the_players(probe):
    l = probe["LOAD"]
    assert l["saved"], l
    assert len(l["rows"]) >= 3, l
    for row in l["rows"]:
        assert row["bound"] and row["held"] and row["attached"], row
    assert l["player_probe_loaded"] and l["player_probe_not_held"], l


def test_closing_an_inside_lets_its_held_probe_go(probe):
    c = probe["CULL"]
    assert c["closed"] and c["probe_gone"], c
    assert c["had_probe"] and c["bank_paid"], c


def test_the_flag_is_derived_never_saved():
    src = read_source("Core/GameMechanics/Terminal.gd")
    state = src.split("func get_state(")[1].split("\nfunc ")[0]
    assert "held_by_chart" not in state
    assert "held_by_chart" not in read_source("Core/GameState/GameStateSerializer.gd")


def test_the_field_marks_held_plots_and_only_those(tmp_path):
    assert shutil.which("godot") is not None, "godot is not on PATH: this test fails, it does not skip"
    env = dict(os.environ, APPDATA=str(tmp_path), XDG_DATA_HOME=str(tmp_path),
               SW_PROBE_USER_DIR_PREFIX=str(tmp_path), RIG_SKIP_WELCOME="1", SW_CLASSIC_2D="0")
    result = subprocess.run(["godot", "--headless", "--audio-driver", "Dummy", "--fixed-fps", "30",
                             "--script", "tests/chart_held_mark_probe.gd"],
                            cwd=ROOT, capture_output=True, text=True, encoding="utf-8", timeout=300, env=env)
    out = result.stdout + result.stderr
    assert result.returncode == 0, out[-4000:]
    line = [l for l in out.splitlines() if l.startswith("MARK ")]
    assert line, out[-4000:]
    m = json.loads(line[-1][5:])
    assert m["field"], m
    for name in (m["root"], "Village", "StarterForest"):
        assert m[name]["marked_other"] == 0, m
        assert m[name]["marked_held"] == m[name]["held"], m
    # a probe the player attended on a plot the chart does not hold is attended, and wears no mark
    assert m["plain"]["success"] and m["plain"]["attended"] == 1, m
    assert m["plain"]["marked"] == 0, m
    assert m[m["root"]]["held"] > 0, m  # the root holds the register each charted child hangs from


def test_the_held_mark_is_a_glyph_of_the_glyph_language_not_a_word(tmp_path):
    """The mark is the glyph language's verb commit (GlyphLanguage.VERBS), the chart's pin on
    a probe, drawn as a picture: no English word is on the field."""
    verbs = dict(re.findall(r'"(\w+)": "([^"]+)"', read_source("Core/Story/GlyphLanguage.gd").split("const VERBS := {")[1].split("}")[0]))
    glyph = verbs["commit"]
    field = read_source("Core/Visualization/QuantumField3D.gd")
    attention = field.split("func _update_attention_visual", 1)[1].split("\nfunc ", 1)[0]
    assert "GlyphLanguage.VERBS[HELD_MARK_VERB]" in attention and "_pole_sprite(" in attention
    assert '"held"' not in attention and "lbl.text" not in attention
    assert 'HELD_MARK_VERB := "commit"' in field
    assert shutil.which("godot") is not None, "godot is not on PATH: this test fails, it does not skip"
    env = dict(os.environ, APPDATA=str(tmp_path), XDG_DATA_HOME=str(tmp_path),
               SW_PROBE_USER_DIR_PREFIX=str(tmp_path), RIG_SKIP_WELCOME="1", SW_CLASSIC_2D="0")
    result = subprocess.run(["godot", "--headless", "--audio-driver", "Dummy", "--fixed-fps", "30",
                             "--script", "tests/chart_held_mark_probe.gd"],
                            cwd=ROOT, capture_output=True, text=True, encoding="utf-8", timeout=300, env=env)
    out = result.stdout + result.stderr
    assert result.returncode == 0, out[-4000:]
    m = json.loads([l for l in out.splitlines() if l.startswith("MARK ")][-1][5:])
    assert m["glyph_has_picture"], "the glyph has no picture, so the mark would never show: %r" % glyph
    for name in (m["root"], "Village", "StarterForest"):
        if m[name]["marked_held"]:
            assert m[name]["glyphs"] == [glyph], m
            assert m[name]["classes"] == ["Sprite3D"], m
    assert m[m["root"]]["marked_held"] > 0, m
