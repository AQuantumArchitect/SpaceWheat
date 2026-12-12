"""Verbs as operators: the Q E R F chips and the wallet in glyph tokens.

Core/Story/VerbGlyph.gd writes each ToolConfig verb as a glyph-language form (an operator
`|result⟩⟨ask|` over the selected plot's poles, or just its cost when the verb is not an
operator on the state). UI/Widgets/ActionPreviewRow.gd draws it with GlyphLine; the cost is
the one the projection carries (ActionCostRuntime), so what is shown is what is charged.

  tests/verb_glyph_smoke.gd   VerbGlyph over every verb ToolConfig carries, no boot
  tests/verb_chip_probe.gd    a booted biome: every chip of every hat and mode, drawn by the
                              real ActionPreviewRow, with and without a selected plot; real
                              presses for the charge; the wallet
Every chip string goes through the reference parser of tests/test_glyph_language.py.
"""
import json
import os
import re
import shutil
import subprocess

import pytest

from conftest import ROOT, read_source
from test_glyph_language import check_form, parse_form

SMOKE = "tests/verb_glyph_smoke.gd"
PROBE = "tests/verb_chip_probe.gd"

# Today's chip, for the width report: the icon lane + label + a 74px cost lane with its gap
# (UI/Widgets/ActionPreviewRow.gd before this change). Measured at font 15.
OLD_ICON_LANE = 44.0
OLD_COST_LANE = 90.0


def _godot(script, env, timeout=300):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    return subprocess.run(["godot", "--headless", "--script", script], cwd=ROOT, env=env,
                          capture_output=True, text=True, encoding="utf-8", timeout=timeout)


def _rows(out, prefix):
    return [json.loads(l[len(prefix) + 1:]) for l in out.splitlines() if l.startswith(prefix + " ")]


@pytest.fixture(scope="module")
def smoke(tmp_path_factory):
    user = str(tmp_path_factory.mktemp("verb_glyph"))
    env = dict(os.environ, APPDATA=user, XDG_DATA_HOME=user, PYTHONUTF8="1")
    r = _godot(SMOKE, env, 120)
    out = r.stdout + r.stderr
    assert "SCRIPT ERROR" not in out and "VERB_GLYPH_DONE" in out, out[-3000:]
    return _rows(out, "VERB_GLYPH")


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    user = str(tmp_path_factory.mktemp("verb_chip"))
    env = dict(os.environ, APPDATA=user, XDG_DATA_HOME=user, SW_PROBE_USER_DIR_PREFIX=user,
               RIG_UNLOCK_ALL="1", PYTHONUTF8="1")
    r = _godot(PROBE, env, 400)
    out = r.stdout + r.stderr
    assert r.returncode == 0 and "SCRIPT ERROR" not in out and "Parse Error" not in out, out[-4000:]
    rows = _rows(out, "VERB_CHIP")
    assert rows, out[-3000:]
    return {
        "chips": rows,
        "null": _rows(out, "VERB_CHIP_NULL")[0],
        "charges": {c["verb"]: c for c in _rows(out, "VERB_CHIP_CHARGE")},
        "f": _rows(out, "VERB_CHIP_F")[0],
        "dynamic": {d["verb"]: d for d in _rows(out, "VERB_CHIP_DYNAMIC")[0]},
        "wallet": _rows(out, "VERB_CHIP_WALLET")[0],
        "font": _rows(out, "VERB_CHIP_FONT")[0],
    }


def tool_config_verbs_from_source():
    src = read_source("Core/GameState/ToolConfig.gd")
    return set(re.findall(r'"(?:action|shift_action|ctrl_shift_action)":\s*"([^"]*)"', src))


# --- the table --------------------------------------------------------------------

def test_every_toolconfig_verb_has_an_entry(smoke):
    """A verb added to ToolConfig with no VerbGlyph entry fails here."""
    seen = {r["verb"] for r in smoke}
    assert seen == tool_config_verbs_from_source(), "VerbGlyph.tool_config_verbs() misses a ToolConfig verb"
    missing = [r["verb"] for r in smoke if not r["has_entry"]]
    assert not missing, f"ToolConfig verbs with no VerbGlyph.TABLE entry: {missing}"


def test_the_operator_verbs_are_the_ones_that_act_on_the_register(smoke):
    ops = {r["verb"] for r in smoke if r["operator"]}
    assert ops == {"measure", "pop", "hadamard", "rotate_up", "rotate_down",
                   "spark_north", "spark_south", "pump", "drain"}


def test_operator_verbs_write_an_operator_and_the_others_write_none(smoke):
    for r in smoke:
        if r["operator"]:
            assert r["poles"].startswith("|") and "⟩⟨" in r["poles"], r
        else:
            assert r["poles"] == "" and r["null"] == "" and r["banked"] == "", r


def test_every_chip_string_parses_with_the_reference_parser(smoke):
    for r in smoke:
        for key in ("poles", "null", "banked", "line", "line_null", "line_free"):
            if r[key]:
                p = check_form(r[key])
                tags = [c[0] for c in p["clauses"]]
                assert p["scope"] == "", r
                assert set(tags) <= {"operator", "counts"}, (r["verb"], key, tags)
        if r["operator"]:
            assert parse_form(r["poles"])["clauses"][0][0] == "operator"
            assert parse_form(r["line"])["clauses"][1][0] == "counts"


def test_a_cost_follows_its_operator_and_a_free_verb_has_none(smoke):
    for r in smoke:
        if r["operator"]:
            assert r["line"] == r["poles"] + "  🍞×1 🧺×2"
            assert r["line_free"] == r["poles"]
        else:
            assert r["line"] == "🍞×1 🧺×2" and r["line_free"] == ""


def test_with_no_plot_selected_the_plot_verbs_read_unavailable_over_unknown_poles(smoke):
    for r in smoke:
        assert r["unavailable_plot"] is False
        assert r["unavailable_null"] == r["plot"], r["verb"]
        if r["operator"]:
            assert "❓" in r["null"] and "?" not in r["null"].replace("×?", ""), r
            assert "🌾" not in r["null"] and "🐺" not in r["null"]
    for v in ("measure", "pop", "hadamard", "rotate_up", "rotate_down", "spark_north",
              "spark_south", "pump", "drain"):
        assert next(r for r in smoke if r["verb"] == v)["unavailable_null"] is True


def test_the_spellings(smoke):
    by = {r["verb"]: r for r in smoke}
    assert by["measure"]["poles"] == "|🌾 🐺⟩⟨🌾 🐺|"        # either projector: Born draws the outcome
    assert by["hadamard"]["poles"] == "|🌾 🐺⟩⟨🌾|"           # a pole in, both poles out
    assert by["rotate_up"]["poles"] == "|🌾⟩⟨🐺|"             # the edge toward north
    assert by["rotate_down"]["poles"] == "|🐺⟩⟨🌾|"           # the edge toward south
    assert by["spark_north"]["poles"] == by["pump"]["poles"] == by["rotate_up"]["poles"]
    assert by["spark_south"]["poles"] == by["drain"]["poles"] == by["rotate_down"]["poles"]
    assert by["pop"]["poles"] == "|🌾×? 🐺×?⟩⟨🌾 🐺|"          # nothing banked: the yield is dark
    assert by["pop"]["banked"] == "|🐺×3⟩⟨🐺|"                # banked: the yield is exact


# --- the drawn chips ---------------------------------------------------------------

def _plain(glyph_text):
    """The chip's drawn text less the '-' mark that says the counts are spent."""
    return glyph_text.replace("-", "")


def test_every_drawn_chip_text_parses(probe):
    for c in probe["chips"]:
        t = _plain(c["glyph"])
        if t:
            check_form(t)


def test_shown_cost_is_the_quoted_cost_for_every_chip(probe):
    """Every chip of every hat and mode, with and without a plot: the counts drawn are the
    ActionCostRuntime quote for the chip's action and target, unit for unit."""
    for c in probe["chips"]:
        quoted = {k: int(round(v)) for k, v in c["quoted"].items() if int(round(v)) > 0}
        shown = {e: int(n) for e, n in c["counts"]}
        if c["action"] and c["action"] not in ("remove_icon", "inject_icon"):
            assert shown == quoted == {k: int(v) for k, v in c["cost"].items() if v}, c
        else:
            assert shown == {k: int(v) for k, v in c["cost"].items() if v}, c
        assert [n for _, n in c["counts"]] == [str(v) for v in shown.values()]


def test_fixed_cost_verbs_charge_what_the_chip_shows(probe):
    for verb, spent_key in (("attend", "🍞"), ("measure", "👥")):
        ch = probe["charges"][verb]
        assert ch["shown"] == {spent_key: 1}
        assert ch["spent"] == ch["shown"], ch


def test_dynamic_cost_verbs_charge_what_the_chip_shows_in_a_live_state(probe):
    live = {v: d for v, d in probe["dynamic"].items() if d["shown"]}
    assert {"spark_north", "spark_south", "drain"} <= set(live), probe["dynamic"]
    for verb, d in live.items():
        assert d["shown"] == d["quoted"] == d["spent"], (verb, d)
        assert not d["disabled"]
    # a priced operator chip draws the operator and then the spent counts
    assert live["drain"]["glyph"].startswith("|") and "×" in live["drain"]["glyph"]


def test_the_F_chip_differs_between_Ace_and_Icon_and_each_names_what_it_does(probe):
    f = probe["f"]
    before, after, icon = f["ace_before"], f["ace_after"], f["icon"]
    assert before["action"] == "attend" and "Attend" in before["label"]
    assert before["counts"] == [["🍞", "1"]] and before["glyph"] == "-🍞×1"
    assert after["action"] == "fast_forward" and "Fast-Fwd" in after["label"]
    assert icon["action"] == "toggle_berry_track" and "Track" in icon["label"]
    assert icon["counts"] == [] and icon["glyph"] == ""
    assert before["label"] != icon["label"] and before["glyph"] != icon["glyph"]


def test_null_focus_shows_the_plot_verbs_unavailable(probe):
    assert probe["null"]["focused"] is False
    plot_verbs = {"measure", "pop", "hadamard", "rotate_up", "rotate_down"}
    seen = set()
    for c in probe["chips"]:
        if c["action"] in plot_verbs:
            if c["state"] == "null":
                seen.add(c["action"])
                assert "❓" in c["glyph"] and c["glyph_alpha"] < 1.0, c
                assert c["poles"] == [], c
            else:
                assert "❓" not in c["glyph"] and c["glyph_alpha"] == 1.0, c
                assert len(c["poles"]) == 2, c
    assert seen == plot_verbs


def test_chip_widths_against_todays_chip(probe, capsys):
    """Prints each operator chip's minimum width (the glyph lane the chip must give up) against
    today's chip. The glyph lane replaces the old 74px cost lane."""
    rows = {}
    for c in probe["chips"]:
        if c["state"] != "plot":
            continue
        sc = c["scale"]   # the headless viewport scales the UI; report at scale 1
        new = 44.0 + (c["label_w"] + (c["glyph_w"] + 16.0 * sc if c["glyph_w"] else 0.0)) / sc
        old = 44.0 + c["label_w"] / sc + (OLD_COST_LANE if c["cost"] else 0.0)
        key = (c["action"] or c["label"], c["frame"])
        rows[key] = (new, old, c["glyph_w"] / sc, c["glyph"])
    with capsys.disabled():
        print("\nCHIP WIDTHS (min px: new, today; glyph lane):")
        for (action, frame), (new, old, gw, g) in sorted(rows.items(), key=lambda kv: -kv[1][0])[:14]:
            print(f"  {frame:9} {action:24} new {new:6.0f}  today {old:6.0f}  glyph {gw:5.0f}  {g}")
        widest = max(rows.values(), key=lambda v: v[0])
        print(f"  widest new {widest[0]:.0f} vs today's widest {max(v[1] for v in rows.values()):.0f}")
    assert max(v[2] for v in rows.values()) < 200.0


def test_wallet_draws_each_resource_as_a_count_token(probe):
    w = probe["wallet"]
    assert w["entries"]
    for e in w["entries"]:
        assert e["text"] == f"{e['emoji']}×{e['units']}"
        assert e["visible"] == (e["units"] > 0)
        assert re.match(r"^.+×[0-9]+$", e["text"])
        check_form(e["text"])
    assert w["snapshot"] == {e["emoji"]: e["units"] for e in w["entries"] if e["units"] > 0}


def test_wallet_token_fits_the_strip(probe, capsys):
    w = probe["wallet"]
    tallest = max(e["min"][1] for e in w["entries"])
    free = w["entries"][0]["free_h"]
    with capsys.disabled():
        print(f"\nWALLET: token {tallest:.0f}px tall in a {free:.0f}px free strip (band {w['band']:.0f})")
    assert tallest <= free


# --- the source -------------------------------------------------------------------

def test_the_chip_row_and_the_wallet_draw_with_glyphline_and_keep_the_cost_authority():
    row = read_source("UI/Widgets/ActionPreviewRow.gd")
    assert "GlyphLine" in row and "VerbGlyph" in row
    assert "EconomyConstants" not in row and "ActionCostRuntime" not in row
    assert "EmojiDisplay" not in row and "_build_cost_entries" not in row
    wallet = read_source("UI/Widgets/ResourcePanel.gd")
    assert "GlyphLine" in wallet and "KIND_COUNT" in wallet and "EmojiDisplay" not in wallet
    lines = read_source("Core/Story/VerbGlyph.gd").splitlines()
    glyph = " ".join(l for l in lines if not l.lstrip().startswith("#"))
    for banned in ("ActionCostRuntime", "EconomyConstants", "get_action_cost"):
        assert banned not in glyph, "VerbGlyph holds no cost table: the cost is handed in"


def test_the_projection_table_registers_the_chip_row_and_the_wallet():
    src = read_source("Core/Story/ProjectionTable.gd")
    assert '"action_chips"' in src and '"wallet"' in src
    assert "UI/Widgets/ActionPreviewRow.gd" in src and "UI/Widgets/ResourcePanel.gd" in src
