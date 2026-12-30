"""Adversarial save/load pins.

Playtest 2026-10-14: Reset.bat and Z New still looked like the stuck Ace-only
plant farm. AppData saves/ was already empty. The packed Act-0 scenario
*is* that farm (Fibonacci wallet + Village + StarterForest campaign doors).
Older reset.bat copies also left saves_backup_* beside saves/; Continue
must never scan those folders.

Messy conditions this file is allowed to name:
- leftover saves_backup_* next to saves/
- nested junk inside saves/
- garbled emoji save_slot_0_??_*.tres at user:// root
- Title F / Continue with empty slots
- Z New and title F preserve Keep slots
- ResourceLoader cache of the packed scenario
"""
import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

from conftest import godot_or_fail

ROOT = Path(__file__).resolve().parents[1]


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _scenario_arrays(text: str, key: str) -> list[str]:
    import re

    m = re.search(key + r"\s*=\s*(?:Array\[String\]\()?\[([^\]]*)\]", text)
    if not m:
        return []
    return re.findall(r'"([^"]+)"', m.group(1))


def test_demos_normal_is_the_packed_new_game() -> None:
    """A wiped user:// still boots this tres. Village + Forest stay on the
    deck for Act-0 travel. Wayfinding and Superpose take place in StarterForest.
    """
    text = _read("Scenarios/demos_normal.tres")
    # The scenario names no charted place: a new game charts the root alone and stands in it;
    # the Forest and the Village are boot-door rows the player charts, free.
    assert _scenario_arrays(text, "unlocked_biomes") == []
    assert 'active_biome_name = ""' in text
    rows = json.loads(_read("Core/Quests/data/campaign_runtime.json"))["world_tree"]["nodes"]
    boot = sorted(r["name"] for r in rows if r.get("door") == ["boot"] and not r.get("price"))
    assert boot == ["StarterForest", "TheDemos", "Village"], boot
    assert [r["name"] for r in rows if not r.get("parent")] == ["TheDemos"]
    assert '"🌾": 34' in text
    assert '"🧺": 21' in text
    assert '"❄️": 13' in text
    tutorial = json.loads(_read("Core/Quests/data/tutorial_arc.json"))
    lesson_biomes = {step["tutorial_teaches"]: step.get("biome") for step in tutorial["steps"]}
    assert lesson_biomes["wayfinding"] == "StarterForest"
    assert lesson_biomes["superposition"] == "StarterForest"


def test_wipe_play_state_kills_backups_and_nested_dirs() -> None:
    store = _read("Core/GameState/SaveStore.gd")
    wipe = store.split("static func wipe_play_state")[1].split("static func get_save_path")[0]
    assert "saves_backup" in wipe
    assert "save_slot_" in wipe
    assert "autosave_" in wipe
    assert "_wipe_tree" in wipe
    assert "Nested save folders are not a thing we write" not in wipe
    tree = store.split("static func _wipe_tree")[1].split("static func ")[0]
    assert "current_is_dir" in tree
    assert "_wipe_tree(child)" in tree


def test_reset_bat_wipes_backup_folders() -> None:
    deploy = _read("scripts/lib/windows_desktop_deploy.sh")
    bat = deploy.split('cat > "$target_root/reset.bat" <<\'EOF\'\n', 1)[1].split("\nEOF", 1)[0]
    assert rmdir_saves_then_backups(bat)
    backup_at = bat.index("saves_backup*")
    assert backup_at < bat.index("save_slot_*")
    assert backup_at < bat.index("autosave_*")


def test_wipe_play_state_probe(tmp_path: Path) -> None:
    godot = shutil.which("godot")
    if godot is None:
        pytest.skip("godot not available on PATH")
    user_dir = str(tmp_path)
    result = subprocess.run(
        [godot, "--headless", "--audio-driver", "Dummy", "--script",
         "tests/wipe_play_state_probe.gd", "--", user_dir],
        cwd=ROOT,
        env=dict(os.environ, APPDATA=user_dir, XDG_DATA_HOME=user_dir),
        capture_output=True,
        text=True,
        encoding="utf-8",
        timeout=120,
    )
    out = result.stdout + result.stderr
    assert result.returncode == 0, out
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out
    assert "Wipe play state probe:" in result.stdout, out
    print(result.stdout)


def rmdir_saves_then_backups(bat: str) -> bool:
    saves_at = bat.find(r'rmdir /s /q "%USERDIR%\saves"')
    backup_at = bat.find("saves_backup*")
    return saves_at != -1 and backup_at != -1 and saves_at < backup_at


def test_continue_never_scans_backup_folders() -> None:
    coord = _read("Core/GameState/SaveLoadCoordinator.gd")
    finder = coord.split("func find_best_save_slot")[1].split("\nfunc ")[0]
    assert "saves_backup" not in finder
    assert "SaveStore.save_exists" in finder
    assert "SaveStore.NUM_SAVE_SLOTS" in finder
    store = _read("Core/GameState/SaveStore.gd")
    slot_path = store.split("static func get_save_path")[1].split("static func ")[0]
    assert "SAVE_DIR" in slot_path
    assert "saves_backup" not in slot_path
    auto_path = store.split("static func get_auto_save_path")[1].split("static func ")[0]
    assert "SAVE_DIR" in auto_path
    assert "saves_backup" not in auto_path


def test_packed_new_game_is_act0_until_tutorial_seen() -> None:
    assert '"tutorial_seen"' not in _read("Scenarios/demos_normal.tres")
    manager = _read("Core/Quests/QuestManager.gd")
    onboard = manager.split("func maybe_start_tutorial")[1].split("\nfunc ")[0]
    assert 'if farm.story_flags_fired.has("tutorial_seen"):\n\t\treturn' in onboard
    assert 'farm.story_flags_fired["tutorial_seen"] = ' in onboard
    assert "offer_tutorial_quest(_tutorial_steps[0])" in onboard


def test_fresh_boot_does_not_pick_a_keep_slot() -> None:
    life = _read("Core/GameState/SessionLifecycle.gd")
    start = life.split("func start_session")[1].split("\nfunc ")[0]
    assert "build_new_session_state" in start
    assert "find_best_save_slot" not in start
    else_arm = start.split("else:")[1]
    assert "build_new_session_state(scenario_id)" in else_arm
    assert "load_game_state" not in else_arm


def test_z_new_and_title_f_preserve_keep_slots() -> None:
    menu = _read("UI/Overlays/EscapeMenu.gd")
    start = menu.split("func _do_start_new_scenario")[1].split("\nfunc ")[0]
    assert "request_fresh_restart(false, scenario_id)" in start
    title = _read("scenes/AppRoot.gd")
    fresh_demo = title.split("func _start_fresh_demo")[1].split("\nfunc ")[0]
    assert "request_fresh_restart(false, SaveStore.DEFAULT_SCENARIO_ID)" in fresh_demo
    life = _read("Core/GameState/SessionLifecycle.gd")
    fresh = life.split("func request_fresh_restart")[1].split("\nfunc ")[0]
    wipe = fresh.split("if reset_progress:")[1].split("\n\n")[0]
    assert "\n\t\tvar n: int = SaveStore.wipe_play_state()" in wipe
    assert "await restart_into(-1)" in fresh


def test_welcome_ghost_pop_does_not_onboard() -> None:
    om = _read("UI/Managers/OverlayManager.gd")
    close_all = om.split("func close_all_overlays")[1].split("\nfunc ")[0]
    assert "overlay_stack.pop_overlay(overlay)" in close_all
    assert "call_deferred" not in close_all
    assert "await " not in close_all

    stack = _read("UI/Managers/OverlayStackManager.gd")
    route = stack.split("func route_input")[1].split("\nfunc ")[0]
    assert "var top = get_top()" in route
    assert "return top.handle_input(event)" in route

    root = _read("scenes/GameRoot.gd")
    start = root.split("func start(request")[1].split("\nfunc ")[0]
    assert "await boot_mgr.boot_runtime(" in start
    assert "_maybe_show_welcome(farm, player_shell)" in start
    assert start.index("await boot_mgr.boot_runtime(") < start.index("_maybe_show_welcome(")
    welcome = root.split("func _maybe_show_welcome")[1].split("\nfunc ")[0]
    assert 'if farm.story_flags_fired.has("tutorial_seen"):' in welcome
    assert 'om.open_overlay("welcome")' in welcome

    overlay = _read("UI/Overlays/WelcomeOverlay.gd")
    deactivate = overlay.split("func _on_deactivated")[1].split("\nfunc ")[0]
    assert "qm.maybe_start_tutorial(" in deactivate


def test_scenario_load_ignores_resource_cache() -> None:
    store = _read("Core/GameState/SaveStore.gd")
    load_sc = store.split("static func load_scenario")[1].split("static func ")[0]
    assert "CACHE_MODE_IGNORE" in load_sc
    assert "duplicate(true)" in load_sc
    load_state = store.split("static func load_state(slot: int)")[1].split("static func ")[0]
    assert "CACHE_MODE_IGNORE" in load_state


def test_save_floor_smoke(tmp_path: Path) -> None:
    godot = shutil.which("godot")
    if godot is None:
        pytest.skip("godot not available on PATH")
    env = {
        **os.environ,
        "APPDATA": str(tmp_path),
        "XDG_DATA_HOME": str(tmp_path),
        "XDG_CONFIG_HOME": str(tmp_path),
    }
    result = subprocess.run(
        [godot, "--headless", "--audio-driver", "Dummy", "--script", "tests/save_floor_smoke.gd"],
        cwd=ROOT,
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        timeout=60,
    )
    assert result.returncode == 0, result.stdout
    assert "SCRIPT ERROR" not in result.stdout and "Parse Error" not in result.stdout, result.stdout
    assert "second scenario has pristine quest state" in result.stdout, result.stdout


def test_an_old_lesson_order_restores_into_the_new_one(tmp_path: Path) -> None:
    """Contracts live with core_loop done: the next offer is wayfinding, then
    superposition, and only a completed lesson hands off its flag."""
    godot_or_fail()
    env = {**os.environ, "APPDATA": str(tmp_path), "XDG_DATA_HOME": str(tmp_path),
           "XDG_CONFIG_HOME": str(tmp_path)}
    result = subprocess.run(
        [shutil.which("godot"), "--headless", "--audio-driver", "Dummy",
         "--script", "tests/lessons_restore_smoke.gd"],
        cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace", timeout=120,
    )
    assert result.returncode == 0, result.stdout
    assert "SCRIPT ERROR" not in result.stdout and "Parse Error" not in result.stdout, result.stdout
    assert "FAIL" not in result.stdout and "PASS  the heal offers core_loop" in result.stdout, result.stdout
