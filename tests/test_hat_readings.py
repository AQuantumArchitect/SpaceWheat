"""The bottom strip reading: one glyph line of what the worn hat cares about. A booted farm
with one attended and one unattended plot, every hat in turn, read off the real action row."""
import json
import os
import re
import subprocess

import pytest

from conftest import ROOT, godot_or_fail, read_source
from test_glyph_language import SCOPE_RE, check_form, check_line

HATS = ["icon", "merchant", "druid", "operator", "spark", "ace", "captain", "demos"]
FOCUS_HATS = ["captain", "ace", "druid", "spark"]
NUMBER = re.compile(r"\[[0-9.]+\]")


@pytest.fixture(scope="module")
def rows(tmp_path_factory):
    godot_or_fail("hat reading smoke")
    user = str(tmp_path_factory.mktemp("hat_reading"))
    proc = subprocess.run(
        ["godot", "--headless", "--path", str(ROOT), "-s", "tests/hat_reading_smoke.gd"],
        capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=600,
        # A locked hat cannot be worn: the unlock bypass lets every hat be read.
        env=dict(os.environ, APPDATA=user, XDG_DATA_HOME=user, SW_PROBE_USER_DIR_PREFIX=user,
                 RIG_UNLOCK_ALL="1", PYTHONUTF8="1"))
    assert proc.returncode == 0, proc.stdout[-4000:] + proc.stderr[-4000:]
    assert "SCRIPT ERROR" not in proc.stdout + proc.stderr
    out = {}
    for line in proc.stdout.splitlines():
        if line.startswith("HAT_READING "):
            row = json.loads(line[len("HAT_READING "):])
            out[(row["state"], row["hat"])] = row
    assert len(out) == 6 * len(HATS), proc.stdout[-4000:]
    return out


def _parse(sentence):
    """Either reference grammar reads it: a `line` sentence or a `form` block."""
    try:
        return check_line(sentence)
    except ValueError:
        return check_form(sentence)


def test_every_hat_reads_a_line_the_reference_grammar_accepts(rows):
    assert rows[("attended", "captain")]["attended"] == [True, False]
    for state in ("attended", "unattended", "marked"):
        for hat in HATS:
            sentence = rows[(state, hat)]["reading"]
            assert sentence, (state, hat)
            if hat == "operator" and state != "marked":
                # Nothing marked: the graph's name heads the strip and says no more.
                assert SCOPE_RE.match(sentence), (state, sentence)
                continue
            _parse(sentence)


def test_the_attended_focus_reads_a_population(rows):
    for hat in FOCUS_HATS:
        parsed = check_line(rows[("attended", hat)]["reading"])
        assert parsed["scope"].startswith("spacewheat/StarterForest@")
        assert len(parsed["pops"]) == 1 and not parsed["darks"], (hat, parsed)


def test_an_unattended_focus_is_the_dark_pair_and_no_number(rows):
    for hat in FOCUS_HATS:
        sentence = rows[("unattended", hat)]["reading"]
        parsed = check_line(sentence)
        assert not parsed["pops"] and len(parsed["darks"]) == 1, (hat, sentence)
        assert not NUMBER.search(sentence), sentence


def test_nothing_focused_is_the_scope_alone(rows):
    for hat in FOCUS_HATS + ["operator"]:
        assert SCOPE_RE.match(rows[("nothing_focused", hat)]["reading"]), hat


def test_the_operator_reads_its_marks(rows):
    parsed = check_line(rows[("marked", "operator")]["reading"])
    assert len(parsed["pops"]) == 1 and len(parsed["darks"]) == 1, parsed


def test_the_past_reads_the_recorded_number_not_the_live_one(rows):
    live = check_line(rows[("attended", "captain")]["reading"])["pops"]
    for hat in FOCUS_HATS:
        sentence = rows[("past_recorded", hat)]["reading"]
        parsed = check_line(sentence)
        assert len(parsed["pops"]) == 1 and not parsed["darks"], (hat, sentence)
        assert NUMBER.findall(sentence) == ["[.14]"], sentence
        assert parsed["pops"] != live, sentence
    marks = rows[("past_recorded", "operator")]["reading"]
    parsed = check_line(marks)
    assert len(parsed["pops"]) == 1 and len(parsed["darks"]) == 1, marks
    assert NUMBER.findall(marks) == ["[.14]"], marks


def test_a_register_with_no_row_in_the_past_is_dark_though_attended_now(rows):
    assert rows[("past_unrecorded", "captain")]["attended"] == [True, False]
    for hat, count in [(h, 1) for h in FOCUS_HATS] + [("operator", 2)]:
        sentence = rows[("past_unrecorded", hat)]["reading"]
        parsed = check_line(sentence)
        assert not parsed["pops"] and len(parsed["darks"]) == count, (hat, sentence)
        assert not NUMBER.search(sentence), sentence


def test_the_counting_hats_read_a_ledger(rows):
    for hat, ledger in (("icon", "words"), ("merchant", "deals"), ("demos", "story")):
        sentence = rows[("attended", hat)]["reading"]
        parsed = check_form(sentence)
        assert parsed["scope"].startswith("ledger/%s@" % ledger), sentence
        assert [tag for tag, *_ in parsed["clauses"]] == ["counts"], sentence
        assert "?" not in sentence, sentence


def test_switching_hats_changes_the_line_on_the_next_projection(rows):
    said = {hat: rows[("attended", hat)]["reading"] for hat in HATS}
    for before, after in zip(HATS, HATS[1:]):
        if before in FOCUS_HATS and after in FOCUS_HATS:
            continue  # the same reading of the same plot
        assert said[before] != said[after], (before, after)


def test_the_reading_fits_beside_the_chips(rows):
    for key, row in rows.items():
        assert row["drawn_w"] <= row["slot_w"] + 0.5, (key, row)
        assert row["chips_right"] <= row["row_right"] + 0.5 <= row["viewport_w"] + 0.5, (key, row)


def test_every_hat_names_a_reading_and_no_branch_names_a_hat():
    source = read_source("Core/UI/HatReadings.gd")
    for hat in HATS:
        assert '"%s"' % hat not in source
    config = read_source("Core/GameState/ToolConfig.gd")
    named = re.findall(r'"reading": "([a-z]+)"', config)
    assert len(named) == len(HATS)
    for reading in set(named):
        assert '"%s":' % reading in source, reading
