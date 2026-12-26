"""A load keeps what the save carries, whichever way the save is loaded.

A farm mirrors its ledger, known icons and identity slots back into the active GameState.
On a load that state is the save itself, and the new, still empty farm wrote over it: the
incorporation ledger (which gates charting generated insides) and the identity slots were
lost. A farm now writes back only into a state it has taken in.

The entries: the slot load a running game makes (restart into the boot lane), the path load
and the story shelf load over a running game, and the lanes with no AppRoot (path with and
without a farm, slot), which the rig's load_game and load_game_path use.

In the version 11 fixtures "Millwright's Union" stops appearing as a quest `faction` after a
round trip. The record is the `chain_unlocks` key nested in the first tutorial quest, a
welded copy of the lessons that followed it. Lessons are no longer chained, nothing reads
the key, and QuestManager.restore_from_save_dict erases it: dropped by design.
"""
import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
PROBE = "res://tests/load_ledger_probe.gd"
GAME = ("slot", "path", "shelf")
HEADLESS = ("headless_path", "headless_path_over_farm", "headless_slot")
FIELDS = ("incorporated_icons", "known_icons", "active_icon_slots", "faction_standings",
          "probes", "charted", "balance_workbench_config", "quest_factions")


def _run(tmp, mode, fixture):
    assert shutil.which("godot") is not None, "godot is not on PATH: this test fails, it does not skip"
    env = dict(os.environ, APPDATA=str(tmp), XDG_DATA_HOME=str(tmp), SW_PROBE_USER_DIR_PREFIX=str(tmp))
    result = subprocess.run(["godot", "--headless", "--audio-driver", "Dummy", "--script", PROBE,
                             "--", mode, "res://tests/fixtures/" + fixture],
                            cwd=ROOT, capture_output=True, text=True, encoding="utf-8",
                            timeout=900, env=env)
    out = result.stdout + result.stderr
    report = {"LOAD": {}}
    for line in out.splitlines():
        tag, _, payload = line.partition(" ")
        if tag in ("SOURCE", "FIXTURE", "SETTLED", "PROGRESS"):
            report[tag] = json.loads(payload)
        elif tag == "LOAD":
            row = json.loads(payload)
            report["LOAD"][row["entry"]] = row
    assert "SCRIPT ERROR" not in out, out[-4000:]
    assert result.returncode == 0, out[-4000:]
    want = GAME if mode == "game" else HEADLESS
    assert set(report["LOAD"]) == set(want), (sorted(report["LOAD"]), out[-3000:])
    return report


@pytest.fixture(scope="module")
def reports(tmp_path_factory):
    return {mode: _run(tmp_path_factory.mktemp("load_ledger_" + mode), mode, "v12_tree_c.tres")
            for mode in ("game", "headless")}


@pytest.mark.parametrize("entry", GAME + HEADLESS)
def test_a_load_keeps_what_the_save_carries(reports, entry):
    report = reports["game" if entry in GAME else "headless"]
    source, row = report["SOURCE"], report["LOAD"][entry]
    assert row["loaded"] and row["saved"], row
    # The fixture can show a loss: each of these is there to be lost.
    assert source["incorporated_icons"] and source["faction_standings"] and source["probes"]
    assert source["active_icon_slots"] == [1, 0], source
    assert any(c.endswith("|false") for c in source["charted"]), source["charted"]
    for field in FIELDS:
        assert row["after"][field] == source[field], field
    assert row["farm_ledger"] == source["incorporated_icons"], row["farm_ledger"]


def test_learning_a_word_writes_only_into_a_state_the_farm_holds(reports):
    """PlayerProgress has no writeback of its own: the farm's one rule covers learn and forget."""
    progress = reports["headless"]["PROGRESS"]
    pair = {"north": "🧲", "south": "🧿"}
    for name in ("released", "held"):
        row = progress[name]
        assert row["learned"] and row["forgot"], (name, row)
        assert pair in row["farm_after_learn"] and pair not in row["farm_after_forget"], (name, row)
    released, held = progress["released"], progress["held"]
    assert released["after_learn"] == released["before"], released
    assert released["after_forget"] == released["before"], released
    assert held["after_learn"] == held["farm_after_learn"], held
    assert held["after_forget"] == held["farm_after_forget"], held


def test_a_version_11_round_trip_drops_only_the_retired_chain(tmp_path):
    report = _run(tmp_path, "game", "v11_struck_dark.tres")
    before, after = report["FIXTURE"], report["SETTLED"]
    assert "Millwright's Union" in before["chained"], before
    assert "Millwright's Union" not in before["factions"], before
    # Every quest the save held is still there, under the same faction.
    assert before["rows"] and set(before["rows"]) <= set(after["rows"]), (before, after)
    assert after["chained"] == [], after
    for entry, row in report["LOAD"].items():
        assert row["loaded"] and row["after"]["quest_factions"] == report["SOURCE"]["quest_factions"], entry
