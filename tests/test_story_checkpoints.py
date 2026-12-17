"""Story checkpoints are real saves with a separate, fixed file budget."""

import os
import shutil
import subprocess

import pytest

from conftest import ROOT, read_source


def test_checkpoint_paths_have_a_fixed_budget_and_no_slot_side_effects():
    store = read_source("Core/GameState/SaveStore.gd")
    shelf = store.split("const STORY_CHECKPOINT_DIR", 1)[1].split("static func save_state(", 1)[0]
    assert 'SAVE_DIR + "story/"' in shelf
    assert 'STORY_CHECKPOINT_LIMIT := 12' in shelf
    assert '"checkpoint_%02d.tres" % slot' in shelf
    assert "range(STORY_CHECKPOINT_LIMIT)" in shelf
    assert "row.scenario_id == state.scenario_id and row.beat_id == beat_id" in shelf
    assert "rows.back().slot" in shelf
    assert "save_state_to_path(state, _story_path(slot))" in shelf
    for forbidden in ("Time.", "get_save_path(", "get_auto_save_path(", "_write_save_artifacts("):
        assert forbidden not in shelf


def test_checkpoint_is_bound_to_live_farm_without_using_autosave_throttle():
    coordinator = read_source("Core/GameState/SaveLoadCoordinator.gd")
    hook = coordinator.split("func _init(", 1)[1].split("## Write the current game", 1)[0]
    assert "_gsm.farm_ready.connect(bind_story_checkpoints)" in hook
    assert "farm.story_checkpoint.connect(callback)" in hook
    assert "farm.get_instance_id() == farm_id" in hook
    assert "SessionPhase.RUNNING" in hook
    assert hook.index("_gsm.capture_state_from_game()") < hook.index("SaveStore.save_story_checkpoint(")
    assert "_last_autosave_ms" not in hook and "last_active_slot" not in hook
    assert "qm.story_flag_fired.connect(farm.stamp_story_checkpoint)" in coordinator


@pytest.mark.skipif(shutil.which("godot") is None, reason="requires Godot")
def test_story_checkpoint_smoke(tmp_path):
    env = dict(os.environ, APPDATA=str(tmp_path), XDG_DATA_HOME=str(tmp_path),
               XDG_CONFIG_HOME=str(tmp_path), SW_PROBE_USER_DIR_PREFIX=str(tmp_path),
               BUTLER_VITALS="", YURT_VITALS="")
    result = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script",
         "res://tests/story_checkpoints.gd"],
        cwd=ROOT, env=env, capture_output=True, text=True, encoding="utf-8", timeout=240,
    )
    output = result.stdout + result.stderr
    assert "SCRIPT ERROR" not in output, output[-6000:]
    assert result.returncode == 0 and "Story checkpoints:" in output, output[-6000:]
