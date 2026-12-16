"""Pins Core/Story/GlyphReading.gd, the one per-register record every screen projects.

tests/glyph_reading_smoke.gd drives the module headless with plain values (no boot) and
asserts the rules against GlyphLanguage's own functions. Here the numbers are recomputed
independently from the doc's formulas (docs/GLYPH_LANGUAGE.md section 3, 6 and 8), so a
drift in either side is caught, and the purity check from test_glyph_language.py is
applied to the new file.
"""
import json
import math
import re
import shutil
import subprocess

import pytest

from conftest import ROOT, read_source

SMOKE = "tests/glyph_reading_smoke.gd"
MODULE = "Core/Story/GlyphReading.gd"
EPS = 1e-6


def _godot(script, timeout=300):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    return subprocess.run(["godot", "--headless", "--script", script], cwd=ROOT,
                          capture_output=True, text=True, encoding="utf-8", timeout=timeout)


def h_bits(p):
    if p <= 0 or p >= 1:
        return 0.0
    return -(p * math.log(p) + (1 - p) * math.log(1 - p)) / math.log(2)


def kl_nats(p, q):
    a = min(max(p, EPS), 1 - EPS)
    b = min(max(q, EPS), 1 - EPS)
    return a * math.log(a / b) + (1 - a) * math.log((1 - a) / (1 - b))


@pytest.fixture(scope="module")
def smoke():
    result = _godot(SMOKE)
    tail = (result.stdout + result.stderr)[-3000:]
    assert result.returncode == 0, f"glyph reading smoke failed:\n{tail}"
    assert "Glyph reading smoke:" in result.stdout and " 0 failed" in result.stdout, tail
    assert "SCRIPT ERROR" not in result.stdout + result.stderr, tail
    rows = [json.loads(l[len("READING_CASE "):]) for l in result.stdout.splitlines()
            if l.startswith("READING_CASE ")]
    blocks = [json.loads(l[len("READING_BLOCK "):]) for l in result.stdout.splitlines()
              if l.startswith("READING_BLOCK ")]
    return {**{r["name"]: r for r in rows}, **{"block_" + b["name"]: b for b in blocks}}


def test_smoke_passes_and_covers_the_cases(smoke):
    for name in ("dark_empty", "dark_flag", "north_wins", "south_wins", "tie", "ask_half",
                 "news_same", "news_flip", "news_pole_flip", "news_wobble", "forecast", "target", "ties"):
        assert name in smoke, name


@pytest.mark.parametrize("name", ["dark_empty", "dark_flag", "dark_no_numbers"])
def test_dark_record_has_no_numeric_field(smoke, name):
    out = smoke[name]["out"]
    assert set(out) == {"lit", "poles", "kind", "text"}
    assert out["lit"] is False and out["kind"] == "dark"
    assert out["text"] == "".join(out["poles"]) + "?"
    for v in out.values():
        assert not isinstance(v, (int, float)) or isinstance(v, bool)


def test_pole_and_p_choice_including_the_tie(smoke):
    assert smoke["north_wins"]["out"]["pole"] == "👥"
    assert smoke["south_wins"]["out"]["pole"] == "🍞"
    assert smoke["south_wins"]["out"]["p"] == pytest.approx(0.76)
    tie = smoke["tie"]["out"]
    assert tie["pole"] == "👥" and tie["p"] == pytest.approx(0.5)


def test_ask_is_binary_entropy(smoke):
    assert smoke["ask_half"]["out"]["ask"] == pytest.approx(1.0)
    assert smoke["north_wins"]["out"]["ask"] == pytest.approx(h_bits(0.76))


def test_news_follows_relative_entropy(smoke):
    assert smoke["north_wins"]["out"]["news"] == 1.0, "never shown: everything is news"
    assert smoke["news_same"]["out"]["news"] == pytest.approx(0.0, abs=1e-9)
    flip = smoke["news_flip"]["out"]["news"]
    wobble = smoke["news_wobble"]["out"]["news"]
    assert flip > wobble
    assert wobble == pytest.approx(1 - math.exp(-kl_nats(0.6, 0.5)))
    assert smoke["news_pole_flip"]["out"]["news"] > 0.8
    assert smoke["north_wins"]["out"]["p0"] == pytest.approx(0.76)
    # .9 north shown, now .1 north: the doc's "a certainty breaking, D ~ 1.8"
    assert flip == pytest.approx(1 - math.exp(-kl_nats(0.1, 0.9)))


def test_forecast_propagates_and_is_written_inside_the_brackets(smoke):
    f = smoke["forecast"]["out"]
    assert f["kind"] == "forecast"
    assert f["text"] == "[.6~]🍞"
    assert smoke["north_wins"]["out"]["kind"] == "measured"


def test_target_is_the_poles_forecast(smoke):
    assert smoke["target"]["out"]["target"] == pytest.approx(0.5)
    assert "target" not in smoke["north_wins"]["out"]


def test_ties_are_filtered_at_the_languages_resolution(smoke):
    assert smoke["ties"]["out"]["ties"] == {"q1": 0.5, "q4": 0.0101, "q5": 1.0}


def test_text_is_the_population_form(smoke):
    assert smoke["north_wins"]["out"]["text"] == "[.76]👥"
    assert re.fullmatch(r"\[(?:0|1|\.\d?[1-9])~?\].+", smoke["forecast"]["out"]["text"])


def test_the_reading_module_is_pure():
    src = read_source(MODULE)
    assert src.startswith("extends RefCounted")
    for forbidden in ("get_node", "/root/", "randf", "randi", "Engine.", "signal "):
        assert forbidden not in src, forbidden
    assert "\nvar " not in src, "no module state"
    assert "log(" not in src and "exp(" not in src, "the maths stays in GlyphLanguage"


def test_a_block_reads_its_corners_most_probable_first(smoke):
    from test_glyph_language import check_form
    row = smoke["block_three"]
    out, joint = row["out"], row["joint"]
    assert len(out) == 8
    regs = [["🌾", "🍄"], ["🐺", "🦌"], ["☀", "🌙"]]
    for rec in out:
        i = rec["index"]
        # the first register is the high bit; bit 0 is the north pole
        assert rec["corner"] == [regs[j][(i >> (2 - j)) & 1] for j in range(3)]
        assert rec["p"] == pytest.approx(joint[i])
        assert rec["text"] == "[" + _fmt(joint[i]) + "]|" + "".join(rec["corner"]) + "⟩"
        check_form("spacewheat/Village@4ed9  " + rec["text"])
    assert [r["p"] for r in out] == sorted((r["p"] for r in out), reverse=True)
    assert out[0]["index"] == 4 and out[0]["kind"] == "measured"
    assert sorted(r["index"] for r in out) == list(range(8))


def test_a_block_with_a_dark_register_is_one_record_with_no_number(smoke):
    from test_glyph_language import check_form
    (rec,) = smoke["block_dark_one"]["out"]
    assert set(rec) == {"lit", "corner", "poles", "kind", "text"}
    assert rec["kind"] == "dark" and rec["lit"] is False and rec["corner"] == []
    assert rec["text"] == "👥🍞? 🌾🐑?"
    check_form("spacewheat/Village@4ed9  " + rec["text"].replace("👥🍞? 🌾🐑?", "👥🍞? 🌾🐑?"))
    assert "p" not in rec


def test_a_two_register_block_is_a_degenerate_cube(smoke):
    two = smoke["block_two"]["out"]
    assert len(two) == 4
    assert [r["text"] for r in two] == ["[.5]|👥⚙⟩", "[.25]|🍞⚙⟩", "[.25]|🍞💨⟩", "[0]|👥💨⟩"]


def _fmt(p):
    h = int(round(p * 100))
    return "1" if h >= 100 else "0" if h <= 0 else "." + f"{h:02d}".rstrip("0")
