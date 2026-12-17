"""The Ace reviews a display projection on the shared farm clock."""

import os
import shutil
import subprocess

import pytest

from conftest import ROOT, read_source


def body(path, name):
    return read_source(path).split(f"func {name}(", 1)[1].split("\nfunc ", 1)[0]


def test_clock_follows_active_world_ticks_and_successful_skips_once():
    tick = body("Core/Farm.gd", "_physics_process")
    assert tick.count("time_history.advance(") == 1
    assert tick.index("_is_globally_paused()") < tick.index("is_attention_dormant()")
    assert tick.index("is_attention_dormant()") < tick.index("time_history.advance(PhysicsConfig.sim_dt(delta))")
    skip = body("Core/Farm.gd", "time_skip_phrames")
    assert skip.index("is_historical()") < skip.index("run_time_skip_cycles(")
    assert skip.index('if not direct_result.get("success"') < skip.index("time_history.advance(")
    assert skip.count("time_history.advance(") == 1
    assert "steps * PhysicsConfig.sim_dt(dt)" in skip
    assert "get_biome_sim_seconds" not in tick + skip


def test_waterfall_only_records_visible_attended_projections():
    field = "Core/Visualization/QuantumField3D.gd"
    record = body(field, "_record_field")
    for guard in ("is_visible_in_tree()", "_in_graph(b)", "_lit_in_reading(b)", "_is_plot_attended(b.grid_pos)"):
        assert record.index(guard) < record.index("readings[str(b.reg)]")
    assert "_bloch_vector(b.reading)" in record
    assert "get_snapshot" not in record
    tick = body(field, "_tick_field")
    review = tick.split("_history.historical():", 1)[1].split("return", 1)[0]
    assert "_waterfall.project(" in review and "_apply_force_layout" not in review
    assert tick.index("_history.historical()") < tick.index("_apply_force_layout(")
    waterfall = read_source("Core/Visualization/FieldWaterfall.gd")
    assert waterfall.count("ImmediateMesh.new()") == 1
    assert "connected and newer.has(key)" in waterfall
    assert "history.at_cursor()" in waterfall
    for forbidden in ("quantum_computer", "viz_cache", "terminal_pool", "randf(", "action_measure"):
        assert forbidden not in waterfall + read_source("Core/Visualization/FieldHistory.gd")


def test_story_timestamp_precedes_deferred_autosave():
    mount = read_source("Core/Boot/RuntimeMount.gd")
    assert mount.index("beats.connect(farm.stamp_story_checkpoint)") < mount.index('call_deferred("autosave"')
    stamp = body("Core/Farm.gd", "stamp_story_checkpoint")
    assert "story_checkpoint.emit(beat_id, flag, sim_time_s)" in stamp
    assert "CampaignFixture.replaying" in stamp


@pytest.mark.skipif(not shutil.which("godot"), reason="Godot unavailable")
def test_field_history_smoke(tmp_path):
    env = dict(os.environ, APPDATA=str(tmp_path), XDG_DATA_HOME=str(tmp_path))
    run = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script", "tests/field_history_smoke.gd"],
        cwd=ROOT, env=env, capture_output=True, text=True, timeout=90,
    )
    output = run.stdout + run.stderr
    assert run.returncode == 0 and "Field history:" in output, output
    assert "SCRIPT ERROR" not in output and "Parse Error" not in output, output
