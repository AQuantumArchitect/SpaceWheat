"""The block forms end to end (docs/GLYPH_LANGUAGE.md sections 12 to 16).

Three headless smokes, each recomputed or re-parsed here:
  tests/block_populations_smoke.gd  QuantumComputer.get_block_populations: the joint sums
                                    to 1 and every single-qubit marginal derived from it
                                    equals get_marginal, on a hand-made state and a real
                                    biome booted headless.
  tests/glyph_line_smoke.gd         GlyphLine and GlyphPage: text() is the GlyphLanguage
                                    string, sizes are non-zero, a token's callable fires.
                                    Here every line the page reports through all_text() goes
                                    through the reference parser, and nothing the widget
                                    asks the font to draw is a codepoint the web build lacks.
"""
import json
import shutil
import subprocess
import sys

import pytest

from conftest import ROOT
from test_glyph_language import classify

sys.path.insert(0, str(ROOT / "tools"))
import ui_lint  # noqa: E402


def _godot(script, timeout=300):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    return subprocess.run(["godot", "--headless", "--script", script], cwd=ROOT,
                          capture_output=True, text=True, encoding="utf-8", timeout=timeout)


def _run(script, suite):
    result = _godot(script)
    tail = (result.stdout + result.stderr)[-3000:]
    assert result.returncode == 0, f"{suite} failed:\n{tail}"
    assert f"{suite}:" in result.stdout and " 0 failed" in result.stdout, tail
    assert "SCRIPT ERROR" not in result.stdout + result.stderr, tail
    return result.stdout


def _rows(stdout, prefix):
    return [json.loads(l[len(prefix) + 1:]) for l in stdout.splitlines() if l.startswith(prefix + " ")]


# --- the joint population -------------------------------------------------------------
@pytest.fixture(scope="module")
def block_cases():
    return _rows(_run("tests/block_populations_smoke.gd", "Block populations smoke"), "BLOCK_CASE")


def test_the_joint_sums_to_one_and_reproduces_every_marginal(block_cases):
    assert {c["label"] for c in block_cases} == {"hand", "biome"}
    assert any(len(c["qubits"]) == 3 for c in block_cases if c["label"] == "biome")
    for c in block_cases:
        k = len(c["qubits"])
        joint = c["joint"]
        assert len(joint) == 2 ** k
        assert sum(joint) == pytest.approx(1.0, abs=1e-6), c
        for j, north in enumerate(c["marginal_north"]):
            # register j is bit (k-1-j) of the corner index; bit 0 is the north pole
            derived = sum(p for corner, p in enumerate(joint) if (corner >> (k - 1 - j)) & 1 == 0)
            assert derived == pytest.approx(north, abs=1e-6), (c["label"], c["qubits"], j)


def test_a_two_qubit_block_is_the_marginal_of_the_three_qubit_one(block_cases):
    hand = {tuple(c["qubits"]): c["joint"] for c in block_cases if c["label"] == "hand"}
    three, two = hand[(0, 1, 2)], hand[(0, 1)]
    for c01 in range(4):
        assert two[c01] == pytest.approx(three[c01 * 2] + three[c01 * 2 + 1], abs=1e-9)
    # reordering the list swaps the bit weights
    swapped = hand[(1, 0, 2)]
    for a in range(2):
        for b in range(2):
            for c in range(2):
                assert swapped[(b << 2) | (a << 1) | c] == pytest.approx(three[(a << 2) | (b << 1) | c], abs=1e-9)


# --- the widget -------------------------------------------------------------------------
@pytest.fixture(scope="module")
def line_smoke():
    out = _run("tests/glyph_line_smoke.gd", "Glyph line smoke")
    return {"text": _rows(out, "GLYPHLINE_TEXT"), "runs": _rows(out, "GLYPHLINE_RUNS")[0]}


def test_every_line_the_page_holds_parses_and_round_trips(line_smoke):
    assert len(line_smoke["text"]) >= 20
    seen = set()
    for row in line_smoke["text"]:
        sentence = row["line"] if not row["scope"] else row["scope"] + "  " + row["line"]
        seen.add(classify(sentence))
    assert seen == {"line", "between", "form"}, "the page should hold all three grammars"


def test_the_widget_asks_the_font_only_for_what_the_web_build_has(line_smoke):
    cfg = ui_lint.load_config()
    cps = set()
    for lo, hi in cfg["fonts"]["builtin_ranges"]:
        cps.update(range(int(lo, 0), int(hi, 0) + 1))
    runs = line_smoke["runs"]["font"]
    assert runs
    for run in runs:
        assert ui_lint.missing_codepoints(run, cps, cfg) == [], f"tofu in a font run: {run!r}"


def test_emoji_the_widget_draws_are_in_the_bundled_twemoji_font(line_smoke):
    pytest.importorskip("fontTools")      # the same gate as tests/test_ui_lint.py
    cfg = ui_lint.load_config()
    cps = ui_lint.bundled_codepoints(cfg)
    for g in sorted(set(line_smoke["runs"]["emoji"])):
        assert ui_lint.missing_codepoints(g, cps, cfg) == [], f"tofu emoji: {g!r}"
