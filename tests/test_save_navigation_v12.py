"""Version 12 navigation migration and live save/load roundtrip."""
import os
import shutil
import subprocess

import pytest

from conftest import ROOT, read_source


def test_v12_header_stays_before_the_unbounded_atlas():
    source = read_source("Core/GameState/GameState.gd")
    # SaveStore.peek_save_version only reads the header, even for a deep tree.
    assert source.index("@export var save_version:") < source.index("@export var fractal_atlas:")


def test_v11_fixtures_have_no_atlas_or_session_clock():
    for name in ("struck_dark", "legacy_measured"):
        lines = read_source(f"tests/fixtures/v11_{name}.tres").splitlines()
        assert "save_version = 11" in lines
        assert not any(line.startswith(("fractal_atlas =", "session_sim_seconds =")) for line in lines)


def test_saved_density_matrices_are_applied_without_intervening_ticks():
    source = read_source("Core/GameState/GameStateSerializer.gd")
    restore = source.split("func _restore_all_biome_states(", 1)[1].split(
        "func _warn_for_physics_drift(", 1)[0]
    before, loop = restore.split("for biome_name in biome_states.keys():", 1)
    assert "await " not in loop
    assert before.index("set_physics_process(false)") < before.index("await ") < before.index(
        "set_physics_process(ticking)")
    assert loop.index("_restore_single_biome_state(") < loop.index("invalidate_biome_buffer(")


@pytest.mark.skipif(shutil.which("godot") is None, reason="requires Godot")
def test_v11_to_v12_navigation_and_clock(tmp_path):
    env = dict(os.environ, APPDATA=str(tmp_path), XDG_DATA_HOME=str(tmp_path),
               XDG_CONFIG_HOME=str(tmp_path), SW_PROBE_USER_DIR_PREFIX=str(tmp_path),
               BUTLER_VITALS="", YURT_VITALS="")
    result = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script",
         "res://tests/save_navigation_v12.gd"],
        cwd=ROOT, env=env, capture_output=True, text=True, encoding="utf-8", timeout=240,
    )
    output = result.stdout + result.stderr
    assert "SCRIPT ERROR" not in output, output[-6000:]
    assert result.returncode == 0 and "Save navigation v12:" in output, output[-6000:]
