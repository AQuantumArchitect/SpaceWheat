"""Pins Core/Story/ChargeGlyph.gd: one predicate and its live reading as one line of the
glyph language (docs/design/ARC_CHARGE_STRUCTURE.md section 3).

tests/charge_glyph_smoke.gd writes every one of the 35 predicate types the campaign's charges
use three ways (met, unmet, dark). Here each glyph line goes through the reference parser in
tests/test_glyph_language.py (the block forms), the dark ones are checked for `?` where a number
would be (unmeasured is dark, never zero), and the five prose types are pinned as prose.
"""
import json
import re
import shutil
import subprocess

import pytest

from conftest import ROOT, read_source
from test_glyph_language import check_form

SMOKE = "tests/charge_glyph_smoke.gd"
MODULE = "Core/Story/ChargeGlyph.gd"
# the five receipts, and the twelve readings the language has no pinned form for
PROSE = {"active_biome_is", "story_flag_any", "spinor_read", "wilson_survived_flip",
         "winding_changed_uncut", "coherence_fell", "coherence_at_least", "purity_at_most",
         "soul_purity_gte", "mutual_information_at_least", "biome_spectral_gap_gte",
         "biome_spectral_gap_lte", "berry_total_phase_gte", "standing_gte", "atom_count_gte",
         "atom_diversity_gte", "gate_order"}
# structure, not a reading: no number to go dark, but the light is bare when the reading is missing
STRUCTURAL = {"biome_evolving", "icon_incorporated"}


@pytest.fixture(scope="module")
def rows():
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    r = subprocess.run(["godot", "--headless", "--script", SMOKE], cwd=ROOT, capture_output=True,
                       text=True, encoding="utf-8", timeout=300)
    tail = (r.stdout + r.stderr)[-3000:]
    assert r.returncode == 0, tail
    assert " 0 failed" in r.stdout and "SCRIPT ERROR" not in r.stdout + r.stderr, tail
    return [json.loads(l[len("CHARGE_LINE "):]) for l in r.stdout.splitlines() if l.startswith("CHARGE_LINE ")]


def _types_in_module():
    src = read_source(MODULE).split("const FORMS := {")[1].split("\n}\n")[0]
    return set(re.findall(r'^\t"([a-z_0-9]+)":\s+\{"form"', src, re.M))


def test_the_table_lists_all_35_types_and_the_five_prose_ones():
    types = _types_in_module()
    assert len(types) == 35, len(types)
    src = read_source(MODULE)
    prose = set(re.findall(r'"([a-z_]+)",?\s+#', src.split("const PROSE_TYPES := [")[1].split("]")[0]))
    assert prose == PROSE
    for t in PROSE:
        assert re.search(r'"%s":\s+\{"form": "prose"' % t, src), t


def test_every_type_is_written_met_unmet_and_dark(rows):
    by = {}
    for r in rows:
        by.setdefault(r["type"], set()).add(r["case"])
    assert set(by) == _types_in_module()
    assert all(c == {"met", "unmet", "dark"} for c in by.values()), by


def test_every_glyph_line_parses_and_round_trips_with_the_reference_parser(rows):
    glyph = [r for r in rows if r["form"] == "glyph"]
    assert len(glyph) == 20 * 3, len(glyph)   # 18 glyph types; gate_sequence_contains has three samples (measure, spark, hadamard)
    for r in glyph:
        assert r["type"] not in PROSE
        p = check_form(r["sentence"])
        assert p["scope"], r["sentence"]


def test_the_light_is_green_red_or_dark(rows):
    for r in rows:
        if r["form"] != "glyph":
            continue
        s = r["sentence"]
        want = {"met": "🚦✅", "unmet": "🚦❌"}.get(r["case"], "🚦")
        assert s.endswith(want), s
        if r["case"] == "dark":
            assert not s.endswith("🚦✅") and not s.endswith("🚦❌"), s


def test_a_dark_reading_is_a_question_mark_never_zero(rows):
    for r in rows:
        if r["form"] != "glyph" or r["case"] != "dark" or r["type"] in STRUCTURAL:
            continue
        s = r["sentence"]
        assert "?" in s, s
        # the reading side is the part before the first ≥ / ≤ of a count line, or the `now` of a threshold
        if " now " in s:
            assert re.search(r"now \S+\?", s), s
            assert not re.search(r"now \[", s), s
        elif re.search(r" [≥≤] ", s):
            first = re.split(r" [≥≤] ", s.split("  ", 1)[1])[0]
            assert re.search(r"(^|\s)\?\S", first), s  # a dark count: ?🍓
    for r in rows:
        if r["case"] == "dark" and r["form"] == "glyph":
            assert not re.search(r"\[0\]\|", r["sentence"]), r["sentence"]


def test_met_and_unmet_lines_carry_numbers_not_question_marks(rows):
    for r in rows:
        if r["form"] == "glyph" and r["case"] in ("met", "unmet") and r["type"] not in {"atom_in_biome"}:
            assert not re.search(r"(^|\s)\?\S", r["sentence"]) and " now " not in r["sentence"] or re.search(r"now \[", r["sentence"]), r["sentence"]


def test_the_prose_types_are_written_as_their_gloss_and_marked_prose(rows):
    prose = [r for r in rows if r["type"] in PROSE]
    assert {r["type"] for r in prose} == PROSE and len(prose) == 18 * 3
    for r in prose:
        assert r["form"] == "prose" and r["scope"] == "" and r["sentence"].strip()
        with pytest.raises(ValueError):
            check_form(r["sentence"])


def test_first_breath_names_the_word_it_asks_for(rows):
    for r in rows:
        if r["type"] == "icon_incorporated":
            assert "🦅" in r["sentence"] and "🐇" in r["sentence"] and "✨" in r["sentence"], r["sentence"]
            assert r["scope"].startswith("spacewheat/StarterForest@")


def test_the_module_is_pure_in_its_line_function():
    src = read_source(MODULE)
    line = src.split("static func line(")[1].split("\nstatic func _num(")[0]
    for needle in ("get_node", "/root/", "randf", "randi", "Engine.", "OS."):
        assert needle not in line, needle
    assert "\nvar " not in src.split("# --- the live reading")[0], "ChargeGlyph holds no state"
