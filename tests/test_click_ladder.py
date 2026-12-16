"""Source-shape pins for the HUD click contract.

Playtest 2026-09-09: clicks meant three different things depending on the
card. ClickLadder is the one grammar — detail, then the menu that already
holds this, then scoot toward the task.
"""
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
LADDER = ROOT / "UI" / "Core" / "ClickLadder.gd"
TOAST = ROOT / "UI" / "Widgets" / "HintToast.gd"
BANNER = ROOT / "UI" / "Widgets" / "ActFilament.gd"
CHIP = ROOT / "UI" / "Widgets" / "ContractChip.gd"
BOARD = ROOT / "UI" / "Overlays" / "QuestBoard.gd"
OM = ROOT / "UI" / "Managers" / "OverlayManager.gd"


def src(p: Path) -> str:
    return p.read_text(encoding="utf-8")


def test_ladder_names_the_three_rungs():
    text = src(LADDER)
    assert "TAP_FOR_MORE" in text
    assert "TAP_AGAIN_HOME" in text
    assert "TAP_AGAIN_SCOOT" in text
    assert "next_action" in text
    assert '"expand"' in text and '"home"' in text and '"scoot"' in text


def test_board_home_names_the_c_key():
    """Keyboard-first mill chip: C opens the board. Arc names X (wave 8:
    'tap to open the Arc' / [XI] was not a pressable key)."""
    text = src(LADDER)
    assert 'KEY_OPENS := "[%s] opens %s"' in text
    assert "func key_for_home" in text
    assert 'return "C"' in text
    # X reopens on its last tab, so "[X] opens the Arc" was true only by
    # luck: the Arc is a tap home, and the banner names the path.
    assert 'return "X"' not in text
    chip = src(CHIP)
    assert 'home_name = "the board"' in chip
    assert 'home_key = "C"' in chip
    banner = src(BANNER)
    assert '_ladder.home_name = "the board"' in banner
    assert '_ladder.home_key = "C"' in banner


def test_information_chips_climb_the_ladder():
    for path in (TOAST, BANNER, CHIP):
        text = src(path)
        assert "ClickLadder" in text, f"{path.name} is not on the ladder"
        assert "next_action" in text, f"{path.name} does not climb rungs"


def test_session_reset_tears_down_hud_chrome():
    shell = src(ROOT / "UI" / "PlayerShell.gd")
    assert "func _reset_session_chrome" in shell
    assert "ContractChip" in shell.split("func _reset_session_chrome")[1].split("func ")[0]
    store = src(ROOT / "Core" / "GameState" / "SaveStore.gd")
    assert "func wipe_play_state" in store
    life = src(ROOT / "Core" / "GameState" / "SessionLifecycle.gd")
    assert "SaveStore.wipe_play_state" in life
    deploy = src(ROOT / "scripts" / "lib" / "windows_desktop_deploy.sh")
    assert "reset.bat" in deploy
    assert "app_userdata" in deploy


def test_overlay_manager_has_a_scoot_door():
    text = src(OM)
    assert "func scoot_toward" in text


def test_hud_toasts_skip_detail():
    """Popups are tracker + link. DETAIL is a reprint of the menu; skip it."""
    text = src(TOAST)
    show = text.split("func show_text")[1].split("\nfunc ")[0]
    assert "has_detail = false" in show
    assert '_detail = ""' in show


def test_f_follows_a_live_toast_into_its_menu():
    """Literalist: F on a live toast opens the named home and the card stays.
    Shift+F is still Reap. Confirm/submenu still own E/F. Opening the home
    must not flatten the instruction."""
    toast = src(TOAST)
    assert "func follow(" in toast
    assert "func owns_f(" in toast
    assert "func f_chip_label(" in toast
    assert "_overlay_is_open" in toast
    ob = src(ROOT / "UI" / "Core" / "OverlayBase.gd")
    fgate = ob.split("get_action_keycode(\"F\")")[1].split("func ")[0]
    assert "return false" in fgate
    follow = toast.split("func follow(")[1].split("\nfunc ")[0]
    assert "owns_f()" in follow
    assert '_ladder.commit("home")' in follow
    assert "_on_tap.call()" in follow
    assert "flatten()" in follow
    assert "[F] opens" in toast
    shell = src(ROOT / "UI" / "PlayerShell.gd")
    inp = shell.split("func _input(")[1].split("func _mark_input_handled")[0]
    assert "top_toast.follow()" in inp
    assert "owns_f" in inp
    assert "toast_f_chip_label" in shell
    toast_chip = src(ROOT / "Core" / "UI" / "ToastChipResolvers.gd")
    assert "toast_f_chip_label" in toast_chip
    assert "is_shift_pressed" in inp
    assert "owns_ef_keys" in inp
    om = src(OM)
    home = om.split("func open_event_home")[1].split("func ")[0]
    assert "_flatten_toasts_for_home" not in home
    assert "_raise_toast_column" in home
    assert "func _raise_toast_column" in om


def test_arc_row_is_inspect_then_shunt_never_accept():
    """Arc: a tap on a row picks it and unfolds its detail; R accepts an offer; the light is the one place a tap acts (accept an offer, claim a ready charge, go to the work of a held one). Picking never accepts."""
    arc = src(ROOT / "UI" / "Overlays" / "ControlsOverlay.gd")
    select = arc.split("func _on_arc_row_selected")[1].split("\nfunc ")[0]
    assert "_arc_inspect_open = true" in select
    assert "accept_quest" not in select and "_accept_selected_arc" not in select
    assert "_on_action_r()" not in select
    act = arc.split("func _act_on_row")[1].split("\nfunc ")[0]
    assert "_go_to_the_work" in act
    ladder = src(LADDER)
    assert "confirm tap accepts" not in ladder


def test_market_is_one_board_with_stalls():
    # Restated for Deals: ONE page holds the offers and the held deals (lit); the hands
    # cap is QuestManager's now (the board keeps no HANDS_MAX of its own).
    text = src(BOARD)
    assert "HANDS_MAX" not in text.replace("QuestManager.HANDS_MAX", "")
    assert "func _deal_rows" in text
    assert '"history"' in text
    assert "held" in text and "offer" in text
    # C has two tabs, Manifold and Deals; history is a chord ([4]), not a tab.
    tab_row = text.split("const TAB_ROW")[1].split("]\n")[0]
    assert 'SurfaceRooms.NAME_DEALS' in tab_row  # one table: UI/Core/SurfaceRooms.gd
    assert 'NAME_COMMITMENTS' not in tab_row and 'NAME_MARKET' not in tab_row


def test_click_ladder_smoke():
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    result = subprocess.run(
        ["godot", "--headless", "--script", "tests/click_ladder_smoke.gd"],
        cwd=ROOT, capture_output=True, text=True, timeout=180,
    )
    tail = (result.stdout + result.stderr)[-4000:]
    assert result.returncode == 0, tail
    assert "0 failed" in result.stdout, tail
