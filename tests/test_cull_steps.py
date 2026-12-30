"""After a Cull the graph keeps stepping.

tests/cull_steps_probe.gd boots the real game, gives the root, the Village and the Forest a
register and culls it (and a register with a charted inside) while a lookahead packet is in
flight, then steps the graph at once by the time skip, running and paused. In every case the
engine holds the graph at 2^registers and every step is taken.

A missing Godot is a failure here, not a skip.
"""
import json
import os
import shutil
import subprocess

import pytest

from conftest import ROOT

PROBE = "tests/cull_steps_probe.gd"


@pytest.fixture(scope="module")
def run(tmp_path_factory):
    assert shutil.which("godot") is not None, "godot is not on PATH: this test fails, it does not skip"
    tmp = tmp_path_factory.mktemp("cull_steps_probe")
    env = dict(os.environ, APPDATA=str(tmp), XDG_DATA_HOME=str(tmp), SW_PROBE_USER_DIR_PREFIX=str(tmp))
    result = subprocess.run(["godot", "--headless", "--audio-driver", "Dummy", "--script", PROBE],
                            cwd=ROOT, capture_output=True, text=True, encoding="utf-8",
                            timeout=600, env=env)
    out = result.stdout + result.stderr
    assert "SCRIPT ERROR" not in out, out[-4000:]
    assert result.returncode == 0, out[-4000:]
    cases = [json.loads(line.partition(" ")[2]) for line in out.splitlines() if line.startswith("CASE ")]
    return cases, out


def test_every_case_culled_with_a_packet_in_flight(run):
    cases, out = run
    assert len(cases) == 7, (cases, out[-3000:])
    assert {c["label"] for c in cases} == {"grown register", "register with a charted inside"}, cases
    assert all(c["culled"] and c["in_flight"] for c in cases), cases
    assert all(c["qubits_after"] == c["qubits_before"] - 1 for c in cases), cases


def test_after_a_cull_the_engine_holds_the_graph_at_two_to_the_registers(run):
    cases, _out = run
    assert [c for c in cases if c["engine_dim"] != c["qc_dim"]] == []


def test_after_a_cull_every_asked_step_is_taken(run):
    cases, out = run
    assert [c for c in cases if c["stepped"] < c["asked"]] == []
    assert "step skipped" not in out, [line for line in out.splitlines() if "step skipped" in line][:5]
