"""Corner-declutter + TimeBar laws (2026-08-25, two passes in one day).

PASS ONE. Owner sent a screenshot: a resource emoji clipped by the ChromeFrame
molding, and a top-right corner crowded with the objective banner (ActFilament),
the offer chip (ContractChip), toasts, and the resource strip's tail all
fighting for the same patch of screen. The banner and the toasts moved to
bottom-LEFT and an inert TimeBar strip was scaffolded under the resource bar.

PASS TWO, after the next screenshot. Three things the first pass got wrong or
left half-done, pinned here so they cannot come back (the TimeBar has since become a
slider over the session clock; test_time_bar_scrub.py drives it):

  1. Bottom-LEFT was the wrong corner. The field's portal rail — the labelled
     biome orbs — runs down the empty LEFT side (QuantumField3D._rebuild_portals
     pins them at x = -4.2), so the banner+toast column landed straight on top
     of it. The whole column is bottom-RIGHT now.
  2. The banner and the toasts looked like two unrelated shapes stacked in one
     column. They share ONE stylebox recipe now
     (UIStyleFactory.create_toast_style) — the owner's "pleasant harmony in
     form … maybe the stable objective hint can be a stable toast looking item?"
     made structural, so the two cannot drift apart again.
  3. The TimeBar was still inert scaffold while the transport chips (⏪ ⏸ ⏩)
     owned a whole top band in the crowded corner. The chips ride the track
     now — "the time controls need to start getting integrated into the
     timebar" — which is also what removed a band from the top strip.
"""

import json
import os
import subprocess

from conftest import ROOT, godot_or_fail, read_source


def test_only_the_track_between_the_chips_can_claim_a_scrub() -> None:
    # The chips sit ON the strip as their own Controls with their own hitboxes. The bar
    # passes what it does not use and claims a pick only on the track between them (a
    # decorative Control swallowing clicks is this codebase's worst historical failure).
    src = read_source("UI/Widgets/TimeBar.gd")
    assert "mouse_filter = Control.MOUSE_FILTER_PASS" in src
    assert "MOUSE_FILTER_STOP" not in src
    assert "add_child(" not in src
    has_point = src.split("func _has_point", 1)[1].split("\nfunc ", 1)[0]
    assert "_track.has_point(point)" in has_point
    assert "session_clock_s" in has_point and "stack.is_empty()" in has_point
    for chips in ("clock_speed_row", "multi_select_row"):
        assert "bars.%s.get_combined_minimum_size().x" % chips in src
    assert "InputEventMouseButton" in src and "InputEventScreenDrag" in src
    assert "farm.transport_seek(" in src


def test_time_bar_height_is_a_layout_authority() -> None:
    lm = read_source("UI/Managers/UILayoutManager.gd")
    assert "func get_time_bar_height() -> float:" in lm


def test_top_rows_clear_the_time_bar() -> None:
    abm = read_source("UI/Managers/ActionBarManager.gd")
    top_row_block = abm.split("func _position_top_row", 1)[1].split("\nfunc ", 1)[0]
    assert "get_time_bar_height()" in top_row_block, (
        "a top row positioned from get_resource_bar_height() alone renders "
        "UNDER the TimeBar strip instead of below it"
    )

    rm = read_source("Core/Boot/RuntimeMount.gd")
    assert "get_time_bar_height()" in rm, (
        "ContractChip's corner_top must also clear the TimeBar strip"
    )


def test_the_transport_rides_the_time_bar_not_a_top_band() -> None:
    abm = read_source("UI/Managers/ActionBarManager.gd")
    clock_block = abm.split("func _position_clock_row", 1)[1].split("\nfunc ", 1)[0]
    # Positioned from the TimeBar's OWN two getters, so the chips and the strip
    # they sit on cannot land in different bands when the viewport re-scales.
    assert "get_resource_bar_height()" in clock_block
    assert "get_time_bar_height()" in clock_block
    assert "_position_top_row(" not in clock_block, (
        "the clock chips are not a top chip band any more — routing them back "
        "through _position_top_row puts them in the corner this pass emptied"
    )
    assert "CONTRACT_CORNER_INSET" not in abm, (
        "the 210px inset existed only to dodge the contract corner the clock "
        "row used to share; it goes stale the moment nothing uses it"
    )


def test_multi_select_toggle_rides_the_time_bar_right() -> None:
    """3D multi-select is a visible, tappable chip — not a hidden Shift chord."""
    abm = read_source("UI/Managers/ActionBarManager.gd")
    assert "MultiSelectToggle" in abm
    pos = abm.split("func _position_multi_select_row", 1)[1].split("\nfunc ", 1)[0]
    assert "get_resource_bar_height()" in pos
    assert "get_time_bar_height()" in pos
    row = read_source("UI/Widgets/MultiSelectToggle.gd")
    assert "mode_toggle_requested" in row
    assert "ALIGNMENT_END" in row
    assert '"MULTI"' in row or "MULTI" in row
    qii = read_source("UI/Core/QuantumInstrumentInput.gd")
    assert "var multi_select_mode: bool = false" in qii
    assert "func toggle_multi_select_mode" in qii
    assert "if shift or multi_select_mode:" in qii
    field = read_source("Core/Visualization/QuantumField3D.gd")
    assert "_sel_reticle" in field
    assert "_paint_camera_reticle" in field
    assert "draw_arc" in field
    assert "_sel_halo" not in field
    assert "_sel_ring" not in field
    assert "_restore_ball_focus" not in field
    assert "_spawn_check_mark" not in field
    assert "☑" not in field
    ctx = read_source("UI/Managers/UIContextController.gd")
    assert "toggle_multi_select_mode" in ctx


def test_multi_select_display_uses_the_same_live_state_as_the_action_bar() -> None:
    ctx = read_source("UI/Managers/UIContextController.gd")
    process = ctx.split("func _process(", 1)[1].split("\nfunc ", 1)[0]
    assert "multi_row.sync_from(_multi_live, count)" in process
    assert "if multi_changed or " in process and "refresh()" in process
    assert "NOTIFICATION_APPLICATION_FOCUS_OUT" in ctx
    assert "NOTIFICATION_APPLICATION_FOCUS_IN" in ctx
    assert "_window_focused and not _awaiting_shift_event" in process
    grammar = read_source("UI/Core/VerbGrammar.gd")
    assert "window_focused and Input.is_key_pressed(KEY_SHIFT)" in grammar
    row = read_source("UI/Widgets/MultiSelectToggle.gd")
    assert "multi_select_mode_changed" not in row
    assert "set_multi_select_mode" not in row
    assert "mode_toggle_requested.emit()" in row


def test_the_transport_carries_pause_and_never_owns_the_bit() -> None:
    row = read_source("UI/Widgets/ClockSpeedRow.gd")
    assert "pause_toggle_requested" in row
    # Same rule the speed chips follow: ask, never own. The row reads the
    # world's pause bit off PlayerShell's signal, so the glyph cannot disagree
    # with E/F or the escape menu.
    assert "paused_changed" in row
    assert "world_held" in row  # the chip reads the hold, the player's pause or a past playhead
    assert "get_tree().paused" not in row
    ctx = read_source("UI/Managers/UIContextController.gd")
    assert "pause_toggle_requested" in ctx and "toggle_paused" in ctx


def test_clock_readout_follows_stride_pause_and_biome(tmp_path) -> None:
    godot_or_fail("clock readout probe")
    env = dict(os.environ, APPDATA=str(tmp_path), XDG_DATA_HOME=str(tmp_path))
    probe = subprocess.run(
        ["godot", "--headless", "--script", "tests/time_bar_speed_probe.gd"],
        cwd=ROOT, env=env, capture_output=True, text=True, timeout=90,
    )
    output = probe.stdout + probe.stderr
    assert probe.returncode == 0, output
    assert "SCRIPT ERROR" not in output and "Parse Error" not in output, output
    samples = [
        json.loads(line.removeprefix("TIME_BAR_SPEED "))
        for line in probe.stdout.splitlines()
        if line.startswith("TIME_BAR_SPEED ")
    ]
    assert samples == [{
        "initial": "x1",
        "two_steps": "x4",
        "at_32": "x32",
        "above_32": "x64",
        "frozen": "frozen",
        "paused": "paused",
        "switched_while_paused": "paused",
        "village": "x1",
        "back_to_initial": "frozen",
        "readout_index": 2,
        "ignores_pointer": True,
    }]


def test_objective_banner_and_toasts_share_one_corner_and_one_form() -> None:
    rm = read_source("Core/Boot/RuntimeMount.gd")
    act_filament_block = rm.split('act_filament.name = "ActFilament"', 1)[1] \
        .split("act_filament.setup", 1)[0]
    assert "PRESET_BOTTOM_RIGHT" in act_filament_block
    assert "PRESET_BOTTOM_LEFT" not in act_filament_block, (
        "bottom-left is the portal rail's column — the banner sat on top of "
        "the labelled biome orbs there"
    )

    shell = read_source("UI/PlayerShell.gd")
    toast_block = shell.split('_hint_toast_stack.name = "HintToastStack"', 1)[1] \
        .split("overlay_layer.add_child(_notification_column)", 1)[0]
    assert "PRESET_BOTTOM_RIGHT" in toast_block
    assert "PRESET_BOTTOM_LEFT" not in toast_block
    # The toasts stack directly on top of the banner, so they must be laid out
    # from the banner's OWN constants — a second hardcoded 72.0 here is exactly
    # how the two drifted into overlapping before.
    assert "ActFilament.BANNER_HEIGHT" in toast_block
    assert "ActFilament.BANNER_WIDTH" in toast_block
    # Toasts must DRAW and PICK above full-rect menus. z_index alone is
    # paint; GUI picking is tree order, so the column is raised last-child
    # and the live stack is STOP (gaps used to fall through).
    assert "z_as_relative = false" in toast_block
    assert "_raise_notification_column" in shell
    assert "_sync_toast_stack_mouse" in shell
    toast = read_source("UI/Widgets/HintToast.gd")
    assert "ClickableText.attach(" in toast
    clickable = read_source("UI/Core/ClickableText.gd")
    assert "ClickWire.is_press(event)" in clickable
    assert "set_input_as_handled" in clickable
    banner = read_source("UI/Widgets/ActFilament.gd")
    apply_home = banner.split("func _apply_banner_home", 1)[1].split("\nfunc ", 1)[0]
    assert "mouse_filter = Control.MOUSE_FILTER_STOP" in apply_home
    assert "leak taps" in apply_home or "menu drawn behind" in apply_home

    # ONE recipe for the card, shared by both, so a tweak moves them together.
    factory = read_source("UI/Core/UIStyleFactory.gd")
    assert "static func create_toast_style(" in factory
    for rel in ("UI/Widgets/HintToast.gd", "UI/Widgets/ActFilament.gd"):
        assert "UIStyleFactory.create_toast_style(" in read_source(rel), rel


def test_gather_fliers_are_not_killed_as_leftover_chrome() -> None:
    """Playtest: gather emojis used to float into the resource bar, then
    vanished. RuntimeMount minted FloatingRewardLayer and immediately
    queue_freed it as leftover session chrome. Sweep must run first."""
    rm = read_source("Core/Boot/RuntimeMount.gd")
    leftover_at = rm.find('for leftover in ["ContractChip", "ActFilament", "FloatingRewardLayer"]')
    mint_at = rm.find("FloatingRewardLayer.new()")
    assert leftover_at != -1 and mint_at != -1
    assert leftover_at < mint_at, (
        "leftover sweep still runs after FloatingRewardLayer.new() — "
        "that queue_frees the gather fliers on every boot"
    )


def test_contract_chip_keeps_the_top_right_corner_alone() -> None:
    rm = read_source("Core/Boot/RuntimeMount.gd")
    contract_chip_block = rm.split('contract_chip.name = "ContractChip"', 1)[1] \
        .split("contract_chip.setup", 1)[0]
    assert "PRESET_TOP_RIGHT" in contract_chip_block, (
        "ContractChip stays top-right by design — everything else left"
    )


def test_the_debug_readout_never_parks_on_the_resource_strip() -> None:
    # It rendered one ▶ glyph inside a 302px trim box over the strip's right
    # end in a PLAYER's build — the single biggest piece of the top-right
    # clutter, for a control the TimeBar's ⏸ chip now carries properly.
    shell = read_source("UI/PlayerShell.gd")
    assert "fps_display.visible = attached and RuntimeEnv.debug_readout_enabled()" in shell
    fps_block = shell.split("if fps_display:", 2)[2].split("\n\n", 1)[0]
    # It is out of the top strip entirely now, and out of every band: it is a
    # floating card on open field, below the timeline. It briefly sat in the
    # bottom-left corner and landed on the portal rail's lowest orb label.
    assert "PRESET_TOP_RIGHT" not in fps_block
    assert "PRESET_BOTTOM_LEFT" not in fps_block
    assert "get_time_bar_height()" in fps_block, (
        "the readout clears the bands by deriving from them, not by a literal"
    )
