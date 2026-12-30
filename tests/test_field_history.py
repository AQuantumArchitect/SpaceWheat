"""FieldHistory: what the field showed, on the session clock (memory only, never saved).

The first group reads the source. The second runs tests/field_history_smoke.gd under Godot;
it fails, not skips, when Godot is missing. The renderer's recording and the strike mark on a
booted game are in tests/field_record_probe.gd (renderer mounted) and
tests/session_clock_probe.gd (the mark).
"""
import os
import subprocess

from conftest import ROOT, godot_or_fail, read_source


def test_the_record_has_one_writer_per_fact():
    sources = {p.relative_to(ROOT).as_posix(): p.read_text(encoding="utf-8")
               for d in ("Core", "UI", "scenes") for p in (ROOT / d).rglob("*.gd")}

    def holders(needle):
        return sorted(k for k, v in sources.items() if needle in v)

    assert holders("history.drawn_graph =") == ["Core/Visualization/QuantumField3D.gd"]
    assert holders("time_history.cut()") == ["Core/Farm.gd"]
    assert holders("history.record(") == ["Core/Visualization/QuantumField3D.gd"]
    assert holders("time_history.add_strike(") == ["Core/Farm.gd"]
    farm = read_source("Core/Farm.gd")
    assert farm.count("time_history.cut()") == 1
    # The skip and the reap jump; the physics tick does not.
    assert farm.count("PhysicsConfig.PHRAME_SIM_DT, true)") == 1
    assert farm.count("steps * PhysicsConfig.sim_dt(dt), true)") == 1
    assert "advance_session_clock(PhysicsConfig.sim_dt(delta))" in farm


def _godot(script, tmp, timeout):
    godot_or_fail(script)
    env = dict(os.environ, APPDATA=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp,
               SW_PROBE_USER_DIR_PREFIX=tmp)
    run = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script", script],
        cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace", timeout=timeout)
    out = run.stdout
    assert run.returncode == 0, out[-8000:]
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out[-8000:]
    assert ", 0 failed" in out, out[-8000:]
    return out


def test_the_smoke_passes(tmp_path):
    assert "Field history:" in _godot("tests/field_history_smoke.gd", str(tmp_path), 300)


def test_the_renderer_records_the_drawn_graph(tmp_path):
    assert "Field record probe:" in _godot("tests/field_record_probe.gd", str(tmp_path), 400)
