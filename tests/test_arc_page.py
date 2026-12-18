"""Pins X -> Arc as ONE page of glyph lines grouped by arc (Core/Story/ArcPage.gd,
UI/Overlays/ControlsOverlay.gd). tests/arc_page_smoke.gd builds the page from the compiled arcs
data with a stub quest manager and prints what it draws; here every line goes through the
reference parser in tests/test_glyph_language.py, and the source is held to the rules: no
Charge tab, no old builders, key hints from the keymap.
"""
import json
import re
import shutil
import subprocess

import pytest

from conftest import ROOT, read_source
from test_glyph_language import check_form

SMOKE = "tests/arc_page_smoke.gd"
OVERLAY = "UI/Overlays/ControlsOverlay.gd"


@pytest.fixture(scope="module")
def drawn():
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    r = subprocess.run(["godot", "--headless", "--script", SMOKE], cwd=ROOT, capture_output=True,
                       text=True, encoding="utf-8", timeout=300)
    tail = (r.stdout + r.stderr)[-3000:]
    assert r.returncode == 0, tail
    assert " 0 failed" in r.stdout and "SCRIPT ERROR" not in r.stdout + r.stderr, tail
    return [l[len("ARC_PAGE_LINE "):] for l in r.stdout.splitlines() if l.startswith("ARC_PAGE_LINE ")]


def test_every_line_the_page_prints_parses(drawn):
    assert len(drawn) >= 2, drawn   # the arc's header and its row
    for line in drawn:
        if "  " not in line:   # a section header is a bare scope; give it its light to read it as a form
            line += "  🚦"
        assert check_form(line)["scope"], line


def test_the_first_breath_line_names_the_word_it_wants(drawn):
    row = [l for l in drawn if "StarterForest" in l]
    assert row and "🦅" in row[0] and "🐇" in row[0], drawn


def test_the_page_groups_by_compiled_arc():
    runtime = json.loads(read_source("Core/Quests/data/campaign_runtime.json"))
    arcs = {a["id"]: a for a in runtime["arcs"]}
    local = arcs[runtime["beat_arcs"]["first_breath"]["arc"]]
    assert "first_breath" in local["beats"]
    chapter = arcs[local["parent"]]
    assert chapter["chapter"] == local["chapter"] == "first_taste"
    assert chapter["steps"][1] == [{"arc": "a1_glow"}, {"arc": "a1_milk"}]
    src = read_source("Core/Story/ArcPage.gd")
    assert "CampaignRuntime.arc_of(" in src and "CampaignRuntime.arc(" in src


def test_local_headers_keep_chapter_context_on_every_page(drawn):
    for path in ("First Breath › Raptor", "First Breath › The Second Word",
                 "First Breath › The Empty Cup", "Six Lessons › Out and Back"):
        assert any(line.startswith(f"ledger/{path}@") for line in drawn), path


def test_one_tab_replaces_arc_and_charge():
    overlay = read_source(OVERLAY)
    assert "enum Tab { SELF, STORY, ARC, GUIDE }" in overlay
    for gone in ("_build_arc_body", "_build_charge_body", "_make_arc_row", "_make_charge_row",
                 "Tab.CHARGE", "_charge_rows("):
        assert gone not in overlay, gone
    assert not re.search(r"\b_arc_rows\(", overlay)
    assert "func _build_arc_page" in overlay
    keymap = json.loads(read_source("Core/Campaign/campaign.json"))["guide"]["keymap"]
    ids = [t["id"] for t in keymap["surfaces"]["X"]["tabs"]]
    assert ids == ["self", "arc", "guide", "story"], ids


def test_the_footer_and_key_hints_come_from_the_keymap():
    overlay = read_source(OVERLAY)
    footer = overlay.split("func _make_arc_footer")[1].split("\nfunc ")[0]
    assert "_verb_cue(" in footer
    assert not re.search(r'text = "\[[A-Z]\]', footer), "a footer label spells its key by hand"
    verbs = json.loads(read_source("Core/Campaign/campaign.json"))["guide"]["keymap"]["verbs"]
    assert verbs["dismiss"] == "Q" and verbs["accept"] == "R" and verbs["claim"] == "R"


def test_the_body_comes_from_the_one_text_source_offered_or_held():
    overlay = read_source(OVERLAY)
    detail = overlay.split("func _fill_arc_detail")[1].split("\nfunc ")[0]
    assert "IntroVoice.quest_postcard(q)" in detail and 'card.get("beat"' in detail
    assert detail.count('card.get("beat"') == 1   # one read of the prose, whatever the row's kind
    beat_block = detail.split('card.get("beat"')[1].split("for ask in")[0]
    assert "held" not in beat_block and "kind" not in beat_block, "the prose must not branch on held"


def test_no_text_names_the_retired_charge_tab():
    hits = []
    for rel in ("Core/Campaign/campaign.json", "Core/Quests/PredicateGloss.gd", "Core/Campaign/Guide.gd",
                "UI/Core/UIProgression.gd", "UI/Core/SurfaceRooms.gd"):
        for m in re.finditer(r"(on|to|your) Charge\b|Charge \[U\]|\[U\] Charge|X→U", read_source(rel)):
            hits.append((rel, m.group(0)))
    assert not hits, hits


def test_the_pinned_ledger_forms_in_the_doc_parse():
    doc = read_source("docs/GLYPH_LANGUAGE.md").split("### Pinned ledger forms")[1].split("## 16.")[0]
    blocks = re.findall(r"```\n(.*?)```", doc, re.S)
    lines = [l for b in blocks for l in b.splitlines() if l.strip()]
    assert len(lines) == 4, lines
    for l in lines:
        assert check_form(l)["scope"], l
