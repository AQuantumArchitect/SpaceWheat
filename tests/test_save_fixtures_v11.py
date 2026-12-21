"""Version 11 save fixtures: what a struck dark plot and a legacy measured terminal hold,
and what this tree loads them as (one attention state: attended, with a bank).

tests/fixtures/v11_struck_dark.tres  was played: a headless rig struck plot G on TheDemos
    (Ace: attend, strike) and wrote the save. The plot is dark and still holds its probe
    and its bank. Regenerate with tests/fixtures/make_v11_save_fixtures.py.
tests/fixtures/v11_legacy_measured.tres  was CONSTRUCTED by editing a copy of the first
    (make_legacy_copy in the same script): the struck plot's ghost, bank and lit flag are
    dropped and its outcome is written as measured_outcome / measured_probability, the
    legacy measured snapshot (is_measured true on load). It still declares version 11.

Stage 1a of the instrument rework (one attention state) changed the load results on
purpose; the fixtures themselves are the version 11 files, not regenerated. The loader
ignores the legacy lit and has_been_measured keys, and turns measured_outcome and
measured_probability on a bound plot into a one-entry bank. Neither read is gated on the
save version. The save version has since moved to 12 (the world tree), so these files load
through the explicit version 11 branch of the serializer, and a probe is found by its biome
and register, not by its row: plots restore onto the row their biome has now.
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
    assert _declared_version(STRUCK) == 11  # a version 11 file, loaded through the v11 branch
    p = _first_plot(STRUCK)
    assert '"is_planted": true' in p and '"lit": false' in p
    assert '"strikes": [{' in p
    assert '"has_been_measured": true' in p and '"measured_outcome"' not in p


def test_the_legacy_fixture_holds_a_measured_snapshot_and_no_bank():
    assert _declared_version(LEGACY) == 11
    p = _first_plot(LEGACY)
    assert '"is_planted": true' in p and '"has_been_measured": true' in p
    assert '"measured_outcome"' in p and '"measured_probability"' in p
    assert '"strikes"' not in p and '"lit"' not in p


def test_the_fixtures_are_the_version_the_loader_still_reads():
    # The loader reads the floor up to the current version; these two files are the floor.
    assert _declared_version(STRUCK) == _declared_version(LEGACY) == 11
    assert 11 <= _current_save_version()


def _current_save_version() -> int:
    src = (ROOT / "Core" / "GameState" / "GameState.gd").read_text(encoding="utf-8")
    return int(re.search(r"const CURRENT_SAVE_VERSION := (\d+)", src).group(1))


def _probe_identity(path: Path):
    """(biome, register) of the file's first plot: where its probe sits, independent of grid rows."""
    p = _first_plot(path)
    return (re.search(r'"biome_name": "([^"]+)"', p).group(1), int(re.search(r'"register_id": (\d+)', p).group(1)))


def _boot_and_load(rig_boot, fixture: Path):
    rig, _proc = rig_boot(prefix="sw_fixture_load_", scenario_id="demos_normal",
                          display_mode="headless", allow_resource_injection=False,
                          listener_stdout="null", rig_log_profile="quiet",
                          extra_env={"RIG_UNLOCK_ALL": "0", "RIG_QUEUE_POLL_MS": "60"},
                          sentinel_timeout_s=240.0)
    r = rig.run_turn(1, "load_game_path", path=str(fixture), timeout_s=120)
    assert r.get("loaded"), r
    terms = rig.run_turn(2, "terminal_state", timeout_s=60)["terminals"]
    # The version 11 branch rebuilds the tree from the names the save charted: the Demos (the
    # root, first), the Forest and the Village are charted, and where the save stood is where
    # the load stands. Every probe is then found by its (biome, register).
    report = rig.run_turn(3, "biome_slots", timeout_s=60)
    assert report["charted"][0] == "TheDemos", report
    assert set(report["charted"]) == {"TheDemos", "StarterForest", "Village"}, report
    # Seated is what a player can see: the charted places and the doors on their rings.
    assert set(report["charted"]) <= set(report["seated"]), report
    assert set(report["seated"]) <= set(report["parents"]), report
    assert report["path"][0] == "TheDemos" and report["active"] == "TheDemos", report
    return {(t["biome"], t["register"]): t for t in terms if t["bound"]}


def _bank_from_file(path: Path):
    p = _first_plot(path)
    m = re.search(r'"strikes": \[\{\n"amount": (\d+),\n"probability": ([0-9.]+),\n"resource": "([^"]+)"', p)
    return {"amount": int(m.group(1)), "probability": float(m.group(2)), "resource": m.group(3)}


@LONG
def test_struck_dark_plot_loads_attended_with_its_bank(rig_boot):
    terms = _boot_and_load(rig_boot, STRUCK)
    t = terms[_probe_identity(STRUCK)]
    # A plot saved dark (a "lit": false key) held its probe: it loads attended, with the
    # bank it held. The lit key is read by nothing, and the terminal row has none.
    assert t["bound"] is True
    assert "lit" not in t and "is_measured" not in t
    want = _bank_from_file(STRUCK)
    assert len(t["strikes"]) == 1
    got = t["strikes"][0]
    assert got["amount"] == want["amount"] and got["resource"] == want["resource"]
    assert got["probability"] == pytest.approx(want["probability"])


@LONG
def test_legacy_measured_terminal_loads_attended_with_a_one_entry_bank(rig_boot):
    terms = _boot_and_load(rig_boot, LEGACY)
    t = terms[_probe_identity(LEGACY)]
    p = _first_plot(LEGACY)
    outcome = re.search(r'"measured_outcome": "([^"]+)"', p).group(1)
    prob = float(re.search(r'"measured_probability": ([0-9.]+)', p).group(1))
    # A legacy measured snapshot loads attended, with a bank of one entry built from the
    # measured outcome and probability (priced like a strike of that outcome, at least 1).
    assert t["bound"] is True
    assert "is_measured" not in t and "measured_outcome" not in t
    assert len(t["strikes"]) == 1
    got = t["strikes"][0]
    assert got["resource"] == outcome
    assert got["probability"] == pytest.approx(prob)
    assert int(got["amount"]) >= 1
