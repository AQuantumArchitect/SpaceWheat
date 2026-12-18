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
    env = dict(os.environ, APPDATA=user, XDG_DATA_HOME=user, SW_PROBE_USER_DIR_PREFIX=user, PYTHONUTF8="1")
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
        "time": _rows(out, "VERB_CHIP_TIME")[0],
        "dynamic": {d["verb"]: d for d in _rows(out, "VERB_CHIP_DYNAMIC")[0]},
        "wallet": _rows(out, "VERB_CHIP_WALLET")[0],
        "font": _rows(out, "VERB_CHIP_FONT")[0],
        "geom": _rows(out, "VERB_CHIP_GEOM")[0],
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
            assert r["line"] == r["poles"] + "  1🍞 2🧺"
            assert r["line_free"] == r["poles"]
        else:
            assert r["line"] == "1🍞 2🧺" and r["line_free"] == ""


def test_with_no_plot_selected_the_plot_verbs_read_unavailable_over_unknown_poles(smoke):
    for r in smoke:
        assert r["unavailable_plot"] is False
        assert r["unavailable_null"] == r["plot"], r["verb"]
        if r["operator"]:
            assert "❓" in r["null"] and "?" not in r["null"].replace("?❓", ""), r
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
    assert by["pop"]["poles"] == "|?🌾 ?🐺⟩⟨🌾 🐺|"          # nothing banked: the yield is dark
    assert by["pop"]["banked"] == "|3🐺⟩⟨🐺|"                # banked: the yield is exact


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
    target quote, unit for unit. Travel and initial playback bypass the cost board."""
    for c in probe["chips"]:
        quoted = {k: int(round(v)) for k, v in c["quoted"].items() if int(round(v)) > 0}
        # The sweep runs before the first Forward press. Only a live repeat
        # incurs the scheduled skip price, checked against the wallet below.
        if c["action"] in ("discover_biome", "forecast_biome_discovery", "fast_forward"):
            quoted = {}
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
    assert live["drain"]["glyph"].startswith("|") and re.search(r"-[0-9]", live["drain"]["glyph"])


def test_the_F_chip_is_attend_on_the_Captain_fast_forward_on_the_Ace_and_track_on_the_Icon(probe):
    f = probe["f"]
    before, after, ace, icon = f["captain_before"], f["captain_after"], f["ace"], f["icon"]
    assert before["action"] == "attend" and "Attend" in before["label"]
    assert before["counts"] == [["🍞", "1"]] and before["glyph"] == "-1🍞"
    # An attended plot keeps the Attend chip: attending again is a free no-op, so the
    # chip is honest; its hint says where the plot goes next.
    assert after["action"] == "attend" and "Attend" in after["label"]
    assert after["counts"] == [] and after["cost"] == {}
    assert ace["action"] == "fast_forward" and "Forward" in ace["label"]
    assert ace["counts"] == [] and ace["glyph"] == ""
    assert icon["action"] == "toggle_berry_track" and "Track" in icon["label"]
    assert icon["counts"] == [] and icon["glyph"] == ""
    assert len({before["label"], ace["label"], icon["label"]}) == 3


def test_forward_only_charges_on_a_repeated_live_press(probe):
    first, repeat, pause, resume = probe["time"]
    assert pause["action"] == "pause"
    for press in (first, pause, resume):
        assert press["cost"] == {} and press["glyph"] == "" and press["spent"] == 0, press
    assert first["action"] == repeat["action"] == resume["action"] == "fast_forward"
    assert repeat["cost"] == repeat["quoted"] == {"🍞": 1}
    assert repeat["glyph"] == "-1🍞" and repeat["spent"] == 1, repeat


def test_chart_and_up_are_free_captain_actions(probe):
    for key, action, label in (("R", "discover_biome", "Chart"), ("E", "forecast_biome_discovery", "Up")):
        chips = [c for c in probe["chips"] if c["frame"] == "captain" and c["key"] == key
                 and (key == "E" or c["mode"] == "tending")]
        assert {c["state"] for c in chips} == {"null", "plot"}
        for chip in chips:
            assert chip["action"] == action and label in chip["label"], chip
            assert chip["cost"] == {} and chip["glyph"] == "", chip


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


def _needed_width(c):
    """The width a two-line chip needs: the wider of its name line and its glyph line."""
    name = c["label_text_w"] + c["label_lane_left"] + 8.0
    glyph = c["glyph_w"] + 12.0 if c["glyph_w"] else 0.0
    return max(name, glyph)


def test_no_chip_is_ellipsized_at_1280x720_in_any_hat_or_mode(probe):
    assert probe["geom"]["viewport"] == [1280, 720]
    for c in probe["chips"]:
        assert c["label_text_w"] <= c["label_box_w"] + 0.5, (c["frame"], c["mode"], c["label"], c["label_text_w"], c["label_box_w"])
        assert c["glyph_w"] <= c["chip_w"], c


def test_the_four_chips_fit_the_row_in_every_hat_and_mode(probe, capsys):
    """Summed minimum width of Q E R F against the width the row really has at 1280x720."""
    geom = probe["geom"]
    row_w = geom["rects"]["row"][2] - 3 * 6.0     # the row's own width less its three separations
    table = {}
    for c in probe["chips"]:
        if c["state"] == "plot":
            table.setdefault((c["frame"], c["mode"]), {})[c["key"]] = _needed_width(c)
    with capsys.disabled():
        print(f"ROW WIDTHS at 1280x720 (row {geom['rects']['row'][2]:.0f}px, {row_w:.0f}px for chips; chip {geom['chips'][0][2]:.0f}px each):")
        for (frame, mode), keys in table.items():
            total = sum(keys.values())
            print(f"  {frame:9} {mode:8} sum {total:5.0f}  widest {max(keys.values()):4.0f}  of {row_w:.0f}")
    for (frame, mode), keys in table.items():
        assert sum(keys.values()) <= row_w, (frame, mode, keys)
        assert max(keys.values()) <= geom["chips"][0][2], (frame, mode, keys)
        assert max(keys.values()) <= 245.0, (frame, mode, keys)   # about today's widest chip, 238


def test_the_taller_chips_overlap_nothing_at_1280x720(probe):
    g = probe["geom"]
    row = g["rects"]["row"]
    assert row[1] + row[3] <= g["viewport"][1]
    for x, y, w, h in g["chips"]:
        assert y >= row[1] and y + h <= row[1] + row[3] + 0.5
        assert x >= row[0] and x + w <= row[0] + row[2] + 0.5
        assert y >= g["drawn_bottom"]["tools"], "a chip rides up into the hat row above it"
    assert g["row_h"] == 72.0, "the row keeps its height; the chips grew inside it"


def test_wallet_tokens_fit_the_strip_at_1280x720(probe, capsys):
    g = probe["geom"]
    w = probe["wallet"]
    strip = g["rects"]["wallet"]
    free = w["entries"][0]["free_h"]
    with capsys.disabled():
        print(f"WALLET at 1280x720: token {g['wallet_min_h']:.0f}px tall in a {free:.0f}px free strip (panel {strip[3]:.0f}px)")
    assert g["wallet_min_h"] <= free
    for x, y, bw, bh in g["wallet_boxes"]:
        assert y >= strip[3] - free - 0.5 and y + bh <= strip[1] + strip[3] + 0.5
        assert x + bw <= strip[0] + strip[2]


def test_wallet_draws_each_resource_as_a_count_token(probe):
    w = probe["wallet"]
    assert w["entries"]
    for e in w["entries"]:
        assert e["text"] == f"{e['units']}{e['emoji']}"
        assert e["visible"] == (e["units"] > 0)
        assert re.match(r"^[0-9]+.+$", e["text"])
        check_form(e["text"])
    assert w["snapshot"] == {e["emoji"]: e["units"] for e in w["entries"] if e["units"] > 0}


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
