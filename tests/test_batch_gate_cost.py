"""Shift Druid gates use the single-press cost and gate ledger per plot."""
import json
import os
import shutil
import subprocess

import pytest

from conftest import ROOT


@pytest.fixture(scope="module")
def batches(tmp_path_factory):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    user_dir = str(tmp_path_factory.mktemp("batch_gate_cost"))
    env = dict(os.environ, APPDATA=user_dir, XDG_DATA_HOME=user_dir,
               SW_PROBE_USER_DIR_PREFIX=user_dir, RIG_UNLOCK_ALL="1")
    result = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy",
         "--script", "tests/batch_gate_cost_probe.gd"],
        cwd=ROOT, env=env, capture_output=True, text=True, encoding="utf-8", timeout=120,
    )
    output = result.stdout + result.stderr
    assert result.returncode == 0, output[-4000:]
    assert "SCRIPT ERROR" not in output and "Parse Error" not in output, output[-4000:]
    rows = {}
    for line in result.stdout.splitlines():
        if line.startswith("BATCH_GATE_COST "):
            print(line)
            row = json.loads(line.removeprefix("BATCH_GATE_COST "))
            rows[row["case"]] = row
    assert rows.keys() == {
        "single", "shift", "partial", "refused", "spin_down", "spin_up", "multi",
    }, output[-4000:]
    return rows


def test_shift_superpose_matches_three_single_presses(batches):
    single, shift = batches["single"], batches["shift"]
    assert single["spent"] == shift["spent"] == 3
    assert single["writes"] == shift["writes"] == 3
    assert single["receipts"] == shift["receipts"] == 3
    assert shift["success"] and shift["applied_count"] == 3
    assert shift["order"] == [2, 0, 1]


def test_multi_superpose_chip_matches_shift(batches):
    multi, shift = batches["multi"], batches["shift"]
    for field in ("spent", "writes", "receipts", "applied_count", "order", "gates"):
        assert multi[field] == shift[field]


def test_short_wallet_applies_only_the_paid_prefix(batches):
    partial = batches["partial"]
    assert partial["spent"] == partial["writes"] == partial["receipts"] == 1
    assert partial["success"] and partial["applied_count"] == 1
    assert partial["order"] == [2]
    assert any("1 of 3 checked plots" in toast and "full batch −3🔥" in toast for toast in partial["toasts"])


def test_empty_wallet_refuses_without_writes_or_receipts(batches):
    refused = batches["refused"]
    assert refused["spent"] == refused["writes"] == refused["receipts"] == 0
    assert not refused["success"] and refused["applied_count"] == 0
    assert refused["error"] == "insufficient_resources"
    assert any("✗" in toast and "full batch −3🔥" in toast for toast in refused["toasts"])


@pytest.mark.parametrize(("case", "gate"), [("spin_down", "RxΦ-"), ("spin_up", "RxΦ")])
def test_shift_spin_charges_without_recording_a_gate(batches, case, gate):
    spin = batches[case]
    assert spin["spent"] == spin["writes"] == spin["applied_count"] == 3
    assert spin["gates"] == [gate] * 3
    assert not spin["ledger_changed"]
