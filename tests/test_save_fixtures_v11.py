"""Version 11 save fixtures: what a struck dark plot and a legacy measured terminal hold,
and what this tree loads them as TODAY.

tests/fixtures/v11_struck_dark.tres  was played: a headless rig struck plot G on TheDemos
    (Ace: attend, strike) and wrote the save. The plot is dark and still holds its probe
    and its bank. Regenerate with tests/fixtures/make_v11_save_fixtures.py.
tests/fixtures/v11_legacy_measured.tres  was CONSTRUCTED by editing a copy of the first
    (make_legacy_copy in the same script): the struck plot's ghost, bank and lit flag are
    dropped and its outcome is written as measured_outcome / measured_probability, the
    legacy measured snapshot (is_measured true on load). It still declares version 11.

The load results asserted below are today's: stage 1a of the instrument rework
(one attention state) changes them on purpose, and this test is then restated.
"""
import os
import re
import shutil
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
FIX = ROOT / "tests" / "fixtures"
STRUCK = FIX / "v11_struck_dark.tres"
LEGACY = FIX / "v11_legacy_measured.tres"

LONG = pytest.mark.skipif(os.environ.get("SW_SKIP_LONG") == "1", reason="SW_SKIP_LONG=1")


def _first_plot(path: Path) -> str:
    s = path.read_text(encoding="utf-8")
    body = s.split("plots = Array[Dictionary]([{", 1)[1]
    return body.split("\n}, {", 1)[0]


def _declared_version(path: Path) -> int:
    return int(re.search(r"^save_version = (\d+)$", path.read_text(encoding="utf-8"), re.M).group(1))


def test_the_struck_fixture_holds_a_dark_probe_with_a_bank():
    assert _declared_version(STRUCK) == _current_save_version()
    p = _first_plot(STRUCK)
    assert '"is_planted": true' in p and '"lit": false' in p
    assert '"strikes": [{' in p
    assert '"has_been_measured": true' in p and '"measured_outcome"' not in p


def test_the_legacy_fixture_holds_a_measured_snapshot_and_no_bank():
    assert _declared_version(LEGACY) == _current_save_version()
    p = _first_plot(LEGACY)
    assert '"is_planted": true' in p and '"has_been_measured": true' in p
    assert '"measured_outcome"' in p and '"measured_probability"' in p
    assert '"strikes"' not in p and '"lit"' not in p


def _current_save_version() -> int:
    src = (ROOT / "Core" / "GameState" / "GameState.gd").read_text(encoding="utf-8")
    return int(re.search(r"const CURRENT_SAVE_VERSION := (\d+)", src).group(1))


def _boot_and_load(rig_boot, fixture: Path):
    rig, _proc = rig_boot(prefix="sw_fixture_load_", scenario_id="demos_normal",
                          display_mode="headless", allow_resource_injection=False,
                          listener_stdout="null", rig_log_profile="quiet",
                          extra_env={"RIG_UNLOCK_ALL": "0", "RIG_QUEUE_POLL_MS": "60"},
                          sentinel_timeout_s=240.0)
    r = rig.run_turn(1, "load_game_path", path=str(fixture), timeout_s=120)
    assert r.get("loaded"), r
    terms = rig.run_turn(2, "terminal_state", timeout_s=60)["terminals"]
    return {tuple(t["pos"]): t for t in terms}


def _bank_from_file(path: Path):
    p = _first_plot(path)
    m = re.search(r'"strikes": \[\{\n"amount": (\d+),\n"probability": ([0-9.]+),\n"resource": "([^"]+)"', p)
    return {"amount": int(m.group(1)), "probability": float(m.group(2)), "resource": m.group(3)}


@LONG
def test_struck_dark_plot_loads_today_bound_dark_with_its_bank(rig_boot):
    terms = _boot_and_load(rig_boot, STRUCK)
    t = terms[(0, 0)]
    # TODAY (before stage 1a): the probe is still bound, the plot is dark, the bank is kept,
    # and the terminal is not "measured" (a strike banks and remembers; it does not freeze).
    assert t["bound"] is True
    assert t["lit"] is False
    assert t["is_measured"] is False
    want = _bank_from_file(STRUCK)
    assert len(t["strikes"]) == 1
    got = t["strikes"][0]
    assert got["amount"] == want["amount"] and got["resource"] == want["resource"]
    assert got["probability"] == pytest.approx(want["probability"])


@LONG
def test_legacy_measured_terminal_loads_today_as_measured_and_lit_with_no_bank(rig_boot):
    terms = _boot_and_load(rig_boot, LEGACY)
    t = terms[(0, 0)]
    p = _first_plot(LEGACY)
    outcome = re.search(r'"measured_outcome": "([^"]+)"', p).group(1)
    prob = float(re.search(r'"measured_probability": ([0-9.]+)', p).group(1))
    # TODAY (before stage 1a): a legacy measured snapshot loads as a bound, MEASURED terminal
    # (is_measured true, outcome and probability kept), lit (a pre-attention save carries no
    # flag, so the probe is lit), and holds no bank.
    assert t["bound"] is True
    assert t["is_measured"] is True
    assert t["measured_outcome"] == outcome
    assert t["measured_probability"] == pytest.approx(prob)
    assert t["lit"] is True
    assert t["strikes"] == []
